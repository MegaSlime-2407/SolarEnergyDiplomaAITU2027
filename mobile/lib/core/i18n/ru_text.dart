import 'language.dart';

const _titles = {
  'High solar generation': 'Высокая выработка солнца',
  'Low solar generation': 'Низкая выработка солнца',
  'High facility demand': 'Высокая нагрузка предприятия',
  'Limited battery capacity': 'Ограниченная ёмкость батареи',
  'uploaded file': 'Загруженный файл',
  'unnamed site': 'Предприятие без названия',
};

const _labels = {
  'simulated': 'смоделированные данные',
  'uploaded file': 'данные из файла',
};

const _reasons = {
  'Surplus goes to the battery': 'Излишек идёт в батарею',
  'Charge is limited by the maximum state of charge':
      'Заряд ограничен максимумом батареи',
  'Charge is limited by the power limit': 'Заряд ограничен мощностью батареи',
  'Charge is limited by the daily cycle limit':
      'Заряд ограничен лимитом циклов',
  'Battery covers the deficit': 'Нехватку покрывает батарея',
  'Discharge is limited by the minimum state of charge':
      'Минимум заряда, остаток из сети',
  'Discharge is limited by the power limit': 'Предел мощности, остаток из сети',
  'Discharge is limited by the daily cycle limit':
      'Лимит циклов, остаток из сети',
  'Surplus is unused because the battery is at its maximum state of charge':
      'Батарея заряжена до максимума, излишек не используется',
  'Surplus is unused because the daily cycle limit is used up':
      'Лимит циклов, излишек не используется',
  'Surplus is unused': 'Излишек не используется',
  'The grid covers the deficit because the daily cycle limit is used up':
      'Лимит циклов, берём из сети',
  'The grid covers the deficit because the battery is at its minimum state of charge':
      'Минимум заряда, берём из сети',
  'The grid covers the deficit': 'Берём из сети',
  'Solar matches the load': 'Солнце полностью покрывает нагрузку',
};

const _comparisonNotes = {
  'Both calculations stayed inside the battery limits.':
      'Оба расчёта не вышли за пределы батареи.',
  'The main plan breaks a battery limit. Failing hours are listed on that plan.':
      'Основной расчёт нарушает предел батареи.',
  'The simple rule exceeded a battery limit. Its higher solar use is not a successful result. The feasible main plan remains valid.':
      'Простое правило нарушило предел батареи, поэтому его результат не считается успешным. Основной расчёт остаётся в силе.',
};

const _warnings = {
  'The simple rule exceeded the daily cycle limit. This ratio is not a successful result.':
      'Простое правило превысило дневной лимит циклов. Его доля солнечной энергии не считается успешным результатом.',
};

const _methods = {
  'given_series': 'прогноз из файла',
  'gradient_boosting': 'градиентный бустинг',
  'persistence_because_history_is_short':
      'как вчера (мало истории для обучения)',
  'unavailable': 'нет данных за вчера',
  'same_as_yesterday': 'как вчера',
  'persistence': 'как вчера',
};

const _fields = {
  'panel power': 'мощность панелей',
  'load': 'нагрузка предприятия',
  'solar': 'выработка солнца',
  'solar or irradiance': 'выработка солнца или освещённость',
  '24 hourly load values': 'нужна нагрузка ровно за 24 часа',
  'power': 'мощность батареи',
  'capacity': 'ёмкость батареи',
  'minimum state of charge': 'минимальный заряд',
  'maximum state of charge': 'максимальный заряд',
  'initial state of charge': 'начальный заряд',
  'daily cycle limit': 'лимит циклов',
  'state of charge window': 'диапазон заряда',
  'minimum state of charge above maximum':
      'минимальный заряд больше максимального',
  'initial state of charge outside the window': 'начальный заряд вне диапазона',
  'second battery is out of scope':
      'в файле вторая батарея, поддерживается только одна',
};

const _rejections = {
  'solar and load must cover the same hours':
      'Солнце и нагрузка должны быть за одни и те же часы.',
  'solar and load must not be negative':
      'Солнце и нагрузка не могут быть отрицательными.',
  'load and solar history must have the same length':
      'История солнца и нагрузки должна быть одинаковой длины.',
  'history must contain at least 24 hours':
      'В файле должно быть не меньше 24 часов.',
  'history must not contain a negative power':
      'В файле есть отрицательная мощность.',
  'irradiance history must cover every historical hour':
      'Освещённость должна быть указана для каждого часа истории.',
  'the next-day irradiance forecast must have 24 values':
      'В прогнозе освещённости должно быть 24 значения.',
  'meter readings for the forecast day must have 24 values':
      'В показаниях счётчика должно быть 24 значения.',
  'meter readings must not be negative':
      'Показания счётчика не могут быть отрицательными.',
  'a given forecast must contain 24 hourly values':
      'В прогнозе должно быть 24 значения.',
  'a given forecast must not contain a negative power':
      'В прогнозе есть отрицательная мощность.',
  "yesterday's series must contain 24 hourly values":
      'В данных за вчера должно быть 24 значения.',
};

const _scenarioNotes = {
  'high-solar': 'Ясный день, много излишка',
  'low-solar': 'Пасмурный день, солнца мало',
  'high-demand': 'Нагрузка почти вдвое выше обычной',
  'limited-battery': 'Ёмкость 20 кВт·ч, мощность 10 кВт',
};

String titleText(String title) => english ? title : _titles[title] ?? title;
String labelText(String label) => english ? label : _labels[label] ?? label;
String methodText(String method) => english
    ? const {
            'given_series': 'forecast from file',
            'gradient_boosting': 'gradient boosting',
            'persistence_because_history_is_short':
                'same as yesterday (short history)',
            'unavailable': 'no data for yesterday',
            'same_as_yesterday': 'same as yesterday',
            'persistence': 'same as yesterday',
          }[method] ??
          method.replaceAll('_', ' ')
    : _methods[method] ?? method;
String scenarioNote(String name) => english
    ? const {
            'high-solar': 'Clear day, large surplus',
            'low-solar': 'Cloudy day, little solar',
            'high-demand': 'Almost twice the usual load',
            'limited-battery': '20 kWh capacity, 10 kW power',
          }[name] ??
          ''
    : _scenarioNotes[name] ?? '';
String comparisonNote(String note) =>
    english ? note : _comparisonNotes[note] ?? note;
String warningText(String text) => english ? text : _warnings[text] ?? text;

/// Причина часа. Сервер может склеить несколько фраз через ". ".
String reasonText(String reason) => english
    ? reason
    : reason.split('. ').map((part) => _reasons[part] ?? part).join('. ');

String missingText(List<String> items) => english
    ? "Missing data: ${items.join(', ')}."
    : 'Не хватает данных: ${items.map((i) => _fields[i] ?? i).join(', ')}.';

String rejectedText(String text) {
  if (english) return text;
  final limits = RegExp(r'rejected limits: ([^\[\n]+)').firstMatch(text);
  if (limits != null) {
    final names = limits
        .group(1)!
        .trim()
        .split(', ')
        .map((i) => _fields[i] ?? i)
        .join(', ');
    return 'Проверьте пределы батареи: $names.';
  }
  return _rejections[text] ?? text;
}

String forecastNote(String note) {
  if (english) return note;
  const notes = {
    'Losses are not modelled. The forecast step is one hour.':
        'Потери не учитываются. Шаг прогноза — один час.',
    'Gradient boosting needs two days of history, so the main forecast equals same-as-yesterday.':
        'Для градиентного бустинга нужны данные за двое суток, поэтому прогноз повторяет вчерашние значения.',
    'Same-as-yesterday is unavailable because the file has no previous day. The plan uses the given 24 hourly values.':
        'Данных за вчера нет. План построен по 24 часовым значениям из файла.',
    'The main series is the given forecast. Same-as-yesterday is the previous day in the file.':
        'Основной прогноз взят из файла. Для сравнения использованы данные предыдущего дня.',
    'Meter readings are absent, so the forecast error is not a number.':
        'Без показаний счётчика ошибку определить нельзя.',
    'Meter readings are absent, so the forecast error is not shown as zero.':
        'Без показаний счётчика ошибку определить нельзя.',
  };
  for (final entry in notes.entries) {
    note = note.replaceAll(entry.key, entry.value);
  }
  return note;
}
