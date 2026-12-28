// Data source for the calculation: a test scenario or a file from the computer.

const COLUMNS = ["solar_kw", "load_kw", "irradiance_wm2", "meter_solar_kw", "meter_load_kw"];
const MAX_FILE_BYTES = 2 * 1024 * 1024;

const SCENARIO_NOTES = {
  "high-solar": ["Ясный день, много излишка", "Clear day, large surplus"],
  "low-solar": ["Пасмурный день, солнца мало", "Overcast day, little solar"],
  "high-demand": ["Нагрузка почти вдвое выше обычной", "Load is almost twice the usual level"],
  "limited-battery": ["Ёмкость 20 кВт·ч, мощность 10 кВт", "Capacity 20 kWh, power 10 kW"],
};

class FileError extends Error {
  constructor(describe) {
    super(describe());
    this.describe = describe;
  }
}

const isEmpty = (value) => value === undefined || value === null || value === "";
const toNumber = (value) => (isEmpty(value) || typeof value === "boolean" ? NaN : Number(value));

function parseCsv(text) {
  const lines = text.split(/\r?\n/).map((line, index) => ({ line, number: index + 1 })).filter(({ line }) => line.replace(/[\s,;]/g, ""));
  if (!lines.length) throw new FileError(() => tr("Файл пустой.", "The file is empty."));

  // Excel with Russian settings saves "10,5;40,2" instead of "10.5,40.2".
  const header = lines[0].line;
  const delimiter = [";", "\t", ","].find((symbol) => header.includes(symbol)) ?? ",";
  const split = (line) => line.split(delimiter).map((cell) => cell.trim().replace(/^"(.*)"$/, "$1").trim());
  const names = split(header).map((name) => name.toLowerCase());

  const rows = lines.slice(1).map(({ line, number }) => {
    const row = { line: number };
    split(line).forEach((cell, index) => {
      if (names[index]) row[names[index]] = delimiter === "," ? cell : cell.replace(",", ".");
    });
    return row;
  });
  const panelPower = rows.length ? toNumber(rows[0].panel_power_kw) : NaN;
  return { format: "csv", rows, panelPower, role: rows.length === 24 ? "forecast" : "history" };
}

function parseJson(text) {
  let facility;
  try {
    facility = JSON.parse(text);
  } catch (error) {
    throw new FileError(() => tr("Это неправильный JSON. Проверьте скобки, кавычки и запятые.", "This JSON is not valid. Check brackets, quotes and commas."));
  }
  if (!facility || typeof facility !== "object" || Array.isArray(facility)) {
    throw new FileError(() => tr("В JSON должен быть один объект с полями panel_power_kw и hours.", "The JSON must be one object with panel_power_kw and hours."));
  }
  const hours = Array.isArray(facility.hours) ? facility.hours : [];
  const rows = hours.map((row, index) => ({ ...row, line: index + 1 }));
  const role = facility.series_role ?? (rows.length > 24 ? "history" : "forecast");
  return { format: "json", rows, panelPower: toNumber(facility.panel_power_kw), role, facility };
}

async function readFacilityFile(file) {
  if (file.size > MAX_FILE_BYTES) throw new FileError(() => tr("Файл больше 2 МБ.", "The file is larger than 2 MB."));
  let text;
  try {
    text = (await file.text()).trim();
  } catch (error) {
    throw new FileError(() => tr("Не удалось прочитать файл.", "Could not read the file."));
  }
  const isJson = file.name.toLowerCase().endsWith(".json") || text.startsWith("{");
  return isJson ? parseJson(text) : parseCsv(text);
}

function scenarioData(detail) {
  return {
    format: "scenario",
    rows: detail.hours.map((row, index) => ({ ...row, line: index + 1 })),
    panelPower: detail.panel_power_kw,
    role: "forecast",
    meters: detail.meters === "present",
  };
}

// Returns null when every row has a correct number in the column.
function columnProblem(rows, column) {
  if (rows.every((row) => isEmpty(row[column]))) return { missing: true, text: tr(`нет поля ${column}`, `no ${column} field`) };
  const bad = rows.find((row) => !(toNumber(row[column]) >= 0 && Number.isFinite(toNumber(row[column]))));
  if (!bad) return null;
  const value = toNumber(bad[column]);
  const reason = isEmpty(bad[column]) ? tr("пусто", "empty") : value < 0 ? tr("меньше нуля", "below zero") : tr("не число", "not a number");
  return { missing: false, text: tr(`${column}, строка ${bad.line}: ${reason}`, `${column}, row ${bad.line}: ${reason}`) };
}

function hoursProblem(data) {
  const count = data.rows.length;
  if (data.role === "history" ? count >= 24 : count === 24) return null;
  return data.role === "history"
    ? tr(`${count} ч, нужно не меньше 24`, `${count} h, at least 24 needed`)
    : tr(`${count} ч, нужно ровно 24`, `${count} h, exactly 24 needed`);
}

function hasMeters(data) {
  if (data.format === "scenario") return data.meters;
  if (data.format === "json") return Boolean(data.facility.meter_solar_kw && data.facility.meter_load_kw);
  return data.rows.length > 0 && !columnProblem(data.rows, "meter_solar_kw") && !columnProblem(data.rows, "meter_load_kw");
}

// state: "ok", "fail" blocks the calculation, "none" is optional data that is absent.
function checkFacility(data, panelPower) {
  const present = tr("есть", "present");
  const absent = tr("нет", "absent");
  const item = (title, problem, text) => ({ title, state: problem ? "fail" : "ok", text: problem || text });
  const optional = (title, exists) => ({ title, state: exists ? "ok" : "none", text: exists ? present : absent });

  const load = data.rows.length ? columnProblem(data.rows, "load_kw")?.text ?? hoursProblem(data) : tr("нет поля load_kw", "no load_kw field");
  const irradiance = data.rows.length > 0 && !columnProblem(data.rows, "irradiance_wm2");
  let solar = data.rows.length ? columnProblem(data.rows, "solar_kw") : { text: tr("нет поля solar_kw", "no solar_kw field") };
  const fromIrradiance = Boolean(solar?.missing && irradiance && data.role === "history");
  if (fromIrradiance) solar = null;

  const limits = limitProblems();
  const start = limitInput("soc_start").valueAsNumber;
  const startProblem = limits.find((problem) => problem.name === "soc_start");
  return [
    item(tr("Мощность панелей", "Panel power"), panelPower > 0 ? "" : tr("нет panel_power_kw", "no panel_power_kw"), `${number(panelPower)} ${tr("кВт", "kW")}`),
    item(tr("Нагрузка предприятия", "Facility load"), load, tr(`${data.rows.length} ч`, `${data.rows.length} h`)),
    item(tr("Выработка солнца", "Solar generation"), solar?.text, fromIrradiance ? tr("по освещённости", "from irradiance") : present),
    item(tr("Начальный заряд батареи", "Initial battery charge"), startProblem ? tr("исправьте", "fix it") : "", `${number(start)}%`),
    item(tr("Пределы батареи", "Battery limits"), limits.length ? tr("исправьте", "fix them") : "", tr("согласованы", "consistent")),
    optional(tr("Освещённость", "Irradiance"), irradiance),
    optional(tr("Показания счётчика", "Meter readings"), hasMeters(data)),
  ];
}

// Clean CSV for the API: comma, dot in numbers, only the known columns.
function cleanCsv(data) {
  const columns = COLUMNS.filter((column) => !columnProblem(data.rows, column));
  return [columns, ...data.rows.map((row) => columns.map((column) => toNumber(row[column])))].map((row) => row.join(",")).join("\n");
}

function runFile(source, limits) {
  const name = source.fileName.slice(0, 200);
  if (source.data.format === "csv") {
    return api.runCsv({ facility_name: name, labelled: "uploaded file", panel_power_kw: source.panelPower, csv_text: cleanCsv(source.data), limits });
  }
  return api.runFacility({
    facility_name: name,
    labelled: "uploaded file",
    ...source.data.facility,
    panel_power_kw: source.panelPower,
    series_role: source.data.role,
    limits,
  });
}
