"""Battery limits supplied by the engineer. Losses are not modelled."""

from __future__ import annotations

from pydantic import BaseModel, Field, model_validator


class BatteryLimits(BaseModel):
    power_kw: float = Field(..., description="Maximum charge or discharge power, kW")
    capacity_kwh: float = Field(..., description="Nominal battery capacity, kWh")
    soc_min: float = Field(..., description="Minimum state of charge, fraction")
    soc_max: float = Field(..., description="Maximum state of charge, fraction")
    soc_start: float = Field(..., description="State of charge at the first hour, fraction")
    daily_cycle_limit: float = Field(..., description="Maximum equivalent cycles in the day")

    @model_validator(mode="after")
    def reject_impossible_limits(self) -> "BatteryLimits":
        problems: list[str] = []
        if self.power_kw < 0:
            problems.append("power")
        if self.capacity_kwh <= 0:
            problems.append("capacity")
        if self.soc_min > self.soc_max:
            problems.append("minimum state of charge above maximum")
        if not 0 <= self.soc_min <= 1 or not 0 <= self.soc_max <= 1:
            problems.append("state of charge window")
        if not 0 <= self.soc_start <= 1:
            problems.append("initial state of charge")
        elif self.soc_min <= self.soc_max and not self.soc_min <= self.soc_start <= self.soc_max:
            problems.append("initial state of charge outside the window")
        if self.daily_cycle_limit < 0:
            problems.append("daily cycle limit")
        if problems:
            raise ValueError("rejected limits: " + ", ".join(problems))
        return self

    @property
    def throughput_limit_kwh(self) -> float:
        """Charge energy plus discharge energy allowed by the daily cycle limit."""
        return self.daily_cycle_limit * 2.0 * self.capacity_kwh
