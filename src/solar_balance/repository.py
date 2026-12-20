"""PostgreSQL storage for one run. Clients do not read the database."""

from __future__ import annotations

import json
import os
import uuid
from datetime import datetime, timezone
from typing import Any

from sqlalchemy import DateTime, Float, ForeignKey, Integer, String, Text, create_engine, text
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker

from solar_balance.engine import ArmResult, HourPlan, Indicators, comparison_from_arms
from solar_balance.forecast import ForecastResult, HourForecast, ml_report_from_json
from solar_balance.limits import BatteryLimits


def _summary(record: dict[str, Any]) -> dict[str, Any]:
    return {
        "id": record["id"],
        "created_at": record["created_at"],
        "facility_name": record["facility_name"],
        "labelled": record["labelled"],
        "decision": record.get("decision"),
        "equipment_command": None,
        "comparison": comparison_from_arms(record["main"], record["simple_rule"]),
    }


def _arm_from_rows(arm: str, plan_rows: list[PlanHourRow], limits: BatteryLimits) -> ArmResult:
    from solar_balance.engine import build_arm

    rows = sorted((row for row in plan_rows if row.arm == arm), key=lambda row: row.hour)
    return build_arm(
        arm,
        [row.solar_kw for row in rows],
        [row.load_kw for row in rows],
        limits,
        [(row.charge_kw, row.discharge_kw) for row in rows],
    )


class Base(DeclarativeBase):
    pass


class RunRow(Base):
    __tablename__ = "runs"

    id: Mapped[str] = mapped_column(String(36), primary_key=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    facility_name: Mapped[str] = mapped_column(String(200))
    labelled: Mapped[str] = mapped_column(String(200))
    panel_power_kw: Mapped[float] = mapped_column(Float)
    series_role: Mapped[str] = mapped_column(String(40))
    power_kw: Mapped[float] = mapped_column(Float)
    capacity_kwh: Mapped[float] = mapped_column(Float)
    soc_min: Mapped[float] = mapped_column(Float)
    soc_max: Mapped[float] = mapped_column(Float)
    soc_start: Mapped[float] = mapped_column(Float)
    daily_cycle_limit: Mapped[float] = mapped_column(Float)
    previous_limits_json: Mapped[str | None] = mapped_column(Text, nullable=True)
    decision: Mapped[str | None] = mapped_column(String(16), nullable=True)
    forecast_note: Mapped[str] = mapped_column(Text)
    meters: Mapped[str] = mapped_column(String(16))
    main_method: Mapped[str] = mapped_column(String(80))
    persistence_method: Mapped[str] = mapped_column(String(80))
    mae_main_solar: Mapped[float | None] = mapped_column(Float, nullable=True)
    mae_persistence_solar: Mapped[float | None] = mapped_column(Float, nullable=True)
    mae_main_load: Mapped[float | None] = mapped_column(Float, nullable=True)
    mae_persistence_load: Mapped[float | None] = mapped_column(Float, nullable=True)
    ml_json: Mapped[str | None] = mapped_column(Text, nullable=True)


class ForecastHourRow(Base):
    __tablename__ = "forecast_hours"

    run_id: Mapped[str] = mapped_column(ForeignKey("runs.id"), primary_key=True)
    hour: Mapped[int] = mapped_column(Integer, primary_key=True)
    solar_kw: Mapped[float] = mapped_column(Float)
    load_kw: Mapped[float] = mapped_column(Float)
    persistence_solar_kw: Mapped[float | None] = mapped_column(Float, nullable=True)
    persistence_load_kw: Mapped[float | None] = mapped_column(Float, nullable=True)
    meter_solar_kw: Mapped[float | None] = mapped_column(Float, nullable=True)
    meter_load_kw: Mapped[float | None] = mapped_column(Float, nullable=True)


class PlanHourRow(Base):
    __tablename__ = "plan_hours"

    run_id: Mapped[str] = mapped_column(ForeignKey("runs.id"), primary_key=True)
    arm: Mapped[str] = mapped_column(String(32), primary_key=True)
    hour: Mapped[int] = mapped_column(Integer, primary_key=True)
    solar_kw: Mapped[float] = mapped_column(Float)
    load_kw: Mapped[float] = mapped_column(Float)
    charge_kw: Mapped[float] = mapped_column(Float)
    discharge_kw: Mapped[float] = mapped_column(Float)
    soc_start: Mapped[float] = mapped_column(Float)
    soc_end: Mapped[float] = mapped_column(Float)
    grid_kw: Mapped[float] = mapped_column(Float)
    unused_surplus_kw: Mapped[float] = mapped_column(Float)
    solar_used_kw: Mapped[float] = mapped_column(Float)
    reason: Mapped[str] = mapped_column(Text)


class MemoryRepository:
    """Test double. The deployed store is PostgreSQL, not this object and not SQLite."""

    def __init__(self) -> None:
        self.runs: dict[str, dict[str, Any]] = {}

    def save(
        self,
        *,
        facility_name: str,
        labelled: str,
        panel_power_kw: float,
        series_role: str,
        limits: BatteryLimits,
        previous_limits: BatteryLimits | None,
        forecast: ForecastResult,
        main: ArmResult,
        simple_rule: ArmResult,
    ) -> str:
        run_id = str(uuid.uuid4())
        self.runs[run_id] = {
            "id": run_id,
            "created_at": datetime.now(timezone.utc).isoformat(),
            "facility_name": facility_name,
            "labelled": labelled,
            "panel_power_kw": panel_power_kw,
            "series_role": series_role,
            "limits": limits,
            "previous_limits": previous_limits,
            "forecast": forecast,
            "main": main,
            "simple_rule": simple_rule,
            "decision": None,
        }
        return run_id

    def get(self, run_id: str) -> dict[str, Any] | None:
        return self.runs.get(run_id)

    def delete(self, run_id: str) -> bool:
        if run_id not in self.runs:
            return False
        del self.runs[run_id]
        return True

    def list_summaries(self) -> list[dict[str, Any]]:
        rows = [_summary(record) for record in self.runs.values()]
        rows.sort(key=lambda row: row["created_at"], reverse=True)
        return rows

    def set_decision(self, run_id: str, decision: str) -> None:
        self.runs[run_id]["decision"] = decision

    def replace_plan(
        self,
        run_id: str,
        limits: BatteryLimits,
        previous_limits: BatteryLimits,
        forecast: ForecastResult,
        main: ArmResult,
        simple_rule: ArmResult,
    ) -> None:
        row = self.runs[run_id]
        row["limits"] = limits
        row["previous_limits"] = previous_limits
        row["forecast"] = forecast
        row["main"] = main
        row["simple_rule"] = simple_rule


class PostgresRepository:
    def __init__(self, database_url: str):
        self.engine = create_engine(database_url, pool_pre_ping=True)
        Base.metadata.create_all(self.engine)
        with self.engine.begin() as connection:
            connection.execute(text("ALTER TABLE runs ADD COLUMN IF NOT EXISTS ml_json TEXT"))
        self.session_factory = sessionmaker(self.engine)

    def save(self, **kwargs: Any) -> str:
        run_id = str(uuid.uuid4())
        self._write(run_id, created=True, **kwargs)
        return run_id

    def get(self, run_id: str) -> dict[str, Any] | None:
        with self.session_factory() as session:
            run = session.get(RunRow, run_id)
            if run is None:
                return None
            forecast_rows = session.query(ForecastHourRow).filter_by(run_id=run_id).order_by(ForecastHourRow.hour).all()
            plan_rows = session.query(PlanHourRow).filter_by(run_id=run_id).all()
            limits = BatteryLimits(
                power_kw=run.power_kw,
                capacity_kwh=run.capacity_kwh,
                soc_min=run.soc_min,
                soc_max=run.soc_max,
                soc_start=run.soc_start,
                daily_cycle_limit=run.daily_cycle_limit,
            )
            previous = None if run.previous_limits_json is None else BatteryLimits.model_validate_json(run.previous_limits_json)
            forecast = ForecastResult(
                main_method=run.main_method,
                persistence_method=run.persistence_method,
                meters=run.meters,
                note=run.forecast_note,
                hours=tuple(
                    HourForecast(
                        hour=row.hour,
                        solar_kw=row.solar_kw,
                        load_kw=row.load_kw,
                        persistence_solar_kw=row.persistence_solar_kw,
                        persistence_load_kw=row.persistence_load_kw,
                        meter_solar_kw=row.meter_solar_kw,
                        meter_load_kw=row.meter_load_kw,
                    )
                    for row in forecast_rows
                ),
                mae_main_solar=run.mae_main_solar,
                mae_persistence_solar=run.mae_persistence_solar,
                mae_main_load=run.mae_main_load,
                mae_persistence_load=run.mae_persistence_load,
                ml=ml_report_from_json(run.ml_json),
            )
            return {
                "id": run.id,
                "created_at": run.created_at.isoformat(),
                "facility_name": run.facility_name,
                "labelled": run.labelled,
                "panel_power_kw": run.panel_power_kw,
                "series_role": run.series_role,
                "limits": limits,
                "previous_limits": previous,
                "forecast": forecast,
                "main": _arm_from_rows("main", plan_rows, limits),
                "simple_rule": _arm_from_rows("simple_rule", plan_rows, limits),
                "decision": run.decision,
            }

    def list_summaries(self) -> list[dict[str, Any]]:
        with self.session_factory() as session:
            runs = session.query(RunRow).order_by(RunRow.created_at.desc()).all()
            summaries = []
            for run in runs:
                plan_rows = session.query(PlanHourRow).filter_by(run_id=run.id).all()
                limits = BatteryLimits(
                    power_kw=run.power_kw,
                    capacity_kwh=run.capacity_kwh,
                    soc_min=run.soc_min,
                    soc_max=run.soc_max,
                    soc_start=run.soc_start,
                    daily_cycle_limit=run.daily_cycle_limit,
                )
                record = {
                    "id": run.id,
                    "created_at": run.created_at.isoformat(),
                    "facility_name": run.facility_name,
                    "labelled": run.labelled,
                    "decision": run.decision,
                    "main": _arm_from_rows("main", plan_rows, limits),
                    "simple_rule": _arm_from_rows("simple_rule", plan_rows, limits),
                }
                summaries.append(_summary(record))
            return summaries

    def delete(self, run_id: str) -> bool:
        with self.session_factory() as session:
            run = session.get(RunRow, run_id)
            if run is None:
                return False
            session.query(ForecastHourRow).filter_by(run_id=run_id).delete()
            session.query(PlanHourRow).filter_by(run_id=run_id).delete()
            session.delete(run)
            session.commit()
            return True

    def set_decision(self, run_id: str, decision: str) -> None:
        with self.session_factory() as session:
            run = session.get(RunRow, run_id)
            if run is None:
                raise KeyError(run_id)
            run.decision = decision
            session.commit()

    def replace_plan(self, run_id: str, **kwargs: Any) -> None:
        with self.session_factory() as session:
            session.query(ForecastHourRow).filter_by(run_id=run_id).delete()
            session.query(PlanHourRow).filter_by(run_id=run_id).delete()
            session.commit()
        self._write(run_id, created=False, **kwargs)

    def _write(self, run_id: str, *, created: bool, **kwargs: Any) -> None:
        limits: BatteryLimits = kwargs["limits"]
        previous: BatteryLimits | None = kwargs.get("previous_limits")
        forecast: ForecastResult = kwargs["forecast"]
        main: ArmResult = kwargs["main"]
        rule: ArmResult = kwargs["simple_rule"]
        with self.session_factory() as session:
            if created:
                session.add(
                    RunRow(
                        id=run_id,
                        created_at=datetime.now(timezone.utc),
                        facility_name=kwargs["facility_name"],
                        labelled=kwargs["labelled"],
                        panel_power_kw=kwargs["panel_power_kw"],
                        series_role=kwargs["series_role"],
                        power_kw=limits.power_kw,
                        capacity_kwh=limits.capacity_kwh,
                        soc_min=limits.soc_min,
                        soc_max=limits.soc_max,
                        soc_start=limits.soc_start,
                        daily_cycle_limit=limits.daily_cycle_limit,
                        previous_limits_json=None if previous is None else previous.model_dump_json(),
                        decision=None,
                        forecast_note=forecast.note,
                        meters=forecast.meters,
                        main_method=forecast.main_method,
                        persistence_method=forecast.persistence_method,
                        mae_main_solar=forecast.mae_main_solar,
                        mae_persistence_solar=forecast.mae_persistence_solar,
                        mae_main_load=forecast.mae_main_load,
                        mae_persistence_load=forecast.mae_persistence_load,
                        ml_json=json.dumps(forecast.ml.as_dict()),
                    )
                )
            else:
                run = session.get(RunRow, run_id)
                run.power_kw = limits.power_kw
                run.capacity_kwh = limits.capacity_kwh
                run.soc_min = limits.soc_min
                run.soc_max = limits.soc_max
                run.soc_start = limits.soc_start
                run.daily_cycle_limit = limits.daily_cycle_limit
                run.previous_limits_json = None if previous is None else previous.model_dump_json()
                run.forecast_note = forecast.note
                run.meters = forecast.meters
                run.main_method = forecast.main_method
                run.persistence_method = forecast.persistence_method
                run.mae_main_solar = forecast.mae_main_solar
                run.mae_persistence_solar = forecast.mae_persistence_solar
                run.mae_main_load = forecast.mae_main_load
                run.mae_persistence_load = forecast.mae_persistence_load
                run.ml_json = json.dumps(forecast.ml.as_dict())
            session.flush()
            for row in forecast.hours:
                session.add(
                    ForecastHourRow(
                        run_id=run_id,
                        hour=row.hour,
                        solar_kw=row.solar_kw,
                        load_kw=row.load_kw,
                        persistence_solar_kw=row.persistence_solar_kw,
                        persistence_load_kw=row.persistence_load_kw,
                        meter_solar_kw=row.meter_solar_kw,
                        meter_load_kw=row.meter_load_kw,
                    )
                )
            for arm in (main, rule):
                for hour in arm.hours:
                    session.add(
                        PlanHourRow(
                            run_id=run_id,
                            arm=arm.arm,
                            hour=hour.hour,
                            solar_kw=hour.solar_kw,
                            load_kw=hour.load_kw,
                            charge_kw=hour.charge_kw,
                            discharge_kw=hour.discharge_kw,
                            soc_start=hour.soc_start,
                            soc_end=hour.soc_end,
                            grid_kw=hour.grid_kw,
                            unused_surplus_kw=hour.unused_surplus_kw,
                            solar_used_kw=hour.solar_used_kw,
                            reason=hour.reason,
                        )
                    )
            session.commit()


def repository_from_env() -> PostgresRepository | None:
    url = os.environ.get("DATABASE_URL")
    if not url:
        return None
    return PostgresRepository(url)
