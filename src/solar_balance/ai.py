"""Classify the kind of day from the forecast and the battery limits.

Gradient boosting reads the solar and load series together with capacity, power, and the daily cycle
limit. The linear optimizer still chooses charge and discharge. This model does not change those powers.
"""

from __future__ import annotations

import math

import numpy as np
from sklearn.ensemble import GradientBoostingClassifier

from solar_balance.forecast import ForecastResult
from solar_balance.limits import BatteryLimits

PATTERNS = ("high_solar", "low_solar", "high_demand", "limited_storage")
PATTERN_TEXT = {
    "high_solar": "high solar generation",
    "low_solar": "low solar generation",
    "high_demand": "high facility demand",
    "limited_storage": "limited battery capacity",
}

_model: GradientBoostingClassifier | None = None


def _bell(hour: int, peak: float) -> float:
    if hour < 6 or hour > 18:
        return 0.0
    return max(0.0, peak * math.sin((hour - 6) * math.pi / 12))


def _features(solar: list[float], load: list[float], limits: BatteryLimits) -> list[float]:
    solar_kwh = float(sum(solar))
    load_kwh = float(sum(load))
    surplus_kwh = float(sum(max(0.0, solar_kw - load_kw) for solar_kw, load_kw in zip(solar, load)))
    usable_kwh = (limits.soc_max - limits.soc_min) * limits.capacity_kwh
    return [
        max(solar),
        solar_kwh,
        sum(load) / len(load),
        max(load),
        solar_kwh / max(load_kwh, 1e-6),
        limits.capacity_kwh,
        limits.power_kw,
        usable_kwh,
        limits.daily_cycle_limit,
        surplus_kwh,
    ]


def _sample_day(rng: np.random.Generator, solar_peak: float, load_base: float, load_swing: float) -> tuple[list[float], list[float]]:
    solar: list[float] = []
    load: list[float] = []
    for hour in range(24):
        solar_kw = _bell(hour, solar_peak) * (1.0 + float(rng.normal(0.0, 0.04)))
        shape = 0.5 + 0.5 * math.sin((hour - 8) * math.pi / 12)
        load_kw = (load_base + load_swing * shape) * (1.0 + float(rng.normal(0.0, 0.03)))
        solar.append(max(0.0, solar_kw))
        load.append(max(0.0, load_kw))
    return solar, load


def _train() -> GradientBoostingClassifier:
    rng = np.random.default_rng(0)
    rows: list[list[float]] = []
    labels: list[str] = []
    recipes = {
        "high_solar": (100.0, 140.0, 38.0, 55.0, 8.0, 18.0, 80.0, 140.0, 30.0, 50.0, 0.8, 1.2),
        "low_solar": (8.0, 35.0, 38.0, 55.0, 8.0, 18.0, 80.0, 140.0, 30.0, 50.0, 0.8, 1.2),
        "high_demand": (50.0, 95.0, 80.0, 120.0, 12.0, 30.0, 80.0, 140.0, 30.0, 50.0, 0.8, 1.2),
        "limited_storage": (55.0, 120.0, 35.0, 60.0, 8.0, 18.0, 8.0, 30.0, 4.0, 15.0, 0.2, 0.6),
    }
    for pattern, bounds in recipes.items():
        solar_lo, solar_hi, load_lo, load_hi, swing_lo, swing_hi, cap_lo, cap_hi, power_lo, power_hi, cycle_lo, cycle_hi = bounds
        for _ in range(48):
            solar, load = _sample_day(
                rng,
                float(rng.uniform(solar_lo, solar_hi)),
                float(rng.uniform(load_lo, load_hi)),
                float(rng.uniform(swing_lo, swing_hi)),
            )
            limits = BatteryLimits(
                power_kw=float(rng.uniform(power_lo, power_hi)),
                capacity_kwh=float(rng.uniform(cap_lo, cap_hi)),
                soc_min=0.2,
                soc_max=0.95 if pattern != "limited_storage" else 0.9,
                soc_start=0.55,
                daily_cycle_limit=float(rng.uniform(cycle_lo, cycle_hi)),
            )
            rows.append(_features(solar, load, limits))
            labels.append(pattern)
    model = GradientBoostingClassifier(
        n_estimators=60,
        max_depth=3,
        learning_rate=0.08,
        random_state=0,
    )
    model.fit(np.asarray(rows), np.asarray(labels))
    return model


def _classifier() -> GradientBoostingClassifier:
    global _model
    if _model is None:
        _model = _train()
    return _model


def _agreement(forecast: ForecastResult) -> tuple[str, float | None]:
    gaps: list[float] = []
    solar_level: list[float] = []
    for row in forecast.hours:
        if row.persistence_solar_kw is None:
            return "not_comparable", None
        gaps.append(abs(row.solar_kw - row.persistence_solar_kw))
        solar_level.append(row.solar_kw)
    mean_gap = float(np.mean(gaps))
    scale = max(float(np.mean(solar_level)), 1.0)
    agreement = "close" if mean_gap / scale <= 0.2 else "apart"
    return agreement, round(mean_gap, 4)


def assess_day(forecast: ForecastResult, limits: BatteryLimits) -> dict[str, object]:
    """Name the day. The returned flag changes_the_plan is false."""
    solar = [row.solar_kw for row in forecast.hours]
    load = [row.load_kw for row in forecast.hours]
    model = _classifier()
    features = np.asarray([_features(solar, load, limits)])
    pattern = str(model.predict(features)[0])
    probabilities = model.predict_proba(features)[0]
    by_label = {str(label): round(float(probability), 4) for label, probability in zip(model.classes_, probabilities)}
    confidence = by_label[pattern]
    agreement, mean_gap = _agreement(forecast)
    phrase = PATTERN_TEXT[pattern]
    note = (
        f"Gradient boosting classifies this day as {phrase}. "
        f"Confidence is {confidence:.2f}. The classification does not change charge or discharge."
    )
    if forecast.main_method == "persistence_because_history_is_short":
        note += " The forecast itself equals same-as-yesterday because the history is shorter than two days."
    if agreement == "not_comparable":
        note += " Same-as-yesterday is not available, so the two forecasts are not compared."
    elif mean_gap is not None:
        note += f" The main solar forecast and same-as-yesterday differ by {mean_gap:.2f} kW on average."
    return {
        "model": "gradient_boosting_classifier",
        "task": "day_pattern",
        "pattern": pattern,
        "pattern_text": phrase,
        "confidence": confidence,
        "probabilities": by_label,
        "forecast_model": forecast.main_method,
        "persistence_agreement": agreement,
        "mean_abs_solar_gap_kw": mean_gap,
        "changes_the_plan": False,
        "note": note,
    }
