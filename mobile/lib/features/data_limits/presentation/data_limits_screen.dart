import 'package:solarbalance/core/i18n/language.dart';
import 'package:flutter/services.dart';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/i18n/ru_text.dart';
import '../../../core/models/run_models.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/format.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/screen_scaffold.dart';
import '../../facility/facility_file.dart';
import '../../run/run_controller.dart';

class DataLimitsScreen extends ConsumerStatefulWidget {
  const DataLimitsScreen({super.key});

  @override
  ConsumerState<DataLimitsScreen> createState() => _DataLimitsScreenState();
}

class _DataLimitsScreenState extends ConsumerState<DataLimitsScreen> {
  bool editing = false;
  late final TextEditingController _url;
  final _panel = TextEditingController();
  final _power = TextEditingController(text: '40');
  final _capacity = TextEditingController(text: '100');
  final _socMin = TextEditingController(text: '20');
  final _socMax = TextEditingController(text: '95');
  final _socStart = TextEditingController(text: '60');
  final _cycles = TextEditingController(text: '1');

  List<TextEditingController> get _all => [
    _panel,
    _power,
    _capacity,
    _socMin,
    _socMax,
    _socStart,
    _cycles,
  ];

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: ref.read(runControllerProvider).baseUrl);
    for (final c in _all) {
      c.addListener(_refresh);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (ref.read(runControllerProvider).scenarios.isEmpty) {
        if (ref.read(runControllerProvider).file == null) {
          await ref.read(runControllerProvider.notifier).loadSampleFile();
        }
        if (!mounted) return;
        ref.read(runControllerProvider.notifier).loadScenarios();
      }
    });
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [_url, ..._all]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Подставить в форму пределы из расчёта (проценты вместо долей).
  void _fill(Limits l) {
    _power.text = trimNum(l.powerKw);
    _capacity.text = trimNum(l.capacityKwh);
    _socMin.text = trimNum(l.socMin * 100);
    _socMax.text = trimNum(l.socMax * 100);
    _socStart.text = trimNum(l.socStart * 100);
    _cycles.text = trimNum(l.dailyCycleLimit);
  }

  double? _num(TextEditingController c) {
    final v = toNumber(c.text);
    return v != null && v.isFinite ? v : null;
  }

  String? _fieldError(TextEditingController field) {
    final value = _num(field);
    if (value == null) {
      return tr('Введите число', 'Enter a number');
    }
    if ((field == _panel || field == _capacity) && value <= 0) {
      return tr('Больше нуля', 'Must be positive');
    }
    if (value < 0) {
      return tr('Не меньше нуля', 'Must be at least zero');
    }
    if (field == _socMin || field == _socMax || field == _socStart) {
      if (value > 100) {
        return tr('Не более 100%', 'Maximum 100%');
      }
      final min = _num(_socMin);
      final max = _num(_socMax);
      if (min != null && max != null) {
        if (field == _socMin && min > max) {
          return tr('Выше максимума', 'Above maximum');
        }
        if (field == _socStart && min <= max && (value < min || value > max)) {
          return tr(
            'От ${trimNum(min)} до ${trimNum(max)}%',
            '${trimNum(min)}–${trimNum(max)}% required',
          );
        }
      }
    }
    return null;
  }

  String? _limitsError() =>
      _all.skip(1).map(_fieldError).whereType<String>().firstOrNull;

  Limits _limits() => Limits(
    powerKw: _num(_power)!,
    capacityKwh: _num(_capacity)!,
    socMin: _num(_socMin)! / 100,
    socMax: _num(_socMax)! / 100,
    socStart: _num(_socStart)! / 100,
    dailyCycleLimit: _num(_cycles)!,
  );

  Future<void> _pickFile() async {
    final controller = ref.read(runControllerProvider.notifier);
    FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv', 'json'],
        withData: true,
      );
    } on PlatformException {
      if (mounted) {
        controller.showError(
          tr('Не удалось открыть файл.', 'Unable to open the file.'),
        );
      }
      return;
    }
    if (!mounted || result == null || result.files.isEmpty) return;
    final picked = result.files.single;
    final bytes = picked.bytes;
    if (bytes == null) {
      controller.showError(
        tr('Не удалось прочитать файл.', "Could not read the file."),
      );
      return;
    }
    if (bytes.length > maxFileBytes) {
      controller.showError(tr('Файл больше 2 МБ.', "File exceeds 2 MB."));
      return;
    }
    try {
      controller.setFile(
        parseFacilityFile(
          picked.name,
          utf8.decode(bytes, allowMalformed: true),
        ),
      );
    } on FileProblem catch (e) {
      controller.showError(e.message);
    }
  }

  Future<void> _saveCsv() async {
    try {
      final data = await rootBundle.load('assets/samples/typical-day.csv');
      final path = await FilePicker.platform.saveFile(
        fileName: 'typical-day.csv',
        bytes: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      if (mounted && path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Пример CSV сохранён', "CSV example saved")),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ref
            .read(runControllerProvider.notifier)
            .showError(
              tr('Не удалось сохранить CSV.', "Could not save the CSV."),
            );
      }
    }
  }

  Future<void> _calculate(RunState state) async {
    final controller = ref.read(runControllerProvider.notifier);
    await controller.calculate(
      limits: _limits(),
      panelPower: state.useFile ? _num(_panel) : null,
    );
    if (!mounted) return;
    final next = ref.read(runControllerProvider);
    if (!next.isError &&
        next.run != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      context.go('/balance');
    }
  }

  void _apply() {
    final controller = ref.read(runControllerProvider.notifier);
    final error = _limitsError();
    if (error != null) {
      controller.showError(error);
      return;
    }
    controller.applyLimits(_limits());
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final state = ref.watch(runControllerProvider);
    final controller = ref.read(runControllerProvider.notifier);
    final c = context.colors;
    final text = Theme.of(context).textTheme;

    ref.listen<RunState>(runControllerProvider, (prev, next) {
      if (next.run != null &&
          !next.demo &&
          (prev?.run?.id != next.run!.id ||
              next.run!.previousLimits != null &&
                  prev?.run?.decision == next.run!.decision) &&
          !identical(prev?.run, next.run)) {
        _fill(next.run!.limits);
      }
      final file = next.useFile ? next.file : next.detail;
      if (file != null &&
          (prev?.useFile != next.useFile ||
              !identical(next.useFile ? prev?.file : prev?.detail, file))) {
        final limits = file.json?['limits'];
        if (limits is Map<String, dynamic>) {
          final values = Limits.fromJson(limits);
          if (values.toJson().keys.every((key) => limits[key] is num)) {
            _fill(values);
          }
        }
        _panel.text = file.panelPower == null ? '' : trimNum(file.panelPower!);
      }
    });

    final selected = state.scenarios.any((s) => s.name == state.selected)
        ? state.selected
        : null;
    final file = state.file;
    final fileMode = state.useFile;

    final limitsError = _limitsError();
    final source = fileMode ? file : state.detail;
    final checks = source != null
        ? checkFacility(
            source,
            panelPower: fileMode ? _num(_panel) : source.panelPower,
            socStartPct: _num(_socStart),
            limitsError: limitsError,
          )
        : const <CheckItem>[];
    final blocked = hasBlockingProblem(checks);
    final editingRun =
        state.run != null &&
        !state.demo &&
        (state.fromHistory ||
            state.linked &&
                (!fileMode || _num(_panel) == state.run!.panelPowerKw));
    final canCalculate =
        !state.busy && source != null && !blocked && limitsError == null;

    return ScreenScaffold(
      title: tr('Данные и пределы', "Data and limits"),
      subtitle: tr(
        'Выберите источник данных и проверьте пределы батареи.',
        "Choose a data source and check the battery limits.",
      ),
      footer: FilledButton(
        onPressed: canCalculate ? () => _calculate(state) : null,
        child: Text(
          state.busy
              ? tr('Считаем…', "Calculating…")
              : tr(
                  'Рассчитать план на $dayLabel',
                  "Calculate plan for $dayLabel",
                ),
        ),
      ),
      children: [
        if (state.message != null && state.isError)
          Semantics(
            liveRegion: true,
            child: Text(
              state.message!,
              style: text.bodyMedium?.copyWith(color: c.alert),
            ),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Файл предприятия', "Facility file"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          fileMode
                              ? (file?.name == 'typical-day.csv'
                                    ? tr('Обычный день', "Typical day")
                                    : file?.name ??
                                          tr('Выберите файл', "Choose a file"))
                              : selected == null
                              ? tr('Выберите сценарий', "Choose a scenario")
                              : titleText(
                                  state.scenarios
                                      .firstWhere((s) => s.name == selected)
                                      .title,
                                ),
                          style: text.titleSmall,
                        ),
                        Text(
                          fileMode
                              ? (file?.name == 'typical-day.csv'
                                    ? tr(
                                        'Переменная облачность',
                                        "Partly cloudy",
                                      )
                                    : tr('Данные предприятия', "Facility data"))
                              : tr('Тестовый сценарий', "Test scenario"),
                          style: text.bodySmall?.copyWith(color: c.muted),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => editing = !editing),
                    child: Text(
                      editing ? tr('Готово', "Done") : tr('Сменить', "Change"),
                    ),
                  ),
                ],
              ),
              if (editing) ...[
                SizedBox(
                  width: double.infinity,
                  child: SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(tr('Сценарий', "Scenario")),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text(tr('Файл', "File")),
                      ),
                    ],
                    selected: {fileMode},
                    onSelectionChanged: state.busy
                        ? null
                        : (s) => controller.setUseFile(s.first),
                  ),
                ),
                const SizedBox(height: 12),
                if (!fileMode) ...[
                  DropdownButtonFormField<String>(
                    itemHeight: null,
                    isDense: false,
                    initialValue: selected,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: tr('Тестовый сценарий', "Test scenario"),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final s in state.scenarios)
                        DropdownMenuItem(
                          value: s.name,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(titleText(s.title)),
                          ),
                        ),
                    ],
                    onChanged: state.busy ? null : controller.selectScenario,
                  ),
                  if (state.detail == null && !state.busy)
                    TextButton(
                      onPressed: controller.loadScenarios,
                      child: Text(tr('Повторить', 'Retry')),
                    ),
                  if (selected != null && scenarioNote(selected).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        scenarioNote(selected),
                        style: text.bodySmall?.copyWith(color: c.muted),
                      ),
                    ),
                ] else ...[
                  AdaptivePair(
                    first: OutlinedButton(
                      onPressed: state.busy ? null : _pickFile,
                      child: Text(tr('Выбрать файл', 'Choose file')),
                    ),
                    second: OutlinedButton(
                      onPressed: state.busy ? null : controller.loadSampleFile,
                      child: Text(tr('Пример CSV', 'CSV example')),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _saveCsv,
                    icon: const Icon(Icons.download_outlined),
                    label: Text(
                      tr('Скачать пример CSV', "Download CSV example"),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    file == null
                        ? tr(
                            'Файл CSV или JSON до 2 МБ: колонки load_kw, solar_kw (или irradiance_wm2), по желанию показания счётчика.',
                            "CSV or JSON up to 2 MB with load_kw and solar_kw (or irradiance_wm2). Meter readings are optional.",
                          )
                        : tr('Файл: ${file.name}', "File: ${file.name}"),
                    style: text.bodySmall?.copyWith(color: c.muted),
                  ),
                  if (file != null) ...[
                    const SizedBox(height: 12),
                    _Field(
                      controller: _panel,
                      error: _fieldError(_panel),
                      label: tr('Мощность панелей, кВт', "Panel power, kW"),
                    ),
                  ],
                ],
              ],
              if (!editing &&
                  fileMode &&
                  file != null &&
                  (file.panelPower == null || file.name != 'typical-day.csv'))
                _Field(
                  controller: _panel,
                  error: _fieldError(_panel),
                  label: tr('Мощность панелей, кВт', "Panel power, kW"),
                ),
            ],
          ),
        ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Пределы батареи', "Battery limits"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              for (final pair in [
                [
                  (_power, tr('Мощность, кВт', "Power, kW")),
                  (_capacity, tr('Ёмкость, кВт·ч', "Capacity, kWh")),
                ],
                [
                  (_socMin, tr('Мин. заряд, %', "Min. charge, %")),
                  (_socMax, tr('Макс. заряд, %', "Max. charge, %")),
                ],
                [
                  (_socStart, tr('Нач. заряд, %', "Initial charge, %")),
                  (_cycles, tr('Лимит циклов, цикла', "Cycle limit, cycles")),
                ],
              ])
                AdaptivePair(
                  first: _Field(
                    controller: pair.first.$1,
                    error: _fieldError(pair.first.$1),
                    label: pair.first.$2,
                  ),
                  second: _Field(
                    controller: pair.last.$1,
                    error: _fieldError(pair.last.$1),
                    label: pair.last.$2,
                  ),
                ),
              Text(
                tr(
                  'Один цикл — это полный заряд и полный разряд батареи.',
                  "One cycle is a full charge and a full discharge of the battery.",
                ),
                style: text.bodySmall?.copyWith(color: c.muted),
              ),
              if (state.fromHistory && state.run != null)
                Text(
                  tr(
                    'Открытый расчёт: ${titleText(state.run!.facilityName)}',
                    'Saved run: ${titleText(state.run!.facilityName)}',
                  ),
                ),
              if (editingRun && state.run?.previousLimits != null)
                _LimitsComparison(
                  before: state.run!.previousLimits!,
                  after: state.run!.limits,
                ),
              if (editingRun)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: state.busy || limitsError != null
                        ? null
                        : _apply,
                    child: Text(tr('Применить пределы', "Apply limits")),
                  ),
                ),
            ],
          ),
        ),
        if (source != null)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Проверка файла', "File check"),
                  style: text.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                for (final item in checks) _CheckRow(item: item),
              ],
            ),
          ),
        if (state.message != null && !state.isError)
          AppCard(
            child: Text(
              state.message!,
              style: text.bodyMedium?.copyWith(
                color: state.isError ? c.alert : null,
              ),
            ),
          ),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Сервер', "Server"),
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _url,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr('Адрес сервера', "Server address"),
                  border: OutlineInputBorder(),
                ),
                enabled: !state.busy,
                onChanged: controller.setBaseUrl,
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: state.busy ? null : controller.loadScenarios,
                  child: Text(
                    tr('Обновить список сценариев', "Refresh scenarios"),
                  ),
                ),
              ),
            ],
          ),
        ),
        AdaptivePair(
          first: OutlinedButton(
            onPressed: state.busy ? null : () => context.push('/data/runs'),
            child: Text(
              tr('Сохранённые расчёты', 'Saved runs'),
              textAlign: TextAlign.center,
            ),
          ),
          second: TextButton(
            onPressed: state.busy ? null : controller.loadSample,
            child: Text(
              tr('Ответ без сервера', 'Offline example'),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ],
    );
  }
}

class _CheckRow extends StatelessWidget {
  const _CheckRow({required this.item});

  final CheckItem item;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final c = context.colors;
    final text = Theme.of(context).textTheme;
    final (icon, color) = switch (item.state) {
      CheckState.ok => (Icons.check_circle, c.solar),
      CheckState.fail => (Icons.cancel, c.alert),
      CheckState.none => (Icons.remove_circle_outline, c.faint),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(item.title, style: text.bodyMedium)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              item.text,
              textAlign: TextAlign.right,
              style: text.bodySmall?.copyWith(
                color: item.state == CheckState.fail ? c.alert : c.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.error,
  });
  final String? error;

  final TextEditingController controller;
  final String label;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.split(', ').first,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: context.colors.muted),
          ),
          const SizedBox(height: 6),
          Semantics(
            label: label,
            child: TextField(
              controller: controller,
              textInputAction: TextInputAction.done,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 17),
              decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).scaffoldBackgroundColor,
                errorText: error,
                errorMaxLines: 4,
                errorStyle: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: context.colors.alert),
                suffixText: label.split(', ').last,
                suffixStyle: TextStyle(
                  color: context.colors.faint,
                  fontSize: 14,
                ),
                enabledBorder: OutlineInputBorder(
                  borderSide: const BorderSide(color: Color(0xFF858E9E)),
                  borderRadius: BorderRadius.circular(10),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LimitsComparison extends StatelessWidget {
  const _LimitsComparison({required this.before, required this.after});

  final Limits before;
  final Limits after;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final colors = context.colors;
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall;
    String number(double value) =>
        trimNum(value).replaceAll('.', english ? '.' : ',');
    String percent(double value) => '${number(value * 100)}%';
    final rows = [
      (
        tr('Мощность, кВт', "Power, kW"),
        number(before.powerKw),
        number(after.powerKw),
      ),
      (
        tr('Ёмкость, кВт·ч', "Capacity, kWh"),
        number(before.capacityKwh),
        number(after.capacityKwh),
      ),
      (
        tr('Мин. заряд', "Min. charge"),
        percent(before.socMin),
        percent(after.socMin),
      ),
      (
        tr('Макс. заряд', "Max. charge"),
        percent(before.socMax),
        percent(after.socMax),
      ),
      (
        tr('Нач. заряд', "Initial charge"),
        percent(before.socStart),
        percent(after.socStart),
      ),
      (
        tr('Лимит циклов', "Cycle limit"),
        fmt2(before.dailyCycleLimit),
        fmt2(after.dailyCycleLimit),
      ),
    ];
    if (MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(350)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, oldValue, newValue) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: theme.textTheme.titleSmall),
                  Text(
                    tr('Было: $oldValue', 'Before: $oldValue'),
                    style: style?.copyWith(color: colors.muted),
                  ),
                  Text(
                    tr('Стало: $newValue', 'After: $newValue'),
                    style: style?.copyWith(
                      color: newValue == oldValue ? colors.muted : colors.load,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(horizontalInside: BorderSide(color: colors.line)),
        children: [
          for (final (label, oldValue, newValue) in [
            (
              tr('Параметр', "Parameter"),
              tr('Было', "Before"),
              tr('Стало', "After"),
            ),
            ...rows,
          ])
            TableRow(
              children: [
                for (final (index, value) in [
                  label,
                  oldValue,
                  newValue,
                ].indexed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      value,
                      textAlign: index == 0 ? TextAlign.start : TextAlign.end,
                      style: style?.copyWith(
                        color: index == 2 && oldValue != newValue
                            ? theme.colorScheme.primary
                            : colors.muted,
                        fontWeight: index == 2 && oldValue != newValue
                            ? FontWeight.bold
                            : FontWeight.normal,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
