"""Main 24-hour plan and the simple-rule baseline.

Losses are not modelled. Efficiency is 1, so stored energy updates as
E(t+1) = E(t) + charge - discharge. Equivalent cycles are
(charge energy + discharge energy) / (2 * nominal capacity).

The battery is never charged from the grid, and the software never writes a set-point.
"""

from __future__ import annotations

from dataclasses import dataclass

import numpy as np
from scipy.optimize import linprog

from solar_balance.limits import BatteryLimits

TOL = 1e-6


@dataclass(frozen=True)
class HourPlan:
    hour: int
    solar_kw: float
    load_kw: float
    charge_kw: float
    discharge_kw: float
    soc_start: float
    soc_end: float
    grid_kw: float
    unused_surplus_kw: float
    solar_used_kw: float
    reason: str

    @property
    def battery_kw(self) -> float:
        """Positive when charging, negative when discharging, as in the prototype table."""
        return self.charge_kw - self.discharge_kw


@dataclass(frozen=True)
class Indicators:
    solar_kwh: float
    solar_used_kwh: float
    solar_utilization: float | None
    grid_kwh: float
    grid_peak_kw: float
    unused_surplus_kwh: float
    throughput_kwh: float
    equivalent_cycles: float
    cycle_limit_held: bool
    limits_ok: bool
    failing_hours: tuple[int, ...]


@dataclass(frozen=True)
class ArmResult:
    arm: str
    hours: tuple[HourPlan, ...]
    indicators: Indicators
    cycle_limit_exceeded: bool


def comparison_from_arms(main: ArmResult, rule: ArmResult) -> dict[str, object]:
    """Say whether each calculation is a successful result. A rule that breaks a limit is not one."""
    main_ok = main.indicators.limits_ok
    rule_ok = rule.indicators.limits_ok
    if not main_ok:
        note = "The main plan breaks a battery limit. Failing hours are listed on that plan."
    elif not rule_ok:
        note = (
            "The simple rule exceeded a battery limit. Its higher solar use is not a successful result. "
            "The feasible main plan remains valid."
        )
    else:
        note = "Both calculations stayed inside the battery limits."
    return {
        "main_meets_limits": main_ok,
        "simple_rule_meets_limits": rule_ok,
        "simple_rule_is_a_successful_result": rule_ok,
        "feasible_main_remains_valid": main_ok and not rule_ok,
        "solar_utilization_main": main.indicators.solar_utilization,
        "solar_utilization_simple_rule": rule.indicators.solar_utilization,
        "grid_kwh_main": round(main.indicators.grid_kwh, 4),
        "grid_kwh_simple_rule": round(rule.indicators.grid_kwh, 4),
        "unused_surplus_kwh_main": round(main.indicators.unused_surplus_kwh, 4),
        "unused_surplus_kwh_simple_rule": round(rule.indicators.unused_surplus_kwh, 4),
        "equivalent_cycles_main": round(main.indicators.equivalent_cycles, 4),
        "equivalent_cycles_simple_rule": round(rule.indicators.equivalent_cycles, 4),
        "note": note,
    }


def simple_rule(solar: list[float], load: list[float], limits: BatteryLimits) -> list[tuple[float, float]]:
    """Solar covers the load first. Surplus charges. A deficit uses the battery, then the grid.

    The rule does not look ahead and does not keep the daily cycle limit.
    """
    energy = limits.soc_start * limits.capacity_kwh
    e_min = limits.soc_min * limits.capacity_kwh
    e_max = limits.soc_max * limits.capacity_kwh
    steps: list[tuple[float, float]] = []
    for pv, demand in zip(solar, load):
        surplus = max(0.0, pv - demand)
        deficit = max(0.0, demand - pv)
        charge = min(surplus, limits.power_kw, max(0.0, e_max - energy))
        discharge = min(deficit, limits.power_kw, max(0.0, energy - e_min))
        energy = energy + charge - discharge
        steps.append((charge, discharge))
    return steps


def optimize(solar: list[float], load: list[float], limits: BatteryLimits) -> list[tuple[float, float]]:
    """Linear program: maximise solar used on site over the horizon.

    Solar used on site is energy that serves the load or charges the battery.
    Power, the state-of-charge window, and the daily cycle limit are hard constraints.
    """
    n = len(solar)
    if n == 0:
        return []
    capacity = limits.capacity_kwh
    e_min = limits.soc_min * capacity
    e_max = limits.soc_max * capacity
    e0 = limits.soc_start * capacity
    # Variable order per hour: charge, discharge, solar serving the load.
    cost = np.zeros(3 * n)
    rows: list[np.ndarray] = []
    rhs: list[float] = []
    throughput = np.zeros(3 * n)
    for t in range(n):
        cost[3 * t] = -1.0 + 1e-6
        cost[3 * t + 1] = 1e-6
        cost[3 * t + 2] = -1.0
        throughput[3 * t] = 1.0
        throughput[3 * t + 1] = 1.0
    rows.append(throughput)
    rhs.append(limits.throughput_limit_kwh)
    for t in range(n):
        to_load_only = np.zeros(3 * n)
        to_load_only[3 * t + 2] = 1.0
        rows.append(to_load_only.copy())
        rhs.append(solar[t])
        rows.append(to_load_only.copy())
        rhs.append(load[t])
        charge_and_load = np.zeros(3 * n)
        charge_and_load[3 * t] = 1.0
        charge_and_load[3 * t + 2] = 1.0
        rows.append(charge_and_load)
        rhs.append(solar[t])
        discharge_and_load = np.zeros(3 * n)
        discharge_and_load[3 * t + 1] = 1.0
        discharge_and_load[3 * t + 2] = 1.0
        rows.append(discharge_and_load)
        rhs.append(load[t])
        above = np.zeros(3 * n)
        below = np.zeros(3 * n)
        for k in range(t + 1):
            above[3 * k] = 1.0
            above[3 * k + 1] = -1.0
            below[3 * k] = -1.0
            below[3 * k + 1] = 1.0
        rows.append(above)
        rhs.append(e_max - e0)
        rows.append(below)
        rhs.append(e0 - e_min)
    bounds = []
    for _ in range(n):
        bounds.append((0, limits.power_kw))
        bounds.append((0, limits.power_kw))
        bounds.append((0, None))
    result = linprog(
        cost,
        A_ub=np.vstack(rows),
        b_ub=np.asarray(rhs),
        bounds=bounds,
        method="highs",
    )
    if not result.success:
        raise RuntimeError(f"the day-ahead optimizer did not find a feasible plan ({result.message})")
    values = [0.0 if abs(item) < 1e-8 else float(item) for item in result.x]
    return [(values[3 * t], values[3 * t + 1]) for t in range(n)]


def _reason(
    *,
    solar_kw: float,
    load_kw: float,
    charge_kw: float,
    discharge_kw: float,
    soc_start: float,
    soc_end: float,
    limits: BatteryLimits,
    throughput_after_kwh: float,
) -> str:
    surplus = max(0.0, solar_kw - load_kw)
    deficit = max(0.0, load_kw - solar_kw)
    room = max(0.0, (limits.soc_max - soc_start) * limits.capacity_kwh)
    available = max(0.0, (soc_start - limits.soc_min) * limits.capacity_kwh)
    myopic_charge = min(surplus, limits.power_kw, room)
    myopic_discharge = min(deficit, limits.power_kw, available)
    cycle_tight = throughput_after_kwh >= limits.throughput_limit_kwh - 1e-4
    at_max = soc_end >= limits.soc_max - 1e-4
    at_min = soc_end <= limits.soc_min + 1e-4
    parts: list[str] = []
    if charge_kw > 1e-4:
        parts.append("Surplus goes to the battery")
        if charge_kw + 1e-3 < surplus:
            if at_max:
                parts.append("Charge is limited by the maximum state of charge")
            if charge_kw >= limits.power_kw - 1e-3:
                parts.append("Charge is limited by the power limit")
            if cycle_tight or charge_kw + 1e-3 < myopic_charge:
                parts.append("Charge is limited by the daily cycle limit")
    elif discharge_kw > 1e-4:
        parts.append("Battery covers the deficit")
        if discharge_kw + 1e-3 < deficit:
            if at_min:
                parts.append("Discharge is limited by the minimum state of charge")
            if discharge_kw >= limits.power_kw - 1e-3:
                parts.append("Discharge is limited by the power limit")
            if cycle_tight or discharge_kw + 1e-3 < myopic_discharge:
                parts.append("Discharge is limited by the daily cycle limit")
    elif surplus > 1e-4:
        if at_max:
            parts.append("Surplus is unused because the battery is at its maximum state of charge")
        elif cycle_tight:
            parts.append("Surplus is unused because the daily cycle limit is used up")
        else:
            parts.append("Surplus is unused")
    elif deficit > 1e-4:
        if cycle_tight:
            parts.append("The grid covers the deficit because the daily cycle limit is used up")
        elif at_min:
            parts.append("The grid covers the deficit because the battery is at its minimum state of charge")
        else:
            parts.append("The grid covers the deficit")
    else:
        parts.append("Solar matches the load")
    return ". ".join(parts)


def build_arm(
    arm: str,
    solar: list[float],
    load: list[float],
    limits: BatteryLimits,
    powers: list[tuple[float, float]],
) -> ArmResult:
    energy = limits.soc_start * limits.capacity_kwh
    hours: list[HourPlan] = []
    throughput = 0.0
    failing: list[int] = []
    for hour, ((charge, discharge), pv, demand) in enumerate(zip(powers, solar, load)):
        soc_start = energy / limits.capacity_kwh
        solar_to_load = min(pv, demand)
        # Charge only from surplus. If a solver returns a trace that breaks this, the checker flags the hour.
        surplus = max(0.0, pv - demand)
        charge_from_solar = min(charge, surplus)
        unused = max(0.0, pv - solar_to_load - charge_from_solar)
        grid = max(0.0, demand - solar_to_load - discharge)
        energy = energy + charge - discharge
        soc_end = energy / limits.capacity_kwh
        throughput += charge + discharge
        hour_ok = (
            charge >= -TOL
            and discharge >= -TOL
            and charge <= limits.power_kw + 1e-3
            and discharge <= limits.power_kw + 1e-3
            and limits.soc_min - 1e-3 <= soc_end <= limits.soc_max + 1e-3
            and charge <= surplus + 1e-3
            and grid >= -TOL
        )
        if not hour_ok:
            failing.append(hour)
        hours.append(
            HourPlan(
                hour=hour,
                solar_kw=pv,
                load_kw=demand,
                charge_kw=charge,
                discharge_kw=discharge,
                soc_start=soc_start,
                soc_end=soc_end,
                grid_kw=grid,
                unused_surplus_kw=unused,
                solar_used_kw=solar_to_load + charge_from_solar,
                reason=_reason(
                    solar_kw=pv,
                    load_kw=demand,
                    charge_kw=charge,
                    discharge_kw=discharge,
                    soc_start=soc_start,
                    soc_end=soc_end,
                    limits=limits,
                    throughput_after_kwh=throughput,
                ),
            )
        )
    solar_kwh = sum(solar)
    solar_used = sum(row.solar_used_kw for row in hours)
    grid_values = [row.grid_kw for row in hours]
    cycle_held = throughput <= limits.throughput_limit_kwh + 1e-3
    if not cycle_held:
        failing.extend(row.hour for row in hours)
    indicators = Indicators(
        solar_kwh=solar_kwh,
        solar_used_kwh=solar_used,
        solar_utilization=(solar_used / solar_kwh) if solar_kwh > TOL else None,
        grid_kwh=sum(grid_values),
        grid_peak_kw=max(grid_values) if grid_values else 0.0,
        unused_surplus_kwh=sum(row.unused_surplus_kw for row in hours),
        throughput_kwh=throughput,
        equivalent_cycles=throughput / (2.0 * limits.capacity_kwh),
        cycle_limit_held=cycle_held,
        limits_ok=cycle_held and not failing,
        failing_hours=tuple(sorted(set(failing))),
    )
    return ArmResult(
        arm=arm,
        hours=tuple(hours),
        indicators=indicators,
        cycle_limit_exceeded=not cycle_held,
    )


def plan_both(solar: list[float], load: list[float], limits: BatteryLimits) -> tuple[ArmResult, ArmResult]:
    if len(solar) != len(load):
        raise ValueError("solar and load must cover the same hours")
    if any(value < -TOL for value in solar) or any(value < -TOL for value in load):
        raise ValueError("solar and load must not be negative")
    main = build_arm("main", solar, load, limits, optimize(solar, load, limits))
    rule = build_arm("simple_rule", solar, load, limits, simple_rule(solar, load, limits))
    return main, rule
