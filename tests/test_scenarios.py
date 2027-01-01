"""Automated checks of the four scenarios against the API."""

import pytest
from fastapi.testclient import TestClient

from solar_balance.api import create_app
from solar_balance.repository import MemoryRepository

client = TestClient(create_app(MemoryRepository()))

NAMES = ["high-solar", "low-solar", "high-demand", "limited-battery"]
ARMS = ["main", "simple_rule"]

# Scenario, calculation: solar used %, grid kWh, surplus kWh, cycles, charge at the end %.
EXPECTED = {
    ("high-solar", "main"): (71.9, 639.4, 255.9, 0.58, 95),
    ("high-solar", "simple_rule"): (71.9, 564.4, 255.9, 0.95, 20),
    ("low-solar", "main"): (100, 1070.1, 0, 0.00, 60),
    ("low-solar", "simple_rule"): (100, 1030.1, 0, 0.20, 20),
    ("high-demand", "main"): (100, 1852.3, 0, 0.00, 60),
    ("high-demand", "simple_rule"): (100, 1812.3, 0, 0.20, 20),
    ("limited-battery", "main"): (88.4, 730.8, 70.4, 0.40, 90),
    ("limited-battery", "simple_rule"): (88.7, 714.8, 68.4, 0.85, 20),
}


@pytest.fixture(scope="module")
def runs():
    answers = {name: client.post(f"/api/scenarios/{name}/run") for name in NAMES}
    assert all(answer.status_code == 200 for answer in answers.values())
    return {name: answer.json() for name, answer in answers.items()}


def test_api_lists_the_four_scenarios():
    assert {row["name"] for row in client.get("/api/scenarios").json()} == set(NAMES)


@pytest.mark.parametrize("name", NAMES)
@pytest.mark.parametrize("arm", ARMS)
def test_indicators_match_the_recorded_results(runs, name, arm):
    plan = runs[name][arm]
    solar, grid, surplus, cycles, charge = EXPECTED[name, arm]
    indicators = plan["indicators"]
    assert indicators["solar_utilization"] * 100 == pytest.approx(solar, abs=0.06)
    assert indicators["grid_kwh"] == pytest.approx(grid, abs=0.06)
    assert indicators["unused_surplus_kwh"] == pytest.approx(surplus, abs=0.06)
    assert indicators["equivalent_cycles"] == pytest.approx(cycles, abs=0.006)
    assert plan["hours"][-1]["soc_end"] * 100 == pytest.approx(charge, abs=0.1)


@pytest.mark.parametrize("name", NAMES)
@pytest.mark.parametrize("arm", ARMS)
def test_every_hour_is_balanced_and_has_a_reason(runs, name, arm):
    hours = runs[name][arm]["hours"]
    assert [row["hour"] for row in hours] == list(range(24))
    for row in hours:
        supply = row["solar_kw"] + row["discharge_kw"] + row["grid_kw"]
        use = row["load_kw"] + row["charge_kw"] + row["unused_surplus_kw"]
        assert supply == pytest.approx(use, abs=0.01)
        assert row["reason"].strip()


@pytest.mark.parametrize("name", NAMES)
def test_main_plan_keeps_every_battery_limit(runs, name):
    limits = runs[name]["limits"]
    hours = runs[name]["main"]["hours"]
    charge = limits["soc_start"]
    for row in hours:
        assert 0 <= row["charge_kw"] <= limits["power_kw"] + 0.01
        assert 0 <= row["discharge_kw"] <= limits["power_kw"] + 0.01
        assert row["charge_kw"] <= max(0, row["solar_kw"] - row["load_kw"]) + 0.01
        charge += (row["charge_kw"] - row["discharge_kw"]) / limits["capacity_kwh"]
        assert row["soc_end"] == pytest.approx(charge, abs=0.001)
        assert limits["soc_min"] - 0.001 <= charge <= limits["soc_max"] + 0.001
    throughput = sum(row["charge_kw"] + row["discharge_kw"] for row in hours)
    assert throughput / (2 * limits["capacity_kwh"]) <= limits["daily_cycle_limit"] + 0.001


def test_only_the_limited_battery_scenario_breaks_the_cycle_limit(runs):
    exceeded = [name for name in NAMES if runs[name]["simple_rule"]["cycle_limit_exceeded"]]
    assert exceeded == ["limited-battery"]
    assert runs["limited-battery"]["simple_rule"]["warning"]


@pytest.mark.parametrize("name", NAMES)
def test_forecast_error_needs_meter_readings(runs, name):
    forecast = runs[name]["forecast"]
    for quantity in ("solar", "load"):
        errors = [
            abs(row[f"{quantity}_kw"] - row[f"meter_{quantity}_kw"])
            for row in forecast["hours"]
            if row[f"meter_{quantity}_kw"] is not None
        ]
        if name == "high-solar":
            assert len(errors) == 24
            assert forecast[f"mae_main_{quantity}"] == pytest.approx(sum(errors) / 24, abs=0.001)
        else:
            assert errors == []
            assert forecast[f"mae_main_{quantity}"] is None
