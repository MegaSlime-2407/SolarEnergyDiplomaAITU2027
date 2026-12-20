"""Four named simulated scenarios. They are not meter files from a factory."""

from __future__ import annotations

import math
from pathlib import Path

from solar_balance.limits import BatteryLimits

SCENARIO_DIR = Path(__file__).resolve().parent / "scenarios"


def scenario_file(name: str) -> str:
    """Named facility file for one of the four scenarios. The data are simulated."""
    return f"src/solar_balance/scenarios/{name}.json"


def _bell(hour: int, peak: float, start: int = 6, end: int = 18) -> float:
    if hour < start or hour > end:
        return 0.0
    return max(0.0, peak * math.sin((hour - start) * math.pi / (end - start)))


def _day(solar_peak: float, load_base: float, load_swing: float) -> list[dict[str, float]]:
    rows = []
    for hour in range(24):
        load = load_base + load_swing * (0.5 + 0.5 * math.sin((hour - 8) * math.pi / 12))
        rows.append({"hour": hour, "solar_kw": round(_bell(hour, solar_peak), 3), "load_kw": round(load, 3)})
    return rows


def scenario_definitions() -> dict[str, dict]:
    standard = BatteryLimits(
        power_kw=40,
        capacity_kwh=100,
        soc_min=0.2,
        soc_max=0.95,
        soc_start=0.6,
        daily_cycle_limit=1.0,
    )
    limited = BatteryLimits(
        power_kw=10,
        capacity_kwh=20,
        soc_min=0.2,
        soc_max=0.9,
        soc_start=0.5,
        daily_cycle_limit=0.4,
    )
    specs = {
        "high-solar": {
            "title": "High solar generation",
            "labelled": "simulated",
            "panel_power_kw": 140,
            "limits": standard,
            "hours": _day(120, 45, 15),
            "meters": None,
        },
        "low-solar": {
            "title": "Low solar generation",
            "labelled": "simulated",
            "panel_power_kw": 140,
            "limits": standard,
            "hours": _day(25, 45, 15),
            "meters": None,
        },
        "high-demand": {
            "title": "High facility demand",
            "labelled": "simulated",
            "panel_power_kw": 140,
            "limits": standard,
            "hours": _day(80, 90, 25),
            "meters": None,
        },
        "limited-battery": {
            "title": "Limited battery capacity",
            "labelled": "simulated",
            "panel_power_kw": 140,
            "limits": limited,
            "hours": _day(80, 45, 15),
            "meters": None,
        },
    }
    # One simulated meter day so the forecast-error screen can show a non-zero error.
    high = specs["high-solar"]["hours"]
    specs["high-solar"]["meters"] = {
        "meter_solar_kw": [round(row["solar_kw"] * 0.92, 3) for row in high],
        "meter_load_kw": [round(row["load_kw"] * 1.03, 3) for row in high],
    }
    return specs


def hand_fixture() -> dict:
    """Four-hour arithmetic from the verification plan, padded to the 24-hour horizon with zeros.

    The check itself compares the first four hours. The product horizon stays 24 hours.
    """
    solar = [6, 1, 6, 0] + [0] * 20
    load = [2, 5, 2, 3] + [0] * 20
    return {
        "title": "Hand-checked allocation fixture",
        "labelled": "hand fixture, not a factory result",
        "panel_power_kw": 6,
        "limits": BatteryLimits(
            power_kw=4,
            capacity_kwh=10,
            soc_min=0.2,
            soc_max=0.9,
            soc_start=0.5,
            daily_cycle_limit=0.4,
        ),
        "hours": [{"hour": hour, "solar_kw": solar[hour], "load_kw": load[hour]} for hour in range(24)],
        "meters": None,
        "active_hours": 4,
    }
