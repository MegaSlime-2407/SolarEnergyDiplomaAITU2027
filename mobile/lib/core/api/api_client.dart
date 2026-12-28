import 'package:solarbalance/core/i18n/language.dart';
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../i18n/ru_text.dart';
import '../models/run_models.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient(String baseUrl, {http.Client? client})
    : _base = baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
      _client = client ?? http.Client();

  final String _base;
  final http.Client _client;

  Future<List<Scenario>> scenarios() async {
    final body = await _send('GET', '/api/scenarios');
    return [
      for (final e in body as List)
        Scenario.fromJson(e as Map<String, dynamic>),
    ];
  }

  Future<Map<String, dynamic>> scenario(String name) async {
    final data = await _send(
      'GET',
      '/api/scenarios/${Uri.encodeComponent(name)}',
    );
    if (data is! Map<String, dynamic> ||
        data['limits'] is! Map ||
        data['hours'] is! List) {
      throw ApiException(
        tr(
          'Сервер прислал ответ в неожиданном формате.',
          "Unexpected response format.",
        ),
      );
    }
    return data;
  }

  Future<Run> runScenario(String name) async => _run(
    await _send('POST', '/api/scenarios/${Uri.encodeComponent(name)}/run'),
  );

  Future<Run> runCsv({
    required String facilityName,
    required double? panelPowerKw,
    required String csvText,
    required Limits limits,
  }) async => _run(
    await _send(
      'POST',
      '/api/runs/csv',
      body: {
        'facility_name': facilityName,
        'labelled': 'uploaded file',
        'panel_power_kw': panelPowerKw,
        'csv_text': csvText,
        'limits': limits.toJson(),
      },
    ),
  );

  Future<Run> runFacility(Map<String, dynamic> facility) async =>
      _run(await _send('POST', '/api/runs', body: facility));

  Future<Run> applyLimits(String runId, Limits limits) async => _run(
    await _send(
      'POST',
      '/api/runs/${Uri.encodeComponent(runId)}/limits',
      body: limits.toJson(),
    ),
  );

  Future<Run> decide(String runId, String decision) async => _run(
    await _send(
      'POST',
      '/api/runs/${Uri.encodeComponent(runId)}/decision',
      body: {'decision': decision},
    ),
  );

  Future<List<RunSummary>> runs() async {
    final body = await _send('GET', '/api/runs');
    return [
      for (final e in body as List)
        RunSummary.fromJson(e as Map<String, dynamic>),
    ];
  }

  Future<Run> getRun(String runId) async =>
      _run(await _send('GET', '/api/runs/${Uri.encodeComponent(runId)}'));

  Run _run(Object? body) {
    try {
      return Run.fromJson(body as Map<String, dynamic>);
    } catch (_) {
      throw ApiException(
        tr(
          'Сервер прислал ответ в неожиданном формате.',
          "Unexpected response format.",
        ),
      );
    }
  }

  Future<Object?> _send(String method, String path, {Object? body}) async {
    final request = http.Request(method, Uri.parse('$_base$path'));
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    http.Response response;
    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 30));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw ApiException(
        tr(
          'Сервер не ответил за 30 секунд.',
          "The server did not respond within 30 seconds.",
        ),
      );
    } catch (_) {
      throw ApiException(
        tr(
          'Сервер недоступен. Проверьте, что бэкенд запущен и адрес верный: $_base.',
          "Server unavailable. Check the server and its address: $_base.",
        ),
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      decoded = null;
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(errorText(response.statusCode, decoded));
    }
    if (decoded == null) {
      throw ApiException(
        tr(
          'Сервер прислал непонятный ответ.',
          "The server sent an unreadable response.",
        ),
      );
    }
    return decoded;
  }
}

String errorText(int status, Object? body) {
  final detail = body is Map<String, dynamic> ? body['detail'] : null;
  if (detail is Map<String, dynamic>) {
    final missing = detail['missing'];
    if (missing is List) {
      return missingText([for (final m in missing) m.toString()]);
    }
    final rejected = detail['rejected'];
    if (rejected is String) return rejectedText(rejected);
  }
  if (status == 404) {
    return tr(
      'Запись не найдена. Запустите расчёт заново.',
      "Run not found. Calculate the plan again.",
    );
  }
  if (status == 422) {
    return tr(
      'Неверный формат данных. Проверьте файл и поля формы.',
      "Invalid data. Check the file and form fields.",
    );
  }
  return tr(
    'Ошибка сервера (код $status). Проверьте, что в файле только числа.',
    "Server error ($status). Check that the file contains only numbers.",
  );
}
