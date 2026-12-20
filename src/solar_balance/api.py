"""REST JSON API. Both clients call these routes. No inverter set-point is written."""

from __future__ import annotations

import csv
import io
import time
from pathlib import Path
from typing import Any

from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field, ValidationError

from solar_balance.ai import assess_day
from solar_balance.engine import comparison_from_arms
from solar_balance.limits import BatteryLimits
from solar_balance.repository import MemoryRepository, repository_from_env
from solar_balance.scenarios import hand_fixture, scenario_definitions, scenario_file
from solar_balance.service import FacilityError, run_facility


class LimitsIn(BaseModel):
    power_kw: float | None = None
    capacity_kwh: float | None = None
    soc_min: float | None = None
    soc_max: float | None = None
    soc_start: float | None = None
    daily_cycle_limit: float | None = None


class RunIn(BaseModel):
    model_config = ConfigDict(extra="allow")
    facility_name: str = "unnamed site"
    labelled: str = "simulated"
    panel_power_kw: float | None = None
    series_role: str = "forecast"
    hours: list[dict[str, Any]] = Field(default_factory=list)
    yesterday_solar_kw: list[float] | None = None
    yesterday_load_kw: list[float] | None = None
    meter_solar_kw: list[float] | None = None
    meter_load_kw: list[float] | None = None
    next_irradiance_wm2: list[float] | None = None
    limits: LimitsIn


class DecisionIn(BaseModel):
    decision: str


class CsvRunIn(BaseModel):
    facility_name: str = "uploaded file"
    labelled: str = "uploaded file"
    panel_power_kw: float | None = None
    csv_text: str
    limits: LimitsIn


def _limits(payload: LimitsIn) -> BatteryLimits:
    names = {
        "power_kw": "power",
        "capacity_kwh": "capacity",
        "soc_min": "minimum state of charge",
        "soc_max": "maximum state of charge",
        "soc_start": "initial state of charge",
        "daily_cycle_limit": "daily cycle limit",
    }
    missing = [label for key, label in names.items() if getattr(payload, key) is None]
    if missing:
        raise HTTPException(status_code=422, detail={"missing": missing})
    try:
        return BatteryLimits.model_validate(payload.model_dump())
    except ValidationError as exc:
        raise HTTPException(status_code=422, detail={"rejected": str(exc)}) from exc


def _hour_label(hour: int) -> str:
    return f"{hour:02d}:00–{(hour + 1) % 24:02d}:00"


def _arm_json(arm) -> dict[str, Any]:
    indicators = arm.indicators
    return {
        "arm": arm.arm,
        "cycle_limit_exceeded": arm.cycle_limit_exceeded,
        "warning": (
            "The simple rule exceeded the daily cycle limit. This ratio is not a successful result."
            if arm.cycle_limit_exceeded
            else None
        ),
        "hours": [
            {
                "hour": row.hour,
                "label": _hour_label(row.hour),
                "solar_kw": round(row.solar_kw, 4),
                "load_kw": round(row.load_kw, 4),
                "charge_kw": round(row.charge_kw, 4),
                "discharge_kw": round(row.discharge_kw, 4),
                "battery_kw": round(row.battery_kw, 4),
                "soc_start": round(row.soc_start, 4),
                "soc_end": round(row.soc_end, 4),
                "grid_kw": round(row.grid_kw, 4),
                "unused_surplus_kw": round(row.unused_surplus_kw, 4),
                "solar_used_kw": round(row.solar_used_kw, 4),
                "reason": row.reason,
            }
            for row in arm.hours
        ],
        "indicators": {
            "solar_kwh": round(indicators.solar_kwh, 4),
            "solar_used_kwh": round(indicators.solar_used_kwh, 4),
            "solar_utilization": None
            if indicators.solar_utilization is None
            else round(indicators.solar_utilization, 4),
            "grid_kwh": round(indicators.grid_kwh, 4),
            "grid_peak_kw": round(indicators.grid_peak_kw, 4),
            "unused_surplus_kwh": round(indicators.unused_surplus_kwh, 4),
            "throughput_kwh": round(indicators.throughput_kwh, 4),
            "equivalent_cycles": round(indicators.equivalent_cycles, 4),
            "cycle_limit_held": indicators.cycle_limit_held,
            "limits_ok": indicators.limits_ok,
            "failing_hours": list(indicators.failing_hours),
        },
    }


def _limits_json(limits: BatteryLimits | None) -> dict[str, float] | None:
    if limits is None:
        return None
    return limits.model_dump()


def public_run(record: dict[str, Any]) -> dict[str, Any]:
    forecast = record["forecast"]
    return {
        "id": record["id"],
        "equipment_command": None,
        "losses_modelled": False,
        "step_hours": 1,
        "horizon_hours": len(forecast.hours),
        "facility_name": record["facility_name"],
        "labelled": record["labelled"],
        "panel_power_kw": record["panel_power_kw"],
        "limits": _limits_json(record["limits"]),
        "previous_limits": _limits_json(record.get("previous_limits")),
        "decision": record.get("decision"),
        "forecast": {
            "main_method": forecast.main_method,
            "persistence_method": forecast.persistence_method,
            "meters": forecast.meters,
            "note": forecast.note,
            "mae_main_solar": forecast.mae_main_solar,
            "mae_persistence_solar": forecast.mae_persistence_solar,
            "mae_main_load": forecast.mae_main_load,
            "mae_persistence_load": forecast.mae_persistence_load,
            "hours": [
                {
                    "hour": row.hour,
                    "label": _hour_label(row.hour),
                    "solar_kw": row.solar_kw,
                    "load_kw": row.load_kw,
                    "persistence_solar_kw": row.persistence_solar_kw,
                    "persistence_load_kw": row.persistence_load_kw,
                    "meter_solar_kw": row.meter_solar_kw,
                    "meter_load_kw": row.meter_load_kw,
                }
                for row in forecast.hours
            ],
        },
        "main": _arm_json(record["main"]),
        "simple_rule": _arm_json(record["simple_rule"]),
        "comparison": comparison_from_arms(record["main"], record["simple_rule"]),
        "ai": assess_day(record["forecast"], record["limits"]),
        "ml": record["forecast"].ml.as_dict(),
    }


def create_app(repository=None) -> FastAPI:
    app = FastAPI(title="Solar balance advisor", version="1.0.0")
    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_methods=["*"],
        allow_headers=["*"],
    )
    repo = repository if repository is not None else repository_from_env() or MemoryRepository()
    app.state.repository = repo

    @app.get("/api/health")
    def health() -> dict[str, str]:
        return {"status": "ok", "store": type(repo).__name__, "equipment_command": "none"}

    @app.get("/api/scenarios")
    def scenarios() -> list[dict[str, str]]:
        return [
            {"name": name, "title": spec["title"], "labelled": spec["labelled"], "file": scenario_file(name)}
            for name, spec in scenario_definitions().items()
        ]

    @app.get("/api/scenarios/{name}")
    def scenario_detail(name: str) -> dict[str, Any]:
        specs = scenario_definitions()
        if name not in specs:
            raise HTTPException(status_code=404, detail="unknown scenario")
        spec = specs[name]
        return {
            "name": name,
            "title": spec["title"],
            "labelled": spec["labelled"],
            "file": scenario_file(name),
            "panel_power_kw": spec["panel_power_kw"],
            "limits": spec["limits"].model_dump(),
            "hours": spec["hours"],
            "meters": "absent" if spec["meters"] is None else "present",
        }

    @app.post("/api/limits/check")
    def check_limits(body: LimitsIn) -> dict[str, Any]:
        limits = _limits(body)
        return {
            "accepted": True,
            "limits": limits.model_dump(),
            "throughput_limit_kwh": limits.throughput_limit_kwh,
            "equipment_command": None,
        }

    @app.post("/api/forecast")
    def forecast_only(body: RunIn) -> dict[str, Any]:
        limits = _limits(body.limits)
        try:
            forecast, _main, _rule = run_facility(body.model_dump(), limits)
        except FacilityError as exc:
            raise HTTPException(status_code=422, detail={"missing": exc.missing}) from exc
        record = {
            "id": "not-stored",
            "facility_name": body.facility_name,
            "labelled": body.labelled,
            "panel_power_kw": body.panel_power_kw or 0,
            "limits": limits,
            "previous_limits": None,
            "decision": None,
            "forecast": forecast,
            "main": _main,
            "simple_rule": _rule,
        }
        published = public_run(record)
        return {
            "stored": False,
            "equipment_command": None,
            "forecast": published["forecast"],
            "ml": published["ml"],
            "ai": published["ai"],
        }

    @app.get("/api/runs")
    def list_runs() -> list[dict[str, Any]]:
        return repo.list_summaries()

    @app.post("/api/evaluation")
    def evaluate_scenarios() -> dict[str, Any]:
        started = time.perf_counter()
        rows = []
        for name in scenario_definitions():
            payload = run_scenario(name)
            rows.append(
                {
                    "name": name,
                    "title": payload["facility_name"],
                    "facility_file": payload["facility_file"],
                    "run_id": payload["id"],
                    "labelled": payload["labelled"],
                    "meters": payload["forecast"]["meters"],
                    "mae_main_solar": payload["forecast"]["mae_main_solar"],
                    "mae_main_load": payload["forecast"]["mae_main_load"],
                    "comparison": payload["comparison"],
                    "ai": payload["ai"],
                    "ml": payload["ml"],
                    "elapsed_seconds": payload["elapsed_seconds"],
                }
            )
        return {
            "equipment_command": None,
            "losses_modelled": False,
            "elapsed_seconds": round(time.perf_counter() - started, 3),
            "scenarios": rows,
        }

    @app.post("/api/runs")
    def create_run(body: RunIn) -> dict[str, Any]:
        return _execute(repo, body)

    @app.post("/api/runs/csv")
    def create_csv_run(body: CsvRunIn) -> dict[str, Any]:
        try:
            parsed = parse_facility_csv(body.csv_text, body.panel_power_kw)
        except FacilityError as exc:
            raise HTTPException(status_code=422, detail={"missing": exc.missing}) from exc
        meters_solar = [row["meter_solar_kw"] for row in parsed["hours"] if "meter_solar_kw" in row]
        meters_load = [row["meter_load_kw"] for row in parsed["hours"] if "meter_load_kw" in row]
        run = RunIn(
            facility_name=body.facility_name,
            labelled=body.labelled,
            panel_power_kw=parsed["panel_power_kw"],
            series_role=parsed["series_role"],
            hours=parsed["hours"],
            meter_solar_kw=meters_solar[-24:] if len(meters_solar) >= 24 else None,
            meter_load_kw=meters_load[-24:] if len(meters_load) >= 24 else None,
            limits=body.limits,
        )
        return _execute(repo, run)

    @app.post("/api/scenarios/{name}/run")
    def run_scenario(name: str) -> dict[str, Any]:
        specs = scenario_definitions()
        if name not in specs:
            raise HTTPException(status_code=404, detail="unknown scenario")
        spec = specs[name]
        body = RunIn(
            facility_name=spec["title"],
            labelled=spec["labelled"],
            panel_power_kw=spec["panel_power_kw"],
            series_role="forecast",
            hours=spec["hours"],
            meter_solar_kw=None if spec["meters"] is None else spec["meters"]["meter_solar_kw"],
            meter_load_kw=None if spec["meters"] is None else spec["meters"]["meter_load_kw"],
            limits=LimitsIn(**spec["limits"].model_dump()),
        )
        payload = _execute(repo, body)
        payload["facility_file"] = scenario_file(name)
        return payload

    def _published(run_id: str) -> dict[str, Any]:
        record = repo.get(run_id)
        if record is None:
            raise HTTPException(status_code=404, detail="run not found")
        return public_run(record)

    def _arm(body: dict[str, Any], arm: str) -> dict[str, Any]:
        if arm == "main":
            return body["main"]
        if arm == "simple-rule":
            return body["simple_rule"]
        raise HTTPException(status_code=404, detail="unknown plan")

    @app.get("/api/runs/{run_id}")
    def get_run(run_id: str) -> dict[str, Any]:
        return _published(run_id)

    @app.delete("/api/runs/{run_id}")
    def delete_run(run_id: str) -> dict[str, Any]:
        if not repo.delete(run_id):
            raise HTTPException(status_code=404, detail="run not found")
        return {"deleted": run_id, "equipment_command": None}

    @app.get("/api/runs/{run_id}/forecast")
    def run_forecast(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {"id": body["id"], "forecast": body["forecast"], "ml": body["ml"], "equipment_command": None}

    @app.get("/api/runs/{run_id}/comparison")
    def run_comparison(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {"id": body["id"], "comparison": body["comparison"], "equipment_command": None}

    @app.get("/api/runs/{run_id}/indicators")
    def run_indicators(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {
            "id": body["id"],
            "main": body["main"]["indicators"],
            "simple_rule": body["simple_rule"]["indicators"],
            "equipment_command": None,
        }

    @app.get("/api/runs/{run_id}/ai")
    def run_ai(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {"id": body["id"], "ai": body["ai"], "equipment_command": None}

    @app.get("/api/runs/{run_id}/ml")
    def run_ml(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {"id": body["id"], "ml": body["ml"], "equipment_command": None}

    @app.get("/api/runs/{run_id}/decision")
    def run_decision(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        return {"id": body["id"], "decision": body["decision"], "equipment_command": None}

    @app.get("/api/runs/{run_id}/plan/main")
    def main_plan(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        plan = _arm(body, "main")
        return {"id": body["id"], "arm": "main", "plan": plan, "equipment_command": None}

    @app.get("/api/runs/{run_id}/plan/simple-rule")
    def simple_rule_plan(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        plan = _arm(body, "simple-rule")
        return {"id": body["id"], "arm": "simple_rule", "plan": plan, "equipment_command": None}

    @app.get("/api/runs/{run_id}/reasons/main")
    def main_reasons(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        hours = [{"hour": row["hour"], "label": row["label"], "reason": row["reason"]} for row in body["main"]["hours"]]
        return {"id": body["id"], "arm": "main", "hours": hours, "equipment_command": None}

    @app.get("/api/runs/{run_id}/reasons/simple-rule")
    def simple_rule_reasons(run_id: str) -> dict[str, Any]:
        body = _published(run_id)
        hours = [
            {"hour": row["hour"], "label": row["label"], "reason": row["reason"]}
            for row in body["simple_rule"]["hours"]
        ]
        return {"id": body["id"], "arm": "simple_rule", "hours": hours, "equipment_command": None}

    @app.post("/api/runs/{run_id}/limits")
    def recompute(run_id: str, limits: LimitsIn) -> dict[str, Any]:
        record = repo.get(run_id)
        if record is None:
            raise HTTPException(status_code=404, detail="run not found")
        started = time.perf_counter()
        new_limits = _limits(limits)
        previous = record["limits"]
        stored = record["forecast"].hours
        yesterday_solar = [row.persistence_solar_kw for row in stored]
        yesterday_load = [row.persistence_load_kw for row in stored]
        has_yesterday = all(value is not None for value in yesterday_solar + yesterday_load)
        payload = {
            "panel_power_kw": record["panel_power_kw"],
            "series_role": "forecast",
            "hours": [{"hour": row.hour, "solar_kw": row.solar_kw, "load_kw": row.load_kw} for row in stored],
            "yesterday_solar_kw": yesterday_solar if has_yesterday else None,
            "yesterday_load_kw": yesterday_load if has_yesterday else None,
            "meter_solar_kw": [row.meter_solar_kw for row in stored] if record["forecast"].meters == "present" else None,
            "meter_load_kw": [row.meter_load_kw for row in stored] if record["forecast"].meters == "present" else None,
        }
        try:
            forecast, main, rule = run_facility(payload, new_limits)
        except FacilityError as exc:
            raise HTTPException(status_code=422, detail={"missing": exc.missing}) from exc
        repo.replace_plan(
            run_id,
            limits=new_limits,
            previous_limits=previous,
            forecast=forecast,
            main=main,
            simple_rule=rule,
        )
        payload = public_run(repo.get(run_id))
        payload["elapsed_seconds"] = round(time.perf_counter() - started, 3)
        return payload

    @app.post("/api/runs/{run_id}/decision")
    def decide(run_id: str, body: DecisionIn) -> dict[str, Any]:
        if body.decision not in {"accept", "reject"}:
            raise HTTPException(status_code=422, detail={"rejected": "decision must be accept or reject"})
        record = repo.get(run_id)
        if record is None:
            raise HTTPException(status_code=404, detail="run not found")
        repo.set_decision(run_id, body.decision)
        updated = repo.get(run_id)
        payload = public_run(updated)
        payload["equipment_command"] = None
        return payload

    @app.post("/api/fixture")
    def run_fixture() -> dict[str, Any]:
        spec = hand_fixture()
        body = RunIn(
            facility_name=spec["title"],
            labelled=spec["labelled"],
            panel_power_kw=spec["panel_power_kw"],
            hours=spec["hours"],
            limits=LimitsIn(**spec["limits"].model_dump()),
        )
        return _execute(repo, body)

    web = Path(__file__).resolve().parents[2] / "web"
    if web.is_dir():
        app.mount("/", StaticFiles(directory=web, html=True), name="web")

    return app


def _execute(repo, body: RunIn) -> dict[str, Any]:
    started = time.perf_counter()
    limits = _limits(body.limits)
    payload = body.model_dump()
    try:
        forecast, main, rule = run_facility(payload, limits)
    except FacilityError as exc:
        raise HTTPException(status_code=422, detail={"missing": exc.missing}) from exc
    except ValueError as exc:
        raise HTTPException(status_code=422, detail={"rejected": str(exc)}) from exc
    run_id = repo.save(
        facility_name=body.facility_name,
        labelled=body.labelled,
        panel_power_kw=float(body.panel_power_kw or 0),
        series_role=body.series_role,
        limits=limits,
        previous_limits=None,
        forecast=forecast,
        main=main,
        simple_rule=rule,
    )
    payload = public_run(repo.get(run_id))
    payload["elapsed_seconds"] = round(time.perf_counter() - started, 3)
    return payload


def parse_facility_csv(text: str, panel_power_kw: float | None) -> dict[str, Any]:
    """CSV facility file. Required columns: load_kw. solar_kw or irradiance_wm2 may be present."""
    reader = csv.DictReader(io.StringIO(text))
    if reader.fieldnames is None:
        raise FacilityError(["load"])
    fields = {name.strip() for name in reader.fieldnames}
    hours = []
    for raw in reader:
        row = {key.strip(): (value.strip() if isinstance(value, str) else value) for key, value in raw.items()}
        if not row.get("load_kw"):
            continue
        parsed: dict[str, Any] = {"load_kw": float(row["load_kw"])}
        for key in ("solar_kw", "irradiance_wm2", "meter_solar_kw", "meter_load_kw"):
            if row.get(key):
                parsed[key] = float(row[key])
        hours.append(parsed)
    missing = []
    if panel_power_kw is None and "panel_power_kw" not in fields:
        missing.append("panel power")
    if not hours:
        missing.append("load")
    if missing:
        raise FacilityError(missing)
    return {"panel_power_kw": panel_power_kw, "hours": hours, "series_role": "history" if len(hours) != 24 else "forecast"}


app = create_app()
