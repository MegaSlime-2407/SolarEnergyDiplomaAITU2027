import '../../../core/utils/json_utils.dart';

class PlanHour {
  const PlanHour({
    required this.hour,
    required this.solarKw,
    required this.loadKw,
    required this.chargeKw,
    required this.dischargeKw,
    required this.batteryKw,
    required this.socStart,
    required this.socEnd,
    required this.gridKw,
    required this.unusedSurplusKw,
    required this.solarUsedKw,
    required this.reason,
  });

  final int hour;
  final double solarKw;
  final double loadKw;
  final double chargeKw;
  final double dischargeKw;

  /// Плюс — заряд, минус — разряд (так в бэкенде: charge_kw − discharge_kw).
  final double batteryKw;

  /// Уровень заряда долей от 0 до 1 (0.60 = 60%).
  final double socStart;
  final double socEnd;
  final double gridKw;
  final double unusedSurplusKw;
  final double solarUsedKw;

  final String reason;

  double get socEndPct => socEnd * 100;
  bool get isCharging => batteryKw > 0.05;
  bool get isDischarging => batteryKw < -0.05;

  factory PlanHour.fromJson(Map<String, dynamic> j) => PlanHour(
    hour: asInt(j['hour']),
    solarKw: asDouble(j['solar_kw']),
    loadKw: asDouble(j['load_kw']),
    chargeKw: asDouble(j['charge_kw']),
    dischargeKw: asDouble(j['discharge_kw']),
    batteryKw: asDouble(j['battery_kw']),
    socStart: asDouble(j['soc_start']),
    socEnd: asDouble(j['soc_end']),
    gridKw: asDouble(j['grid_kw']),
    unusedSurplusKw: asDouble(j['unused_surplus_kw']),
    solarUsedKw: asDouble(j['solar_used_kw']),
    reason: (j['reason'] ?? '') as String,
  );
}

class Indicators {
  const Indicators({
    required this.solarKwh,
    required this.solarUsedKwh,
    required this.solarUtilization,
    required this.gridKwh,
    required this.gridPeakKw,
    required this.unusedSurplusKwh,
    required this.throughputKwh,
    required this.equivalentCycles,
    required this.cycleLimitHeld,
    required this.limitsOk,
    required this.failingHours,
  });

  final double solarKwh;
  final double solarUsedKwh;

  /// Доля от 0 до 1. `null`, когда выработки нет: доля не определена.
  final double? solarUtilization;
  final double gridKwh;
  final double gridPeakKw;
  final double unusedSurplusKwh;
  final double throughputKwh;
  final double equivalentCycles;
  final bool cycleLimitHeld;
  final bool limitsOk;
  final List<int> failingHours;

  factory Indicators.fromJson(Map<String, dynamic> j) => Indicators(
    solarKwh: asDouble(j['solar_kwh']),
    solarUsedKwh: asDouble(j['solar_used_kwh']),
    solarUtilization: asDoubleOrNull(j['solar_utilization']),
    gridKwh: asDouble(j['grid_kwh']),
    gridPeakKw: asDouble(j['grid_peak_kw']),
    unusedSurplusKwh: asDouble(j['unused_surplus_kwh']),
    throughputKwh: asDouble(j['throughput_kwh']),
    equivalentCycles: asDouble(j['equivalent_cycles']),
    cycleLimitHeld: (j['cycle_limit_held'] ?? true) as bool,
    limitsOk: (j['limits_ok'] ?? true) as bool,
    failingHours: [
      for (final h in (j['failing_hours'] as List? ?? [])) asInt(h),
    ],
  );
}

class Arm {
  const Arm({
    required this.name,
    required this.cycleLimitExceeded,
    required this.warning,
    required this.hours,
    required this.indicators,
  });

  final String name;
  final bool cycleLimitExceeded;

  final String? warning;
  final List<PlanHour> hours;
  final Indicators indicators;

  /// Заряд батареи в конце суток, доля от 0 до 1.
  double get finalSoc => hours.isEmpty ? 0 : hours.last.socEnd;

  factory Arm.fromJson(Map<String, dynamic> j) => Arm(
    name: (j['arm'] ?? '') as String,
    cycleLimitExceeded: (j['cycle_limit_exceeded'] ?? false) as bool,
    warning: j['warning'] as String?,
    hours: [
      for (final h in (j['hours'] as List? ?? []))
        PlanHour.fromJson(h as Map<String, dynamic>),
    ],
    indicators: Indicators.fromJson(j['indicators'] as Map<String, dynamic>),
  );
}

enum PlanMode { main, simpleRule }
