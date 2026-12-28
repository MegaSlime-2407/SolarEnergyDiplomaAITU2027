// The backend returns English phrases. The Russian interface translates them with these lists.

const TITLES = {
  "High solar generation": "Высокая выработка солнца",
  "Low solar generation": "Низкая выработка солнца",
  "High facility demand": "Высокая нагрузка предприятия",
  "Limited battery capacity": "Ограниченная ёмкость батареи",
  "uploaded file": "Загруженный файл",
  "unnamed site": "Предприятие без названия",
};

const LABELS = {
  simulated: "смоделированные данные",
  "uploaded file": "данные из файла",
};

const REASONS = {
  "Surplus goes to the battery": "Излишек идёт в батарею",
  "Charge is limited by the maximum state of charge": "Заряд ограничен максимумом батареи",
  "Charge is limited by the power limit": "Заряд ограничен мощностью батареи",
  "Charge is limited by the daily cycle limit": "Заряд ограничен лимитом циклов",
  "Battery covers the deficit": "Нехватку покрывает батарея",
  "Discharge is limited by the minimum state of charge": "Минимум заряда, остаток из сети",
  "Discharge is limited by the power limit": "Предел мощности, остаток из сети",
  "Discharge is limited by the daily cycle limit": "Лимит циклов, остаток из сети",
  "Surplus is unused because the battery is at its maximum state of charge": "Батарея заряжена до максимума, излишек не используется",
  "Surplus is unused because the daily cycle limit is used up": "Лимит циклов, излишек не используется",
  "Surplus is unused": "Излишек не используется",
  "The grid covers the deficit because the daily cycle limit is used up": "Лимит циклов, берём из сети",
  "The grid covers the deficit because the battery is at its minimum state of charge": "Минимум заряда, берём из сети",
  "The grid covers the deficit": "Берём из сети",
  "Solar matches the load": "Солнце полностью покрывает нагрузку",
};

const COMPARISON_NOTES = {
  "Both calculations stayed inside the battery limits.": "Оба расчёта не вышли за пределы батареи.",
  "The main plan breaks a battery limit. Failing hours are listed on that plan.": "Основной расчёт нарушает предел батареи.",
  "The simple rule exceeded a battery limit. Its higher solar use is not a successful result. The feasible main plan remains valid.":
    "Простое правило нарушило предел батареи, поэтому его результат не считается успешным. Основной расчёт остаётся в силе.",
};

// Codes, so both languages need text.
const METHODS = {
  given_series: ["прогноз из файла", "forecast from the file"],
  gradient_boosting: ["градиентный бустинг", "gradient boosting"],
  persistence_because_history_is_short: ["как вчера (мало истории для обучения)", "same as yesterday (history is too short to train)"],
};

const FIELDS = {
  "panel power": "мощность панелей",
  load: "нагрузка предприятия",
  solar: "выработка солнца",
  "solar or irradiance": "выработка солнца или освещённость",
  "24 hourly load values": "нужна нагрузка ровно за 24 часа",
  power: "мощность батареи",
  capacity: "ёмкость батареи",
  "minimum state of charge": "минимальный заряд",
  "maximum state of charge": "максимальный заряд",
  "initial state of charge": "начальный заряд",
  "daily cycle limit": "лимит циклов",
  "state of charge window": "диапазон заряда",
  "minimum state of charge above maximum": "минимальный заряд больше максимального",
  "initial state of charge outside the window": "начальный заряд вне диапазона",
  "second battery is out of scope": "в файле вторая батарея, поддерживается только одна",
};

const REJECTIONS = {
  "solar and load must cover the same hours": "Солнце и нагрузка должны быть за одни и те же часы.",
  "solar and load must not be negative": "Солнце и нагрузка не могут быть отрицательными.",
  "load and solar history must have the same length": "История солнца и нагрузки должна быть одинаковой длины.",
  "history must contain at least 24 hours": "В файле должно быть не меньше 24 часов.",
  "history must not contain a negative power": "В файле есть отрицательная мощность.",
  "irradiance history must cover every historical hour": "Освещённость должна быть указана для каждого часа истории.",
  "the next-day irradiance forecast must have 24 values": "В прогнозе освещённости должно быть 24 значения.",
  "meter readings for the forecast day must have 24 values": "В показаниях счётчика должно быть 24 значения.",
  "meter readings must not be negative": "Показания счётчика не могут быть отрицательными.",
  "a given forecast must contain 24 hourly values": "В прогнозе должно быть 24 значения.",
  "a given forecast must not contain a negative power": "В прогнозе есть отрицательная мощность.",
  "yesterday's series must contain 24 hourly values": "В данных за вчера должно быть 24 значения.",
};

const translate = (dictionary, text) => (language === "en" ? text : dictionary[text] ?? text);
const methodText = (method) => (METHODS[method] ? tr(...METHODS[method]) : method);

function reasonText(reason) {
  return reason.split(". ").map((part) => translate(REASONS, part)).join(". ");
}

function missingText(items) {
  const names = items.map((item) => translate(FIELDS, item)).join(", ");
  return tr(`Не хватает данных: ${names}.`, `Missing data: ${names}.`);
}

function rejectedText(text) {
  const limits = text.match(/rejected limits: ([^\[\n]+)/);
  if (limits) {
    const names = limits[1].trim().split(", ").map((item) => translate(FIELDS, item)).join(", ");
    return tr(`Проверьте пределы батареи: ${names}.`, `Check the battery limits: ${names}.`);
  }
  return tr(REJECTIONS[text] ?? text, `${text[0].toUpperCase()}${text.slice(1)}.`);
}

const locale = () => tr("ru-RU", "en-US");

function number(value, digits = 1) {
  return value.toLocaleString(locale(), { maximumFractionDigits: digits });
}

function fixed(value, digits = 2) {
  return value.toLocaleString(locale(), { minimumFractionDigits: digits, maximumFractionDigits: digits });
}

function escapeHtml(value) {
  const symbols = { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" };
  return String(value).replace(/[&<>"']/g, (symbol) => symbols[symbol]);
}
