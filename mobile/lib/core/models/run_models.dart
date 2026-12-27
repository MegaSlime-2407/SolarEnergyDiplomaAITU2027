import '../../features/plan/domain/plan_models.dart';
import '../utils/json_utils.dart';

/// Пределы батареи. На сервере заряд хранится долей: 0.20 = 20%.
class Limits {
  const Limits({
    required this.powerKw,
    required this.capacityKwh,
    required this.socMin,
    required this.socMax,
    required this.socStart,
    required this.dailyCycleLimit,
  });

  final double powerKw;
  final double capacityKwh;
  final double socMin;
  final double socMax;
  final double socStart;
  final double dailyCycleLimit;

  factory Limits.fromJson(Map<String, dynamic> j) => Limits(
    powerKw: asDouble(j['power_kw']),
    capacityKwh: asDouble(j['capacity_kwh']),
    socMin: asDouble(j['soc_min']),
    socMax: asDouble(j['soc_max']),
    socStart: asDouble(j['soc_start']),
    dailyCycleLimit: asDouble(j['daily_cycle_limit']),
  );

  Map<String, dynamic> toJson() => {
    'power_kw': powerKw,
    'capacity_kwh': capacityKwh,
    'soc_min': socMin,
    'soc_max': socMax,
    'soc_start': socStart,
    'daily_cycle_limit': dailyCycleLimit,
  };
}

class Scenario {
  const Scenario({required this.name, required this.title});

  final String name;
  final String title;

  factory Scenario.fromJson(Map<String, dynamic> j) => Scenario(
    name: (j['name'] ?? '') as String,
    title: (j['title'] ?? j['name'] ?? '') as String,
  );
}

class ForecastHour {
  const ForecastHour({
    required this.hour,
    required this.solarKw,
    required this.loadKw,
    required this.persistenceSolarKw,
    required this.persistenceLoadKw,
    required this.meterSolarKw,
    required this.meterLoadKw,
  });

  final int hour;
  final double solarKw;
  final double loadKw;

  /// Прогноз «как вчера». `null`, если данных за вчера нет.
  final double? persistenceSolarKw;
  final double? persistenceLoadKw;

  /// Показания счётчика. `null`, если счётчика нет.
  final double? meterSolarKw;
  final double? meterLoadKw;

  factory ForecastHour.fromJson(Map<String, dynamic> j) => ForecastHour(
    hour: asInt(j['hour']),
    solarKw: asDouble(j['solar_kw']),
    loadKw: asDouble(j['load_kw']),
    persistenceSolarKw: asDoubleOrNull(j['persistence_solar_kw']),
    persistenceLoadKw: asDoubleOrNull(j['persistence_load_kw']),
    meterSolarKw: asDoubleOrNull(j['meter_solar_kw']),
    meterLoadKw: asDoubleOrNull(j['meter_load_kw']),
  );
}

class Forecast {
  const Forecast({
    required this.mainMethod,
    required this.persistenceMethod,
    required this.meters,
    required this.note,
    required this.maeMainSolar,
    required this.maePersistenceSolar,
    required this.maeMainLoad,
    required this.maePersistenceLoad,
    required this.hours,
  });

  final String mainMethod;
  final String persistenceMethod;

  /// "present" или "absent". Без счётчика ошибка не считается и не равна нулю.
  final String meters;
  final String note;
  final double? maeMainSolar;
  final double? maePersistenceSolar;
  final double? maeMainLoad;
  final double? maePersistenceLoad;
  final List<ForecastHour> hours;

  bool get hasMeters => meters == 'present';

  factory Forecast.fromJson(Map<String, dynamic> j) => Forecast(
    mainMethod: (j['main_method'] ?? '') as String,
    persistenceMethod: (j['persistence_method'] ?? '') as String,
    meters: (j['meters'] ?? 'absent') as String,
    note: (j['note'] ?? '') as String,
    maeMainSolar: asDoubleOrNull(j['mae_main_solar']),
    maePersistenceSolar: asDoubleOrNull(j['mae_persistence_solar']),
    maeMainLoad: asDoubleOrNull(j['mae_main_load']),
    maePersistenceLoad: asDoubleOrNull(j['mae_persistence_load']),
    hours: [
      for (final h in (j['hours'] as List? ?? []))
        ForecastHour.fromJson(h as Map<String, dynamic>),
    ],
  );
}

class Comparison {
  const Comparison({
    required this.mainMeetsLimits,
    required this.simpleRuleMeetsLimits,
    required this.feasibleMainRemainsValid,
    required this.note,
    required this.solarUtilizationMain,
    required this.solarUtilizationSimpleRule,
  });

  final bool mainMeetsLimits;
  final bool simpleRuleMeetsLimits;
  final bool feasibleMainRemainsValid;
  final String note;
  final double? solarUtilizationMain;
  final double? solarUtilizationSimpleRule;

  factory Comparison.fromJson(Map<String, dynamic> j) => Comparison(
    mainMeetsLimits: (j['main_meets_limits'] ?? true) as bool,
    simpleRuleMeetsLimits: (j['simple_rule_meets_limits'] ?? true) as bool,
    feasibleMainRemainsValid:
        (j['feasible_main_remains_valid'] ?? false) as bool,
    note: (j['note'] ?? '') as String,
    solarUtilizationMain: asDoubleOrNull(j['solar_utilization_main']),
    solarUtilizationSimpleRule: asDoubleOrNull(
      j['solar_utilization_simple_rule'],
    ),
  );
}

class Run {
  const Run({
    required this.id,
    required this.facilityName,
    required this.labelled,
    required this.panelPowerKw,
    required this.limits,
    required this.previousLimits,
    required this.decision,
    required this.forecast,
    required this.main,
    required this.simpleRule,
    required this.comparison,
  });

  final String id;
  final String facilityName;
  final String labelled;
  final double panelPowerKw;
  final Limits limits;
  final Limits? previousLimits;

  final String? decision;
  final Forecast forecast;
  final Arm main;
  final Arm simpleRule;
  final Comparison comparison;

  Arm arm(PlanMode mode) => mode == PlanMode.main ? main : simpleRule;

  factory Run.fromJson(Map<String, dynamic> j) => Run(
    id: (j['id'] ?? '') as String,
    facilityName: (j['facility_name'] ?? '') as String,
    labelled: (j['labelled'] ?? '') as String,
    panelPowerKw: asDouble(j['panel_power_kw']),
    limits: Limits.fromJson(j['limits'] as Map<String, dynamic>),
    previousLimits: j['previous_limits'] == null
        ? null
        : Limits.fromJson(j['previous_limits'] as Map<String, dynamic>),
    decision: j['decision'] as String?,
    forecast: Forecast.fromJson(j['forecast'] as Map<String, dynamic>),
    main: Arm.fromJson(j['main'] as Map<String, dynamic>),
    simpleRule: Arm.fromJson(j['simple_rule'] as Map<String, dynamic>),
    comparison: Comparison.fromJson(j['comparison'] as Map<String, dynamic>),
  );
}

class RunSummary {
  const RunSummary({
    required this.id,
    required this.createdAt,
    required this.facilityName,
    required this.decision,
    required this.comparison,
  });

  final String id;
  final DateTime? createdAt;
  final String facilityName;
  final String? decision;
  final Comparison comparison;

  factory RunSummary.fromJson(Map<String, dynamic> j) => RunSummary(
    id: (j['id'] ?? '') as String,
    createdAt: DateTime.tryParse((j['created_at'] ?? '') as String),
    facilityName: (j['facility_name'] ?? '') as String,
    decision: j['decision'] as String?,
    comparison: Comparison.fromJson(j['comparison'] as Map<String, dynamic>),
  );
}
