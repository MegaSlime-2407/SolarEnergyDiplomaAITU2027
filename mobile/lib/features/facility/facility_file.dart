import 'package:solarbalance/core/i18n/language.dart';
import 'dart:convert';

const knownColumns = [
  'solar_kw',
  'load_kw',
  'irradiance_wm2',
  'meter_solar_kw',
  'meter_load_kw',
];

const maxFileBytes = 2 * 1024 * 1024;

class FileProblem implements Exception {
  FileProblem(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Прочитанный файл. Строки хранят значения как есть, номер строки в `_line`.
class FacilityFile {
  FacilityFile({
    required this.name,
    required this.format,
    required this.rows,
    required this.panelPower,
    required this.role,
    this.json,
  });

  final String name;

  final String format;
  final List<Map<String, Object?>> rows;
  final double? panelPower;

  final String role;
  final Map<String, dynamic>? json;
}

bool _isEmpty(Object? v) => v == null || (v is String && v.trim().isEmpty);

double? toNumber(Object? v) {
  if (_isEmpty(v) || v is bool) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().trim().replaceAll(',', '.'));
}

FacilityFile parseFacilityFile(String name, String rawText) {
  final text = rawText.replaceFirst('\uFEFF', '').trim();
  if (text.isEmpty) throw FileProblem(tr('Файл пустой.', "The file is empty."));
  final isJson = name.toLowerCase().endsWith('.json') || text.startsWith('{');
  return isJson ? _parseJson(name, text) : _parseCsv(name, text);
}

FacilityFile _parseCsv(String name, String text) {
  final lines = <MapEntry<int, String>>[];
  final all = text.split(RegExp(r'\r?\n'));
  for (var i = 0; i < all.length; i++) {
    if (all[i].replaceAll(RegExp(r'[\s,;]'), '').isNotEmpty) {
      lines.add(MapEntry(i + 1, all[i]));
    }
  }
  if (lines.isEmpty) {
    throw FileProblem(tr('Файл пустой.', "The file is empty."));
  }

  // Excel с русскими настройками сохраняет "10,5;40,2" вместо "10.5,40.2".
  final header = lines.first.value;
  final delimiter = [
    ';',
    '\t',
    ',',
  ].firstWhere(header.contains, orElse: () => ',');
  List<String> split(String line) => line
      .split(delimiter)
      .map(
        (c) =>
            c.trim().replaceAllMapped(RegExp(r'^"(.*)"$'), (m) => m[1]!).trim(),
      )
      .toList();

  final names = split(header).map((n) => n.toLowerCase()).toList();
  final rows = <Map<String, Object?>>[];
  for (final entry in lines.skip(1)) {
    final row = <String, Object?>{'_line': entry.key};
    final cells = split(entry.value);
    for (var i = 0; i < cells.length; i++) {
      if (i < names.length && names[i].isNotEmpty) {
        row[names[i]] = delimiter == ','
            ? cells[i]
            : cells[i].replaceFirst(',', '.');
      }
    }
    rows.add(row);
  }
  final panel = rows.isEmpty ? null : toNumber(rows.first['panel_power_kw']);
  return FacilityFile(
    name: name,
    format: 'csv',
    rows: rows,
    panelPower: panel,
    role: rows.length == 24 ? 'forecast' : 'history',
  );
}

FacilityFile _parseJson(String name, String text) {
  Object? decoded;
  try {
    decoded = jsonDecode(text);
  } catch (_) {
    throw FileProblem(
      tr(
        'Это неправильный JSON. Проверьте скобки, кавычки и запятые.',
        "Invalid JSON. Check brackets, quotes and commas.",
      ),
    );
  }
  if (decoded is! Map<String, dynamic>) {
    throw FileProblem(
      tr(
        'В JSON должен быть один объект с полями panel_power_kw и hours.',
        "Provide a JSON object containing panel_power_kw and hours.",
      ),
    );
  }
  final hours = decoded['hours'] is List ? decoded['hours'] as List : const [];
  final rows = <Map<String, Object?>>[];
  for (var i = 0; i < hours.length; i++) {
    final h = hours[i];
    rows.add({if (h is Map<String, dynamic>) ...h, '_line': i + 1});
  }
  if (decoded['series_role'] != null &&
      !const ['history', 'forecast'].contains(decoded['series_role'])) {
    throw FileProblem(
      tr(
        'В series_role укажите history или forecast.',
        'Set series_role to history or forecast.',
      ),
    );
  }
  final role =
      (decoded['series_role'] as String?) ??
      (rows.length > 24 ? 'history' : 'forecast');
  return FacilityFile(
    name: name,
    format: 'json',
    rows: rows,
    panelPower: toNumber(decoded['panel_power_kw']),
    role: role,
    json: decoded,
  );
}

class ColumnProblem {
  const ColumnProblem(this.missing, this.text);
  final bool missing;
  final String text;
}

ColumnProblem? columnProblem(List<Map<String, Object?>> rows, String column) {
  if (rows.every((r) => _isEmpty(r[column]))) {
    return ColumnProblem(true, tr('нет поля $column', "missing field $column"));
  }
  for (final row in rows) {
    final value = toNumber(row[column]);
    if (value == null || !value.isFinite || value < 0) {
      final reason = _isEmpty(row[column])
          ? tr('пусто', "empty")
          : (value != null && value < 0)
          ? tr('меньше нуля', "negative")
          : tr('не число', "not a number");
      return ColumnProblem(
        false,
        tr(
          '$column, строка ${row['_line']}: $reason',
          "$column, row ${row['_line']}: $reason",
        ),
      );
    }
  }
  return null;
}

String? hoursProblem(FacilityFile f) {
  final count = f.rows.length;
  if (f.role == 'history' ? count >= 24 : count == 24) return null;
  return f.role == 'history'
      ? tr('$count ч, нужно не меньше 24', "$count h, at least 24 required")
      : tr('$count ч, нужно ровно 24', "$count h, exactly 24 required");
}

bool hasMeters(FacilityFile f) {
  if (f.format == 'json') {
    final j = f.json!;
    if (j['meters'] == 'present') return true;
    return j['meter_solar_kw'] != null && j['meter_load_kw'] != null;
  }
  return f.rows.isNotEmpty &&
      columnProblem(f.rows, 'meter_solar_kw') == null &&
      columnProblem(f.rows, 'meter_load_kw') == null;
}

enum CheckState { ok, fail, none }

class CheckItem {
  const CheckItem(this.title, this.state, this.text);
  final String title;
  final CheckState state;
  final String text;
}

List<CheckItem> checkFacility(
  FacilityFile f, {
  required double? panelPower,
  required double? socStartPct,
  required String? limitsError,
}) {
  CheckItem item(String title, String? problem, String ok) => CheckItem(
    title,
    problem == null ? CheckState.ok : CheckState.fail,
    problem ?? ok,
  );
  CheckItem optional(String title, bool exists) => CheckItem(
    title,
    exists ? CheckState.ok : CheckState.none,
    exists ? tr('есть', "present") : tr('нет', "absent"),
  );

  final load = f.rows.isEmpty
      ? tr('нет поля load_kw', "missing load_kw")
      : (columnProblem(f.rows, 'load_kw')?.text ?? hoursProblem(f));
  final irradiance =
      f.rows.isNotEmpty && columnProblem(f.rows, 'irradiance_wm2') == null;

  String? solar;
  var fromIrradiance = false;
  if (f.rows.isEmpty) {
    solar = tr('нет поля solar_kw', "missing solar_kw");
  } else {
    final p = columnProblem(f.rows, 'solar_kw');
    if (p != null && p.missing && irradiance && f.role == 'history') {
      fromIrradiance = true;
    } else {
      solar = p?.text;
    }
  }

  return [
    item(
      tr('Мощность панелей', "Panel power"),
      (panelPower != null && panelPower > 0)
          ? null
          : tr('нет panel_power_kw', "missing panel_power_kw"),
      tr(
        '${panelPower?.toStringAsFixed(panelPower == panelPower.roundToDouble() ? 0 : 1)} кВт',
        "${panelPower?.toStringAsFixed(panelPower == panelPower.roundToDouble() ? 0 : 1)} kW",
      ),
    ),
    item(
      tr('Нагрузка предприятия', "Facility load"),
      load,
      tr('${f.rows.length} ч', "${f.rows.length} h"),
    ),
    item(
      tr('Выработка солнца', "Solar generation"),
      solar,
      fromIrradiance
          ? tr('по освещённости', "from irradiance")
          : tr('есть', "present"),
    ),
    item(
      tr('Начальный заряд батареи', "Initial battery charge"),
      socStartPct == null ? tr('исправьте', "check value") : null,
      '${socStartPct?.toStringAsFixed(0)}%',
    ),
    item(
      tr('Пределы батареи', "Battery limits"),
      limitsError == null ? null : tr('исправьте', "check value"),
      tr('согласованы', "valid"),
    ),
    optional(tr('Освещённость', "Irradiance"), irradiance),
    optional(tr('Показания счётчика', "Meter readings"), hasMeters(f)),
  ];
}

bool hasBlockingProblem(List<CheckItem> items) =>
    items.any((i) => i.state == CheckState.fail);

String cleanCsv(FacilityFile f) {
  final columns = knownColumns
      .where((c) => columnProblem(f.rows, c) == null)
      .toList();
  final lines = <String>[columns.join(',')];
  for (final row in f.rows) {
    lines.add(columns.map((c) => '${toNumber(row[c])}').join(','));
  }
  return lines.join('\n');
}

Map<String, dynamic> jsonRunBody(
  FacilityFile f, {
  required double? panelPower,
  required Map<String, dynamic> limits,
}) => {
  'facility_name': f.name.length > 200 ? f.name.substring(0, 200) : f.name,
  'labelled': 'uploaded file',
  ...f.json!,
  'panel_power_kw': panelPower,
  'series_role': f.role,
  'limits': limits,
};
