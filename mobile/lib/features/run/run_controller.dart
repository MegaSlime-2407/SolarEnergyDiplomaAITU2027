import 'package:solarbalance/core/i18n/language.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/i18n/ru_text.dart';
import '../../core/models/run_models.dart';
import '../facility/facility_file.dart';
import '../plan/domain/plan_models.dart';

const _keep = Object();

class RunState {
  const RunState({
    required this.baseUrl,
    this.scenarios = const [],
    this.selected,
    this.useFile = false,
    this.file,
    this.detail,
    this.demo = false,
    this.linked = false,
    this.fromHistory = false,
    this.run,
    this.savedRuns = const [],
    this.busy = false,
    this.message,
    this.isError = false,
    this.decisionError,
  });

  final String baseUrl;
  final List<Scenario> scenarios;
  final String? selected;

  final bool useFile;
  final FacilityFile? file;
  final FacilityFile? detail;
  final bool demo;
  final bool linked;
  final bool fromHistory;
  final Run? run;
  final List<RunSummary> savedRuns;
  final bool busy;
  final String? message;
  final bool isError;
  final String? decisionError;

  RunState copyWith({
    String? baseUrl,
    List<Scenario>? scenarios,
    Object? selected = _keep,
    bool? useFile,
    Object? file = _keep,
    Object? detail = _keep,
    bool? demo,
    bool? linked,
    bool? fromHistory,
    Run? run,
    List<RunSummary>? savedRuns,
    bool? busy,
    Object? message = _keep,
    bool? isError,
    Object? decisionError = _keep,
  }) {
    return RunState(
      baseUrl: baseUrl ?? this.baseUrl,
      scenarios: scenarios ?? this.scenarios,
      selected: identical(selected, _keep)
          ? this.selected
          : selected as String?,
      useFile: useFile ?? this.useFile,
      detail: identical(detail, _keep) ? this.detail : detail as FacilityFile?,
      demo: demo ?? this.demo,
      linked: linked ?? this.linked,
      fromHistory: fromHistory ?? this.fromHistory,
      file: identical(file, _keep) ? this.file : file as FacilityFile?,
      run: run ?? this.run,
      savedRuns: savedRuns ?? this.savedRuns,
      busy: busy ?? this.busy,
      message: identical(message, _keep) ? this.message : message as String?,
      isError: isError ?? this.isError,
      decisionError: identical(decisionError, _keep)
          ? this.decisionError
          : decisionError as String?,
    );
  }
}

/// Для эмулятора Android локальный сервер компьютера виден по 10.0.2.2.
String defaultBaseUrl() => defaultTargetPlatform == TargetPlatform.android
    ? 'http://10.0.2.2:8000'
    : 'http://127.0.0.1:8000';

class RunController extends Notifier<RunState> {
  @override
  RunState build() {
    void clearTransientMessages() {
      state = state.copyWith(
        message: null,
        isError: false,
        decisionError: null,
      );
    }

    language.addListener(clearTransientMessages);
    ref.onDispose(() => language.removeListener(clearTransientMessages));
    return RunState(baseUrl: defaultBaseUrl());
  }

  ApiClient get api => ApiClient(state.baseUrl);

  void setBaseUrl(String value) => state = RunState(
    baseUrl: value.trim(),
    file: state.file,
    useFile: state.useFile,
  );

  Future<void> selectScenario(String? name) async {
    if (name == null) return;
    state = state.copyWith(
      selected: name,
      useFile: false,
      detail: null,
      busy: true,
      message: null,
      isError: false,
      linked: false,
      fromHistory: false,
    );
    try {
      final data = await api.scenario(name);
      if (state.useFile || state.selected != name) return;
      final detail = parseFacilityFile('$name.json', jsonEncode(data));
      state = state.copyWith(detail: detail, busy: false);
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, isError: true, message: e.message);
    } on FileProblem catch (e) {
      state = state.copyWith(busy: false, isError: true, message: e.message);
    }
  }

  void setUseFile(bool value) {
    state = state.copyWith(
      useFile: value,
      linked: false,
      fromHistory: false,
      message: null,
      isError: false,
    );
    if (!value) selectScenario(state.selected);
  }

  void setFile(FacilityFile? file) => state = state.copyWith(
    file: file,
    linked: false,
    fromHistory: false,
    useFile: file != null ? true : state.useFile,
    message: null,
    isError: false,
  );

  void showError(String text) =>
      state = state.copyWith(message: text, isError: true);

  Future<void> _run(
    Future<Run> Function() action,
    String done, {
    bool linked = true,
  }) async {
    state = state.copyWith(busy: true, message: null, isError: false);
    try {
      final run = await action();
      state = state.copyWith(
        run: run,
        demo: false,
        linked: linked,
        fromHistory: !linked,
        busy: false,
        message: done,
        isError: false,
        decisionError: null,
      );
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, message: e.message, isError: true);
    }
  }

  Future<void> loadScenarios() async {
    state = state.copyWith(busy: true);
    try {
      final list = await api.scenarios();
      final keep = list.any((s) => s.name == state.selected);
      state = state.copyWith(
        scenarios: list,
        message: null,
        isError: false,
        selected: keep
            ? state.selected
            : (list.isEmpty ? null : list.first.name),
        busy: false,
      );
      if (!state.useFile && state.selected != null) {
        await selectScenario(state.selected);
      }
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, message: e.message, isError: true);
    }
  }

  Future<void> calculate({Limits? limits, double? panelPower}) async {
    if (state.linked &&
        state.run != null &&
        limits != null &&
        (!state.useFile || panelPower == state.run!.panelPowerKw)) {
      if (!mapEquals(limits.toJson(), state.run!.limits.toJson())) {
        await applyLimits(limits);
      } else {
        state = state.copyWith(isError: false, message: null);
      }
      return;
    }
    final file = state.file;
    if (state.useFile && file != null) {
      if (limits == null) return;
      final name = file.name.length > 200
          ? file.name.substring(0, 200)
          : file.name;
      await _run(
        () => file.format == 'csv'
            ? api.runCsv(
                facilityName: name,
                panelPowerKw: panelPower,
                csvText: cleanCsv(file),
                limits: limits,
              )
            : api.runFacility(
                jsonRunBody(
                  file,
                  panelPower: panelPower,
                  limits: limits.toJson(),
                ),
              ),
        tr('Расчёт готов: $name.', "Run complete: $name."),
      );
      return;
    }
    final name = state.selected;
    if (name == null) return;
    await _run(
      () async {
        final client = api;
        final result = await client.runScenario(name);
        if (limits != null &&
            !mapEquals(limits.toJson(), result.limits.toJson())) {
          return client.applyLimits(result.id, limits);
        }
        return result;
      },
      tr(
        'Расчёт готов: ${titleText(_scenarioTitle(name))}.',
        "Run complete: ${titleText(_scenarioTitle(name))}.",
      ),
    );
  }

  String _scenarioTitle(String name) {
    for (final s in state.scenarios) {
      if (s.name == name) return s.title;
    }
    return name;
  }

  Future<void> applyLimits(Limits limits) async {
    final run = state.run;
    if (state.demo || state.busy) return;
    if (run == null) {
      showError(
        tr(
          'Сначала рассчитайте план, потом меняйте пределы.',
          "Calculate a plan before changing the limits.",
        ),
      );
      return;
    }
    await _run(
      () => api.applyLimits(run.id, limits),
      tr(
        'Пределы применены, план пересчитан.',
        "Limits applied. Plan recalculated.",
      ),
      linked: !state.fromHistory,
    );
  }

  Future<void> decide(String decision) async {
    final run = state.run;
    if (run == null || state.demo || state.busy) return;
    state = state.copyWith(busy: true, decisionError: null);
    try {
      final updated = await api.decide(run.id, decision);
      state = state.copyWith(run: updated, busy: false, decisionError: null);
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, decisionError: e.message);
    }
  }

  Future<void> loadRuns() async {
    state = state.copyWith(busy: true);
    try {
      final list = await api.runs();
      state = state.copyWith(
        savedRuns: list,
        busy: false,
        message: null,
        isError: false,
      );
    } on ApiException catch (e) {
      state = state.copyWith(busy: false, message: e.message, isError: true);
    }
  }

  Future<void> openRun(String id) => _run(
    () => api.getRun(id),
    tr('Открыт сохранённый расчёт.', "Saved run opened."),
    linked: false,
  );

  Future<void> loadSample() async {
    final raw = await rootBundle.loadString(
      'assets/samples/run_limited-battery.json',
    );
    state = state.copyWith(
      demo: true,
      linked: false,
      fromHistory: false,
      decisionError: null,
      run: Run.fromJson(jsonDecode(raw) as Map<String, dynamic>),
      message: tr(
        'Показан сохранённый ответ сервера для сценария «Ограниченная ёмкость батареи». Сервер не использовался.',
        "Showing a saved response for Limited battery capacity. No server was used.",
      ),
      isError: false,
    );
  }

  Future<void> loadSampleFile() async {
    final text = await rootBundle.loadString('assets/samples/typical-day.csv');
    setFile(parseFacilityFile('typical-day.csv', text));
  }
}

final runControllerProvider = NotifierProvider<RunController, RunState>(
  RunController.new,
);

final planModeProvider = StateProvider<PlanMode>((ref) => PlanMode.main);
