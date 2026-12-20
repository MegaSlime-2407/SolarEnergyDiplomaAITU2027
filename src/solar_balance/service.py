"""Build a stored run from a facility file and the engineer's limits."""

from __future__ import annotations

from solar_balance.engine import ArmResult, plan_both
from solar_balance.forecast import ForecastResult, forecast_from_given_series, forecast_from_history, solar_from_irradiance
from solar_balance.limits import BatteryLimits


class FacilityError(ValueError):
    def __init__(self, missing: list[str]):
        self.missing = missing
        super().__init__("missing: " + ", ".join(missing))


def _require(payload: dict, names: list[str]) -> None:
    missing = [name for name in names if payload.get(name) in (None, "", [])]
    if missing:
        raise FacilityError(missing)


def run_facility(payload: dict, limits: BatteryLimits) -> tuple[ForecastResult, ArmResult, ArmResult]:
    """Accept one facility file. Reject it when panel power, load, or the starting charge is absent."""
    if "battery_2" in payload or "second_battery" in payload:
        raise FacilityError(["second battery is out of scope"])
    missing: list[str] = []
    if payload.get("panel_power_kw") in (None, ""):
        missing.append("panel power")
    if not payload.get("hours"):
        missing.append("load")
    if limits.soc_start is None:
        missing.append("initial state of charge")
    if missing:
        raise FacilityError(missing)

    hours = payload["hours"]
    if any("load_kw" not in row or row["load_kw"] is None for row in hours):
        raise FacilityError(["load"])
    source = payload.get("series_role", "forecast")
    if source == "history":
        if any(row.get("solar_kw") is None and row.get("irradiance_wm2") is None for row in hours):
            raise FacilityError(["solar or irradiance"])
        panel = float(payload["panel_power_kw"])
        solar = []
        for row in hours:
            if row.get("solar_kw") is not None:
                solar.append(float(row["solar_kw"]))
            else:
                solar.append(solar_from_irradiance(panel, float(row["irradiance_wm2"])))
        load = [float(row["load_kw"]) for row in hours]
        meters_solar = payload.get("meter_solar_kw")
        meters_load = payload.get("meter_load_kw")
        forecast = forecast_from_history(
            load,
            solar,
            irradiance_wm2=[row.get("irradiance_wm2") or 0.0 for row in hours],
            next_irradiance_wm2=payload.get("next_irradiance_wm2"),
            meter_solar_kw=meters_solar,
            meter_load_kw=meters_load,
        )
    else:
        if len(hours) != 24:
            raise FacilityError(["24 hourly load values"])
        if any(row.get("solar_kw") is None for row in hours):
            raise FacilityError(["solar"])
        forecast = forecast_from_given_series(
            solar_kw=[float(row["solar_kw"]) for row in hours],
            load_kw=[float(row["load_kw"]) for row in hours],
            yesterday_solar_kw=payload.get("yesterday_solar_kw"),
            yesterday_load_kw=payload.get("yesterday_load_kw"),
            meter_solar_kw=payload.get("meter_solar_kw"),
            meter_load_kw=payload.get("meter_load_kw"),
        )
    solar = [row.solar_kw for row in forecast.hours]
    load = [row.load_kw for row in forecast.hours]
    main, rule = plan_both(solar, load, limits)
    return forecast, main, rule
