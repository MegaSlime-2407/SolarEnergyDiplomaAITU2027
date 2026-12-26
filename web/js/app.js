// Connects the screens to the backend.

let current = null;
let arm = "main";
let scenarios = null;
let checkMessage = null;
let decisionError = null;

const byId = (id) => document.getElementById(id);

// Takes a function that returns the text, so the message can be drawn again in the other language.
function showCheck(describe, failed = false) {
  checkMessage = { describe, failed };
  drawCheck();
}

function drawCheck() {
  const box = byId("file-check");
  box.textContent = checkMessage.describe();
  box.classList.toggle("error-text", checkMessage.failed);
}

// Runs one request: blocks the buttons, then draws the result or shows the error.
async function run(action, onError = (describe) => showCheck(describe, true)) {
  document.body.classList.add("busy");
  updateButtons(true);
  try {
    render(await action());
    return true;
  } catch (error) {
    if (!(error instanceof ApiError)) console.error(error);
    onError(error instanceof ApiError ? error.describe : () => tr("Не удалось показать результат.", "Could not show the result."));
    return false;
  } finally {
    document.body.classList.remove("busy");
    updateButtons(false);
  }
}

function updateButtons(busy) {
  document.querySelectorAll("[data-action]").forEach((button) => { button.disabled = busy; });
  document.querySelectorAll("[data-needs-run]").forEach((button) => { button.disabled = busy || !current; });
}

async function loadScenarios() {
  try {
    scenarios = await api.scenarios();
    return true;
  } catch (error) {
    scenarios = null;
    showCheck(error.describe, true);
    return false;
  } finally {
    drawScenarios();
  }
}

function drawScenarios() {
  const select = byId("scenario-name");
  const selected = select.value;
  const rows = scenarios ?? [{ name: "", title: tr("Сервер недоступен", "Server unavailable") }];
  select.innerHTML = rows.map((row) => `<option value="${escapeHtml(row.name)}">${escapeHtml(translate(TITLES, row.title))}</option>`).join("");
  if (rows.some((row) => row.name === selected)) select.value = selected;
}

function render(payload) {
  current = payload;
  decisionError = null;
  fillLimits(payload.limits);
  showCheck(passedText);
  draw();
  document.querySelectorAll(".empty").forEach((block) => { block.hidden = true; });
  document.querySelectorAll(".result").forEach((block) => { block.hidden = false; });
}

function draw() {
  renderLimitCompare();
  renderBalance();
  renderPlan();
  renderDecision();
  renderError();
}

function sourceText() {
  return `${translate(TITLES, current.facility_name)} · ${translate(LABELS, current.labelled)}`;
}

function passedText() {
  const power = number(current.panel_power_kw);
  return tr(
    `Проверка пройдена. ${sourceText()}. Мощность панелей ${power} кВт, план на ${current.horizon_hours} часа.`,
    `Check passed. ${sourceText()}. Panel power ${power} kW, plan for ${current.horizon_hours} hours.`,
  );
}

function renderLimitCompare() {
  if (!current.previous_limits) {
    byId("limit-compare").textContent = "";
    return;
  }
  const before = limitsSummary(current.previous_limits);
  const after = limitsSummary(current.limits);
  byId("limit-compare").textContent = tr(`Было: ${before}. Стало: ${after}.`, `Before: ${before}. Now: ${after}.`);
}

function renderBalance() {
  const main = current.main.indicators;
  const rule = current.simple_rule.indicators;
  const limit = fixed(current.limits.daily_cycle_limit);
  const percent = (value) => (value === null ? tr("солнца нет", "no solar") : `${number(value * 100)}% ${tr("солнца", "of solar")}`);

  byId("balance-source").textContent = sourceText();
  byId("cycle-warning").hidden = !current.simple_rule.cycle_limit_exceeded;
  byId("cycle-warning-text").textContent = tr(
    `${fixed(rule.equivalent_cycles)} из ${limit}. Основной расчёт: ${fixed(main.equivalent_cycles)}.`,
    `${fixed(rule.equivalent_cycles)} of ${limit}. Main calculation: ${fixed(main.equivalent_cycles)}.`,
  );
  byId("comparison-note").textContent = translate(COMPARISON_NOTES, current.comparison.note);

  const kwh = tr("кВт·ч", "kWh");
  const pair = (keys) => [
    { name: tr("Основной расчёт", "Main calculation"), color: COLORS.green, values: keys.map((key) => main[key]) },
    { name: tr("Простое правило", "Simple rule"), color: COLORS.blue, values: keys.map((key) => rule[key]) },
  ];
  byId("energy-chart").innerHTML = barChart(
    tr("Энергия за день, кВт·ч", "Daily energy, kWh"),
    [tr("Солнце использовано", "Solar used"), tr("Из сети", "From grid"), tr("Излишек", "Surplus")],
    pair(["solar_used_kwh", "grid_kwh", "unused_surplus_kwh"]),
    kwh,
  );
  byId("cycles-chart").innerHTML = barChart(
    tr("Циклы батареи", "Battery cycles"),
    [tr("Циклы за день", "Cycles per day")],
    pair(["equivalent_cycles"]),
    tr("цикла", "cycles"),
  );

  const cards = (name, data) => [
    [`${tr("Солнце использовано", "Solar used")}, ${name}`, `${number(data.solar_used_kwh)} ${kwh}`, percent(data.solar_utilization)],
    [`${tr("Из сети", "From grid")}, ${name}`, `${number(data.grid_kwh)} ${kwh}`, `${tr("пик", "peak")} ${number(data.grid_peak_kw)} ${tr("кВт", "kW")}`],
    [`${tr("Циклы батареи", "Battery cycles")}, ${name}`, fixed(data.equivalent_cycles), `${data.cycle_limit_held ? tr("в пределах лимита", "within the limit of") : tr("выше лимита", "above the limit of")} ${limit}`],
  ];
  byId("balance-cards").innerHTML = [...cards(tr("основной расчёт", "main calculation"), main), ...cards(tr("простое правило", "simple rule"), rule)]
    .map(([title, value, note]) => `<article class="card"><span>${title}</span><strong>${value}</strong><span>${note}</span></article>`)
    .join("");
}

function batteryText(value) {
  if (Math.abs(value) < 0.05) return "—";
  return value > 0
    ? `<b class="charge">${tr("Заряд", "Charge")} +${fixed(value, 1)}</b>`
    : `<b class="discharge">${tr("Разряд", "Discharge")} −${fixed(-value, 1)}</b>`;
}

function renderPlan() {
  const rows = current[arm].hours;
  const values = (key) => rows.map((row) => row[key]);
  const peak = niceMax(Math.max(...values("solar_kw"), ...values("load_kw"), ...values("grid_kw")));

  byId("power-chart").innerHTML = lineChart(tr("Мощность по часам, кВт", "Hourly power, kW"), [
    { name: tr("Солнце", "Solar"), color: COLORS.green, values: values("solar_kw") },
    { name: tr("Нагрузка", "Load"), color: COLORS.blue, values: values("load_kw") },
    { name: tr("Из сети", "From grid"), color: COLORS.orange, values: values("grid_kw") },
  ], peak);
  byId("charge-chart").innerHTML = lineChart(tr("Уровень заряда на конец часа, %", "Charge level at the end of the hour, %"), [
    { name: tr("Заряд батареи", "Battery charge"), color: COLORS.dark, values: rows.map((row) => row.soc_end * 100) },
  ], 100);

  byId("plan-body").innerHTML = rows.map((row) => `
    <tr>
      <th scope="row">${row.label}</th>
      <td>${number(row.solar_kw)}</td>
      <td>${number(row.load_kw)}</td>
      <td>${batteryText(row.battery_kw)}</td>
      <td>${number(row.soc_end * 100, 0)}%</td>
      <td>${number(row.grid_kw)}</td>
      <td class="text">${escapeHtml(reasonText(row.reason))}</td>
    </tr>`).join("");
}

function renderDecision() {
  const note = byId("decision-note");
  note.classList.toggle("error-text", Boolean(decisionError));
  if (decisionError) {
    note.textContent = decisionError();
    return;
  }
  const decisions = {
    accept: tr("План принят, решение сохранено.", "The plan is accepted, the decision is saved."),
    reject: tr("План отклонён, решение сохранено.", "The plan is rejected, the decision is saved."),
  };
  const decision = decisions[current.decision] ?? tr("Решение по плану ещё не принято.", "No decision on the plan yet.");
  note.textContent = `${decision} ${tr("Команды на оборудование не отправляются.", "No commands are sent to equipment.")}`;
}

function renderError() {
  const forecast = current.forecast;
  const present = forecast.meters === "present";
  const error = (value) => (value === null || value === undefined ? tr("нет данных", "no data") : `${fixed(value)} ${tr("кВт", "kW")}`);

  byId("error-absent").hidden = present;
  byId("error-summary").hidden = !present;
  byId("forecast-chart").hidden = !present;
  if (present) {
    const yesterday = tr("как вчера", "same as yesterday");
    byId("error-summary").innerHTML = [
      [tr("Солнце, средняя ошибка", "Solar, mean error"), error(forecast.mae_main_solar), `${yesterday}: ${error(forecast.mae_persistence_solar)}`],
      [tr("Нагрузка, средняя ошибка", "Load, mean error"), error(forecast.mae_main_load), `${yesterday}: ${error(forecast.mae_persistence_load)}`],
      [tr("Способ прогноза", "Forecast method"), escapeHtml(methodText(forecast.main_method)), ""],
    ].map(([title, value, note]) => `<article class="card"><span>${title}</span><strong>${value}</strong><span>${note}</span></article>`).join("");

    const series = [{ name: tr("Прогноз", "Forecast"), color: COLORS.green, values: forecast.hours.map((row) => row.solar_kw) }];
    if (forecast.hours.every((row) => typeof row.persistence_solar_kw === "number")) {
      series.push({ name: tr("Как вчера", "Same as yesterday"), color: COLORS.orange, values: forecast.hours.map((row) => row.persistence_solar_kw) });
    }
    series.push({ name: tr("Счётчик", "Meter"), color: COLORS.dark, values: forecast.hours.map((row) => row.meter_solar_kw) });
    byId("forecast-chart").innerHTML = lineChart(tr("Солнце: прогноз и счётчик, кВт", "Solar: forecast and meter, kW"), series, niceMax(Math.max(...series.flatMap((item) => item.values))));
  }

  const cell = (value) => (value === null || value === undefined ? "—" : number(value));
  byId("error-body").innerHTML = forecast.hours.map((row) => `
    <tr>
      <th scope="row">${row.label}</th>
      <td>${cell(row.solar_kw)}</td>
      <td>${cell(row.persistence_solar_kw)}</td>
      <td>${cell(row.meter_solar_kw)}</td>
      <td>${cell(row.load_kw)}</td>
      <td>${cell(row.meter_load_kw)}</td>
    </tr>`).join("");
}

byId("run-scenario").addEventListener("click", async () => {
  if (!byId("scenario-name").value) {
    if (await loadScenarios()) showCheck(() => tr("Связь с сервером восстановлена. Выберите сценарий.", "The server is available again. Choose a scenario."));
    return;
  }
  const name = byId("scenario-name").value;
  if (await run(() => api.runScenario(name))) openScreen("balance");
});

byId("limits-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const limits = readLimits();
  if (!limits) return;

  const text = byId("facility").value.trim();
  if (!text) {
    showCheck(() => tr("Вставьте данные предприятия или запустите тестовый сценарий.", "Paste the facility data or run a test scenario."), true);
    return;
  }

  let action;
  if (text.startsWith("{")) {
    let facility;
    try {
      facility = JSON.parse(text);
    } catch (error) {
      showCheck(() => tr("Это неправильный JSON. Проверьте скобки, кавычки и запятые.", "This JSON is not valid. Check brackets, quotes and commas."), true);
      return;
    }
    action = () => api.runFacility({ ...facility, limits });
  } else {
    const panelPower = byId("panel-power").valueAsNumber;
    if (!(panelPower > 0)) {
      showCheck(() => tr("Для CSV укажите мощность панелей больше нуля.", "For CSV, enter a panel power above zero."), true);
      return;
    }
    action = () => api.runCsv({ panel_power_kw: panelPower, csv_text: text, limits });
  }
  if (await run(action)) openScreen("balance");
});

byId("apply-limits").addEventListener("click", () => {
  const limits = readLimits();
  if (limits) run(() => api.applyLimits(current.id, limits));
});

LIMIT_FIELDS.forEach(({ name }) => limitInput(name).addEventListener("change", readLimits));

document.querySelectorAll("[data-arm]").forEach((button) => {
  button.addEventListener("click", () => {
    arm = button.dataset.arm;
    document.querySelectorAll("[data-arm]").forEach((other) => {
      other.setAttribute("aria-pressed", String(other === button));
    });
    if (current) renderPlan();
  });
});

document.querySelectorAll("[data-decision]").forEach((button) => {
  button.addEventListener("click", () => run(() => api.decide(current.id, button.dataset.decision), (describe) => {
    decisionError = describe;
    renderDecision();
  }));
});

document.addEventListener("languagechange", () => {
  drawScenarios();
  drawCheck();
  if (byId("limits-error").textContent) readLimits();
  if (current) draw();
});

showCheck(() => tr("Данные ещё не загружены.", "No data loaded yet."));
updateButtons(false);
loadScenarios();
