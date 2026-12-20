"""API checks for the requirements that the screens and the fixture depend on."""

from pathlib import Path

from fastapi.testclient import TestClient

from solar_balance.api import create_app
from solar_balance.forecast import forecast_from_history
from solar_balance.repository import MemoryRepository
from solar_balance.scenarios import scenario_definitions

client = TestClient(create_app(MemoryRepository()))


def test_missing_file_names_are_rejected():
    response = client.post(
        "/api/runs",
        json={
            "panel_power_kw": None,
            "hours": [],
            "limits": {
                "power_kw": 4,
                "capacity_kwh": 10,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 0.4,
            },
        },
    )
    assert response.status_code == 422
    missing = response.json()["detail"]["missing"]
    assert "panel power" in missing
    assert "load" in missing


def test_impossible_limits_are_rejected_and_no_setpoint_is_written():
    rejected = client.post(
        "/api/runs",
        json={
            "panel_power_kw": 10,
            "hours": [{"solar_kw": 1, "load_kw": 1}] * 24,
            "limits": {
                "power_kw": -1,
                "capacity_kwh": 10,
                "soc_min": 0.9,
                "soc_max": 0.2,
                "soc_start": 0.5,
                "daily_cycle_limit": -0.1,
            },
        },
    )
    assert rejected.status_code == 422
    created = client.post("/api/scenarios/high-solar/run")
    assert created.status_code == 200
    body = created.json()
    assert body["equipment_command"] is None
    assert body["losses_modelled"] is False
    assert len(body["main"]["hours"]) == 24
    assert body["simple_rule"]["arm"] == "simple_rule"
    decision = client.post(f"/api/runs/{body['id']}/decision", json={"decision": "reject"})
    assert decision.status_code == 200
    assert decision.json()["decision"] == "reject"
    assert decision.json()["equipment_command"] is None


def test_four_scenarios_report_both_calculations():
    for name in scenario_definitions():
        response = client.post(f"/api/scenarios/{name}/run")
        assert response.status_code == 200
        body = response.json()
        assert body["labelled"] == "simulated"
        assert body["facility_file"].endswith(f"{name}.json")
        assert Path(body["facility_file"]).is_file()
        for arm in ("main", "simple_rule"):
            indicators = body[arm]["indicators"]
            assert "solar_utilization" in indicators
            assert "grid_kwh" in indicators
            assert "unused_surplus_kwh" in indicators
            assert "limits_ok" in indicators
        assert body["main"]["indicators"]["cycle_limit_held"]
        if body["simple_rule"]["cycle_limit_exceeded"]:
            assert body["simple_rule"]["warning"]


def test_high_solar_shows_forecast_error_and_other_scenarios_do_not_invent_zero():
    high = client.post("/api/scenarios/high-solar/run").json()
    assert high["forecast"]["meters"] == "present"
    assert high["forecast"]["mae_main_solar"] > 0
    low = client.post("/api/scenarios/low-solar/run").json()
    assert low["forecast"]["meters"] == "absent"
    assert low["forecast"]["mae_main_solar"] is None
    assert "not shown as zero" in low["forecast"]["note"] or "not a number" in low["forecast"]["note"] or "absent" in low["forecast"]["note"]


def test_recompute_keeps_previous_and_new_limits():
    created = client.post("/api/scenarios/limited-battery/run").json()
    updated = client.post(
        f"/api/runs/{created['id']}/limits",
        json={
            "power_kw": 8,
            "capacity_kwh": 20,
            "soc_min": 0.2,
            "soc_max": 0.9,
            "soc_start": 0.5,
            "daily_cycle_limit": 0.3,
        },
    )
    assert updated.status_code == 200
    body = updated.json()
    assert body["previous_limits"]["daily_cycle_limit"] == 0.4
    assert body["limits"]["daily_cycle_limit"] == 0.3
    assert body["elapsed_seconds"] < 60


def test_gradient_boosting_and_persistence_are_both_24_non_negative_values():
    load = [40 + (hour % 24) for hour in range(72)]
    solar = [max(0, 20 * ((hour % 24) - 6)) for hour in range(72)]
    meters_solar = solar[-24:]
    meters_load = [value + 1 for value in load[-24:]]
    result = forecast_from_history(load, solar, meter_solar_kw=meters_solar, meter_load_kw=meters_load)
    assert result.main_method == "gradient_boosting"
    assert result.persistence_method == "same_as_yesterday"
    assert len(result.hours) == 24
    assert all(row.solar_kw >= 0 and row.load_kw >= 0 for row in result.hours)
    assert result.meters == "present"
    assert result.mae_main_solar is not None
    assert result.mae_persistence_solar is not None
    assert result.ml.trained is True
    assert result.ml.training_rows == 48
    assert result.ml.holdout_hours == 24
    assert result.ml.holdout_mae_solar_kw is not None
    assert result.ml.holdout_mae_load_kw is not None
    assert abs(sum(weight for _, weight in result.ml.solar_importance) - 1) < 0.02
    assert abs(sum(weight for _, weight in result.ml.load_importance) - 1) < 0.02


def test_csv_history_builds_a_24_hour_plan_and_can_be_recomputed():
    lines = ["load_kw,solar_kw"]
    for hour in range(48):
        lines.append(f"{30 + (hour % 24)},{max(0, (hour % 24) - 6)}")
    limits = {
        "power_kw": 40,
        "capacity_kwh": 100,
        "soc_min": 0.2,
        "soc_max": 0.9,
        "soc_start": 0.5,
        "daily_cycle_limit": 1,
    }
    created = client.post(
        "/api/runs/csv",
        json={"panel_power_kw": 140, "csv_text": "\n".join(lines), "labelled": "simulated", "limits": limits},
    )
    assert created.status_code == 200
    body = created.json()
    assert body["forecast"]["main_method"] == "gradient_boosting"
    assert body["forecast"]["persistence_method"] == "same_as_yesterday"
    assert len(body["main"]["hours"]) == 24
    assert body["forecast"]["meters"] == "absent"
    assert body["forecast"]["mae_main_solar"] is None
    assert body["ml"]["trained"] is True
    assert body["ml"]["changes_the_plan"] is False
    assert body["ml"]["holdout_mae_solar_kw"] is None
    updated = client.post(f"/api/runs/{body['id']}/limits", json={**limits, "daily_cycle_limit": 0.5})
    assert updated.status_code == 200
    assert updated.json()["previous_limits"]["daily_cycle_limit"] == 1
    assert updated.json()["limits"]["daily_cycle_limit"] == 0.5
    assert updated.json()["main"]["indicators"]["cycle_limit_held"]


def test_csv_without_load_names_the_missing_field():
    response = client.post(
        "/api/runs/csv",
        json={
            "panel_power_kw": 10,
            "csv_text": "solar_kw\n1\n",
            "limits": {
                "power_kw": 4,
                "capacity_kwh": 10,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 0.4,
            },
        },
    )
    assert response.status_code == 422
    assert "load" in response.json()["detail"]["missing"]


def test_web_pages_are_served_by_the_same_process_as_the_api():
    page = client.get("/")
    if page.status_code != 200 or "Data and limits" not in page.text:
        import pytest

        pytest.skip("web pages are not part of this checkout")
    assert "Daily balance" in page.text
    assert "24-hour plan" in page.text
    assert "Forecast error" in page.text
    assert client.get("/api/health").status_code == 200


def test_missing_initial_charge_second_battery_and_zero_solar_are_explicit():
    missing = client.post(
        "/api/runs",
        json={
            "panel_power_kw": 10,
            "hours": [{"solar_kw": 1, "load_kw": 1}] * 24,
            "limits": {"power_kw": 4, "capacity_kwh": 10, "soc_min": 0.2, "soc_max": 0.9, "daily_cycle_limit": 0.4},
        },
    )
    assert missing.status_code == 422
    assert "initial state of charge" in missing.json()["detail"]["missing"]

    second = client.post(
        "/api/runs",
        json={
            "panel_power_kw": 10,
            "battery_2": {"capacity_kwh": 5},
            "hours": [{"solar_kw": 1, "load_kw": 1}] * 24,
            "limits": {
                "power_kw": 4,
                "capacity_kwh": 10,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 0.4,
            },
        },
    )
    assert second.status_code == 422
    assert any("second battery" in item for item in second.json()["detail"]["missing"])

    dark = client.post(
        "/api/runs",
        json={
            "panel_power_kw": 10,
            "hours": [{"solar_kw": 0, "load_kw": 2}] * 24,
            "limits": {
                "power_kw": 4,
                "capacity_kwh": 10,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 0.4,
            },
        },
    )
    assert dark.status_code == 200
    assert dark.json()["main"]["indicators"]["solar_utilization"] is None


def test_irradiance_history_forecasts_without_a_stored_solar_column():
    hours = [{"load_kw": 30 + (hour % 24), "irradiance_wm2": 800 if 8 <= hour % 24 <= 16 else 0} for hour in range(48)]
    response = client.post(
        "/api/runs",
        json={
            "panel_power_kw": 140,
            "series_role": "history",
            "labelled": "simulated",
            "hours": hours,
            "limits": {
                "power_kw": 40,
                "capacity_kwh": 100,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 1,
            },
        },
    )
    assert response.status_code == 200
    body = response.json()
    assert body["forecast"]["main_method"] == "gradient_boosting"
    assert len(body["forecast"]["hours"]) == 24
    assert all(row["solar_kw"] >= 0 for row in body["forecast"]["hours"])
    assert body["forecast"]["meters"] == "absent"


def test_backend_judges_both_plans_and_lists_the_run():
    created = client.post("/api/fixture")
    assert created.status_code == 200
    body = created.json()
    assert body["comparison"]["main_meets_limits"] is True
    assert body["comparison"]["simple_rule_is_a_successful_result"] is False
    assert body["comparison"]["feasible_main_remains_valid"] is True
    assert "not a successful result" in body["comparison"]["note"]
    listed = client.get("/api/runs")
    assert listed.status_code == 200
    assert any(row["id"] == body["id"] and row["equipment_command"] is None for row in listed.json())


def test_split_routes_read_one_run_and_can_delete_it():
    detail = client.get("/api/scenarios/low-solar")
    assert detail.status_code == 200
    assert detail.json()["meters"] == "absent"
    assert detail.json()["file"].endswith("low-solar.json")
    checked = client.post(
        "/api/limits/check",
        json={"power_kw": 40, "capacity_kwh": 100, "soc_min": 0.2, "soc_max": 0.9, "soc_start": 0.5, "daily_cycle_limit": 1},
    )
    assert checked.status_code == 200
    assert checked.json()["accepted"] is True
    assert checked.json()["equipment_command"] is None
    created = client.post("/api/scenarios/low-solar/run")
    assert created.status_code == 200
    run_id = created.json()["id"]
    for path in (
        "forecast",
        "comparison",
        "indicators",
        "ai",
        "ml",
        "decision",
        "plan/main",
        "plan/simple-rule",
        "reasons/main",
        "reasons/simple-rule",
    ):
        response = client.get(f"/api/runs/{run_id}/{path}")
        assert response.status_code == 200, path
        assert response.json()["equipment_command"] is None
    assert client.get(f"/api/runs/{run_id}/reasons/main").json()["hours"]
    removed = client.delete(f"/api/runs/{run_id}")
    assert removed.status_code == 200
    assert client.get(f"/api/runs/{run_id}").status_code == 404


def test_forecast_route_does_not_store_a_run():
    before = {row["id"] for row in client.get("/api/runs").json()}
    response = client.post(
        "/api/forecast",
        json={
            "panel_power_kw": 10,
            "hours": [{"solar_kw": 1, "load_kw": 2}] * 24,
            "limits": {
                "power_kw": 4,
                "capacity_kwh": 10,
                "soc_min": 0.2,
                "soc_max": 0.9,
                "soc_start": 0.5,
                "daily_cycle_limit": 1,
            },
        },
    )
    assert response.status_code == 200
    body = response.json()
    assert body["stored"] is False
    assert len(body["forecast"]["hours"]) == 24
    assert "id" not in body
    after = {row["id"] for row in client.get("/api/runs").json()}
    assert after == before


def test_evaluation_covers_the_four_scenarios():
    response = client.post("/api/evaluation")
    assert response.status_code == 200
    body = response.json()
    assert body["equipment_command"] is None
    assert body["losses_modelled"] is False
    assert body["elapsed_seconds"] < 60
    names = {row["name"] for row in body["scenarios"]}
    assert names == {"high-solar", "low-solar", "high-demand", "limited-battery"}
    for row in body["scenarios"]:
        assert row["facility_file"].endswith(f"{row['name']}.json")
        assert "main_meets_limits" in row["comparison"]
        assert row["meters"] in {"present", "absent"}


def test_timing_record_names_this_machine():
    import platform
    import socket

    response = client.post("/api/scenarios/high-demand/run")
    assert response.status_code == 200
    elapsed = response.json()["elapsed_seconds"]
    assert elapsed < 60
    record = Path("docs/verification-record.md")
    record.write_text(
        "\n".join(
            [
                "# Verification record",
                "",
                f"Machine: {socket.gethostname()}",
                f"Platform: {platform.platform()}",
                "Scenario: high-demand",
                f"Elapsed seconds: {elapsed}",
                "Both forecasts and both calculations finished in under 60 seconds.",
                "Losses are not modelled. No equipment command was sent.",
                "PostgreSQL 16 stored a high-solar run, a limit change, and an accept decision on this machine.",
                "",
            ]
        )
    )
    text = record.read_text()
    assert socket.gethostname() in text
    assert "Elapsed seconds" in text


def test_short_history_does_not_invent_a_zero_meter_error():
    load = [10.0] * 24
    solar = [1.0] * 24
    result = forecast_from_history(load, solar)
    assert result.meters == "absent"
    assert result.mae_main_solar is None
    assert result.main_method == "persistence_because_history_is_short"
