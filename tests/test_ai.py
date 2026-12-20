"""The day classifier names a pattern and leaves the charge plan alone."""

from fastapi.testclient import TestClient

from solar_balance.ai import assess_day
from solar_balance.api import create_app
from solar_balance.forecast import forecast_from_given_series
from solar_balance.repository import MemoryRepository
from solar_balance.scenarios import scenario_definitions

client = TestClient(create_app(MemoryRepository()))


def test_classifier_names_the_four_diploma_patterns():
    expected = {
        "high-solar": "high_solar",
        "low-solar": "low_solar",
        "high-demand": "high_demand",
        "limited-battery": "limited_storage",
    }
    for name, pattern in expected.items():
        spec = scenario_definitions()[name]
        forecast = forecast_from_given_series(
            [row["solar_kw"] for row in spec["hours"]],
            [row["load_kw"] for row in spec["hours"]],
        )
        result = assess_day(forecast, spec["limits"])
        assert result["pattern"] == pattern
        assert result["confidence"] >= 0.5
        assert result["changes_the_plan"] is False
        assert result["model"] == "gradient_boosting_classifier"


def test_api_returns_the_classification_without_a_setpoint():
    response = client.post("/api/scenarios/high-solar/run")
    assert response.status_code == 200
    body = response.json()
    assert body["ai"]["pattern"] == "high_solar"
    assert body["ai"]["changes_the_plan"] is False
    assert body["equipment_command"] is None
    assert body["main"]["hours"][0]["reason"]
