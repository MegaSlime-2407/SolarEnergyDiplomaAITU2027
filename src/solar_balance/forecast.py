"""Next-day forecast: gradient boosting, with same-as-yesterday beside it.

The plan step is one hour. Both series have 24 values. No value is negative.
A deep sequence model is not used.
"""

from __future__ import annotations

import json
from dataclasses import dataclass

import numpy as np
from sklearn.ensemble import GradientBoostingRegressor

HORIZON = 24
ML_FEATURES = ("hour", "load_lag_24_kw", "solar_lag_24_kw", "irradiance_wm2")


@dataclass(frozen=True)
class HourForecast:
    hour: int
    solar_kw: float
    load_kw: float
    persistence_solar_kw: float | None
    persistence_load_kw: float | None
    meter_solar_kw: float | None
    meter_load_kw: float | None


@dataclass(frozen=True)
class MlReport:
    """Training record for the solar and load regressors. It does not choose charge or discharge."""

    algorithm: str
    trained: bool
    features: tuple[str, ...]
    training_rows: int
    holdout_hours: int
    holdout_mae_solar_kw: float | None
    holdout_mae_load_kw: float | None
    solar_importance: tuple[tuple[str, float], ...]
    load_importance: tuple[tuple[str, float], ...]
    note: str

    def as_dict(self) -> dict[str, object]:
        return {
            "algorithm": self.algorithm,
            "trained": self.trained,
            "features": list(self.features),
            "training_rows": self.training_rows,
            "holdout_hours": self.holdout_hours,
            "holdout_mae_solar_kw": self.holdout_mae_solar_kw,
            "holdout_mae_load_kw": self.holdout_mae_load_kw,
            "solar_importance": dict(self.solar_importance),
            "load_importance": dict(self.load_importance),
            "changes_the_plan": False,
            "note": self.note,
        }


def ml_report_from_json(raw: str | None) -> MlReport:
    if not raw:
        return _untrained("Training detail was not stored for this run.")
    data = json.loads(raw)
    return MlReport(
        algorithm=data["algorithm"],
        trained=bool(data["trained"]),
        features=tuple(data["features"]),
        training_rows=int(data["training_rows"]),
        holdout_hours=int(data["holdout_hours"]),
        holdout_mae_solar_kw=data["holdout_mae_solar_kw"],
        holdout_mae_load_kw=data["holdout_mae_load_kw"],
        solar_importance=tuple(data["solar_importance"].items()),
        load_importance=tuple(data["load_importance"].items()),
        note=data["note"],
    )


@dataclass(frozen=True)
class ForecastResult:
    main_method: str
    persistence_method: str
    meters: str
    note: str
    hours: tuple[HourForecast, ...]
    mae_main_solar: float | None
    mae_persistence_solar: float | None
    mae_main_load: float | None
    mae_persistence_load: float | None
    ml: MlReport


def solar_from_irradiance(panel_power_kw: float, irradiance_wm2: float) -> float:
    """Linear clear-sky stand-in. Irradiance is W/m2. The result cannot exceed panel power."""
    if irradiance_wm2 <= 0 or panel_power_kw <= 0:
        return 0.0
    return min(panel_power_kw, panel_power_kw * irradiance_wm2 / 1000.0)


def _mae(forecast: list[float], meter: list[float]) -> float:
    return float(np.mean(np.abs(np.asarray(forecast) - np.asarray(meter))))


def _regressor() -> GradientBoostingRegressor:
    return GradientBoostingRegressor(
        n_estimators=80,
        max_depth=3,
        learning_rate=0.08,
        random_state=0,
    )


def _importance(values: np.ndarray) -> tuple[tuple[str, float], ...]:
    return tuple((name, round(float(weight), 4)) for name, weight in zip(ML_FEATURES, values))


def _holdout_mae(features: np.ndarray, target: np.ndarray) -> float | None:
    """Score the last 24 training hours. The forecast fit still uses every training hour."""
    if len(target) < HORIZON * 2:
        return None
    model = _regressor()
    model.fit(features[:-HORIZON], target[:-HORIZON])
    predicted = np.maximum(model.predict(features[-HORIZON:]), 0.0)
    return round(float(np.mean(np.abs(predicted - target[-HORIZON:]))), 4)


def _fit_predict(features: np.ndarray, target: np.ndarray, future: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    model = _regressor()
    model.fit(features, target)
    predicted = np.maximum(model.predict(future), 0.0)
    return predicted, model.feature_importances_


def _untrained(note: str) -> MlReport:
    return MlReport(
        algorithm="gradient_boosting",
        trained=False,
        features=ML_FEATURES,
        training_rows=0,
        holdout_hours=0,
        holdout_mae_solar_kw=None,
        holdout_mae_load_kw=None,
        solar_importance=(),
        load_importance=(),
        note=note,
    )


def forecast_from_history(
    load_kw: list[float],
    solar_kw: list[float],
    irradiance_wm2: list[float] | None = None,
    next_irradiance_wm2: list[float] | None = None,
    meter_solar_kw: list[float] | None = None,
    meter_load_kw: list[float] | None = None,
) -> ForecastResult:
    """Train on the facility history and forecast the next 24 hours.

    Persistence repeats the last 24 hours. Gradient boosting uses the hour,
    the value 24 hours earlier, and irradiance when the file has it.
    """
    n = len(load_kw)
    if n != len(solar_kw):
        raise ValueError("load and solar history must have the same length")
    if n < HORIZON:
        raise ValueError("history must contain at least 24 hours")
    if any(value < 0 for value in load_kw) or any(value < 0 for value in solar_kw):
        raise ValueError("history must not contain a negative power")

    persistence_load = load_kw[-HORIZON:]
    persistence_solar = solar_kw[-HORIZON:]
    irradiance = list(irradiance_wm2) if irradiance_wm2 is not None else [0.0] * n
    if len(irradiance) != n:
        raise ValueError("irradiance history must cover every historical hour")

    note = "Losses are not modelled. The forecast step is one hour."
    ml = _untrained("Gradient boosting needs two days of history, so it was not trained. The forecast repeats the last day.")
    if n < HORIZON * 2:
        main_load = persistence_load
        main_solar = persistence_solar
        method = "persistence_because_history_is_short"
        note += " Gradient boosting needs two days of history, so the main forecast equals same-as-yesterday."
    else:
        rows_x: list[list[float]] = []
        rows_load: list[float] = []
        rows_solar: list[float] = []
        for index in range(HORIZON, n):
            rows_x.append([index % HORIZON, load_kw[index - HORIZON], solar_kw[index - HORIZON], irradiance[index]])
            rows_load.append(load_kw[index])
            rows_solar.append(solar_kw[index])
        future_irradiance = list(next_irradiance_wm2) if next_irradiance_wm2 is not None else irradiance[-HORIZON:]
        if len(future_irradiance) != HORIZON:
            raise ValueError("the next-day irradiance forecast must have 24 values")
        future = [
            [hour, persistence_load[hour], persistence_solar[hour], future_irradiance[hour]]
            for hour in range(HORIZON)
        ]
        features = np.asarray(rows_x)
        load_target = np.asarray(rows_load)
        solar_target = np.asarray(rows_solar)
        future_rows = np.asarray(future)
        load_prediction, load_importance = _fit_predict(features, load_target, future_rows)
        solar_prediction, solar_importance = _fit_predict(features, solar_target, future_rows)
        main_load = load_prediction.tolist()
        main_solar = solar_prediction.tolist()
        holdout_load = _holdout_mae(features, load_target)
        holdout_solar = _holdout_mae(features, solar_target)
        holdout_hours = 0 if holdout_solar is None else HORIZON
        holdout_note = (
            "The holdout is the last 24 training hours. The forecast itself is fit again on the full history."
            if holdout_hours
            else "A 24-hour holdout needs at least three days, so only the full-history fit is reported."
        )
        ml = MlReport(
            algorithm="gradient_boosting",
            trained=True,
            features=ML_FEATURES,
            training_rows=len(rows_load),
            holdout_hours=holdout_hours,
            holdout_mae_solar_kw=holdout_solar,
            holdout_mae_load_kw=holdout_load,
            solar_importance=_importance(solar_importance),
            load_importance=_importance(load_importance),
            note=f"Gradient boosting was trained on {len(rows_load)} historical hours. {holdout_note} Charge and discharge are not learned.",
        )
        method = "gradient_boosting"

    meters_present = meter_solar_kw is not None and meter_load_kw is not None
    mae_main_solar = mae_pers_solar = mae_main_load = mae_pers_load = None
    if meters_present:
        if len(meter_solar_kw) != HORIZON or len(meter_load_kw) != HORIZON:
            raise ValueError("meter readings for the forecast day must have 24 values")
        if any(value < 0 for value in meter_solar_kw) or any(value < 0 for value in meter_load_kw):
            raise ValueError("meter readings must not be negative")
        mae_main_solar = _mae(main_solar, meter_solar_kw)
        mae_pers_solar = _mae(persistence_solar, meter_solar_kw)
        mae_main_load = _mae(main_load, meter_load_kw)
        mae_pers_load = _mae(persistence_load, meter_load_kw)
        meter_state = "present"
    else:
        meter_state = "absent"
        note += " Meter readings are absent, so the forecast error is not a number."

    hours = tuple(
        HourForecast(
            hour=hour,
            solar_kw=float(main_solar[hour]),
            load_kw=float(main_load[hour]),
            persistence_solar_kw=float(persistence_solar[hour]),
            persistence_load_kw=float(persistence_load[hour]),
            meter_solar_kw=None if meter_solar_kw is None else float(meter_solar_kw[hour]),
            meter_load_kw=None if meter_load_kw is None else float(meter_load_kw[hour]),
        )
        for hour in range(HORIZON)
    )
    return ForecastResult(
        main_method=method,
        persistence_method="same_as_yesterday",
        meters=meter_state,
        note=note,
        hours=hours,
        mae_main_solar=mae_main_solar,
        mae_persistence_solar=mae_pers_solar,
        mae_main_load=mae_main_load,
        mae_persistence_load=mae_pers_load,
        ml=ml,
    )


def forecast_from_given_series(
    solar_kw: list[float],
    load_kw: list[float],
    yesterday_solar_kw: list[float] | None = None,
    yesterday_load_kw: list[float] | None = None,
    meter_solar_kw: list[float] | None = None,
    meter_load_kw: list[float] | None = None,
) -> ForecastResult:
    """Use the file's next-day powers directly. This is how the hand fixture checks allocation."""
    if len(solar_kw) != HORIZON or len(load_kw) != HORIZON:
        raise ValueError("a given forecast must contain 24 hourly values")
    if any(value < 0 for value in solar_kw) or any(value < 0 for value in load_kw):
        raise ValueError("a given forecast must not contain a negative power")
    if yesterday_solar_kw is None or yesterday_load_kw is None:
        persistence_method = "unavailable"
        persistence_solar = [None] * HORIZON
        persistence_load = [None] * HORIZON
        note = "Same-as-yesterday is unavailable because the file has no previous day. The plan uses the given 24 hourly values."
    else:
        if len(yesterday_solar_kw) != HORIZON or len(yesterday_load_kw) != HORIZON:
            raise ValueError("yesterday's series must contain 24 hourly values")
        persistence_method = "same_as_yesterday"
        persistence_solar = yesterday_solar_kw
        persistence_load = yesterday_load_kw
        note = "The main series is the given forecast. Same-as-yesterday is the previous day in the file."
    meters_present = meter_solar_kw is not None and meter_load_kw is not None
    maes: dict[str, float | None] = {
        "mae_main_solar": None,
        "mae_persistence_solar": None,
        "mae_main_load": None,
        "mae_persistence_load": None,
    }
    if meters_present:
        if len(meter_solar_kw) != HORIZON or len(meter_load_kw) != HORIZON:
            raise ValueError("meter readings for the forecast day must have 24 values")
        maes["mae_main_solar"] = _mae(solar_kw, meter_solar_kw)
        maes["mae_main_load"] = _mae(load_kw, meter_load_kw)
        if persistence_method == "same_as_yesterday":
            maes["mae_persistence_solar"] = _mae(yesterday_solar_kw, meter_solar_kw)
            maes["mae_persistence_load"] = _mae(yesterday_load_kw, meter_load_kw)
        meter_state = "present"
    else:
        meter_state = "absent"
        note += " Meter readings are absent, so the forecast error is not shown as zero."
    hours = tuple(
        HourForecast(
            hour=hour,
            solar_kw=float(solar_kw[hour]),
            load_kw=float(load_kw[hour]),
            persistence_solar_kw=None if persistence_solar[hour] is None else float(persistence_solar[hour]),
            persistence_load_kw=None if persistence_load[hour] is None else float(persistence_load[hour]),
            meter_solar_kw=None if not meters_present else float(meter_solar_kw[hour]),
            meter_load_kw=None if not meters_present else float(meter_load_kw[hour]),
        )
        for hour in range(HORIZON)
    )
    return ForecastResult(
        main_method="given_series",
        persistence_method=persistence_method,
        meters=meter_state,
        note=note,
        hours=hours,
        **maes,
        ml=_untrained("The file already gave the 24 hourly powers, so the regressor was not trained. The plan uses those powers."),
    )
