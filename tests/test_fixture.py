"""The hand-checked four-hour fixture from the verification plan."""

import pytest

from solar_balance.engine import plan_both
from solar_balance.limits import BatteryLimits

LIMITS = BatteryLimits(
    power_kw=4,
    capacity_kwh=10,
    soc_min=0.2,
    soc_max=0.9,
    soc_start=0.5,
    daily_cycle_limit=0.4,
)
SOLAR = [6, 1, 6, 0]
LOAD = [2, 5, 2, 3]


def test_main_plan_matches_the_hand_fixture():
    main, rule = plan_both(SOLAR, LOAD, LIMITS)
    powers = [(row.charge_kw, row.discharge_kw) for row in main.hours]
    soc = [main.hours[0].soc_start] + [row.soc_end for row in main.hours]
    assert powers == pytest.approx([(4, 0), (0, 2), (2, 0), (0, 0)], abs=0.01)
    assert soc == pytest.approx([0.50, 0.90, 0.70, 0.90, 0.90], abs=0.001)
    assert main.indicators.throughput_kwh == pytest.approx(8, abs=0.01)
    assert main.indicators.equivalent_cycles == pytest.approx(0.40, abs=0.001)
    assert main.indicators.solar_used_kwh == pytest.approx(11, abs=0.01)
    assert main.indicators.solar_kwh == pytest.approx(13, abs=0.01)
    assert main.indicators.grid_kwh == pytest.approx(5, abs=0.01)
    assert main.indicators.grid_peak_kw == pytest.approx(3, abs=0.01)
    assert main.indicators.unused_surplus_kwh == pytest.approx(2, abs=0.01)
    assert main.indicators.cycle_limit_held
    assert "daily cycle limit" in main.hours[1].reason
    assert "daily cycle limit" in main.hours[2].reason
    assert "solver" not in main.hours[0].reason.lower()


def test_simple_rule_exceeds_the_cycle_limit_and_says_so():
    _, rule = plan_both(SOLAR, LOAD, LIMITS)
    powers = [(row.charge_kw, row.discharge_kw) for row in rule.hours]
    soc = [rule.hours[0].soc_start] + [row.soc_end for row in rule.hours]
    assert powers == pytest.approx([(4, 0), (0, 4), (4, 0), (0, 3)], abs=0.01)
    assert soc == pytest.approx([0.50, 0.90, 0.50, 0.90, 0.60], abs=0.001)
    assert rule.indicators.throughput_kwh == pytest.approx(15, abs=0.01)
    assert rule.indicators.equivalent_cycles == pytest.approx(0.75, abs=0.001)
    assert rule.indicators.solar_used_kwh == pytest.approx(13, abs=0.01)
    assert rule.indicators.grid_kwh == pytest.approx(0, abs=0.01)
    assert rule.indicators.unused_surplus_kwh == pytest.approx(0, abs=0.01)
    assert rule.cycle_limit_exceeded
    assert rule.arm == "simple_rule"


def test_same_inputs_produce_the_same_plan():
    first, _ = plan_both(SOLAR, LOAD, LIMITS)
    second, _ = plan_both(SOLAR, LOAD, LIMITS)
    for left, right in zip(first.hours, second.hours):
        assert left.charge_kw == pytest.approx(right.charge_kw, abs=0.01)
        assert left.soc_end == pytest.approx(right.soc_end, abs=0.001)


def test_losses_are_not_modelled():
    main, _ = plan_both(SOLAR, LOAD, LIMITS)
    energy = LIMITS.soc_start * LIMITS.capacity_kwh
    for row in main.hours:
        energy = energy + row.charge_kw - row.discharge_kw
        assert energy / LIMITS.capacity_kwh == pytest.approx(row.soc_end, abs=0.001)
