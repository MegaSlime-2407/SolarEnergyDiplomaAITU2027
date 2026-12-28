// Connects the screens to the backend.

let current = null;
let arm = "main";
let scenarios = null;
let source = null;
let sourceRequest = 0;
let busy = false;
let checkMessage = null;
let decisionError = null;

const byId = (id) => document.getElementById(id);

// Takes a function that returns the text, so the message can be drawn again in the other language.
function showCheck(describe = () => "", failed = false) {
  checkMessage = { describe, failed };
  drawCheck();
}

function drawCheck() {
  const items = source?.data ? checkFacility(source.data, source.panelPower) : [];
  const signs = { ok: "✓ ", fail: "✗ ", none: "" };
  byId("check-list").innerHTML = items
    .map(({ title, state, text }) => `<li><span>${title}</span><b class="${state}">${signs[state]}${escapeHtml(text)}</b></li>`)
    .join("");
  renderLimitCompare();
  const box = byId("file-check");
  box.textContent = checkMessage.describe();
  box.classList.toggle("error-text", checkMessage.failed);
  byId("calculate").disabled = busy || !items.length || items.some((item) => item.state === "fail");
}

function setBusy(value) {
  busy = value;
  document.body.classList.toggle("busy", busy);
  document.querySelectorAll("[data-action], #source-list input").forEach((control) => { control.disabled = busy; });
  document.querySelectorAll("[data-needs-run]").forEach((button) => { button.disabled = busy || !current; });
  drawCheck();
}

// Runs one request: blocks the buttons, then draws the result or shows the error.
async function run(action, onError = (describe) => showCheck(describe, true)) {
  setBusy(true);
  try {
    render(await action());
    return true;
  } catch (error) {
    if (!(error instanceof ApiError)) console.error(error);
    onError(error instanceof ApiError ? error.describe : () => tr("Не удалось показать результат.", "Could not show the result."));
    return false;
  } finally {
    setBusy(false);
  }
}

async function loadScenarios() {
  try {
    scenarios = await api.scenarios();
    drawSources();
    if (!source && scenarios.length) await selectScenario(scenarios[0].name);
  } catch (error) {
    scenarios = null;
    drawSources();
    showCheck(error.describe, true);
  }
}

function drawSources() {
  const card = (value, title, note, checked) => `
    <label class="source">
      <input type="radio" name="source" value="${escapeHtml(value)}" ${checked ? "checked" : ""} ${busy ? "disabled" : ""}>
      <span><strong>${escapeHtml(title)}</strong><span>${escapeHtml(note)}</span></span>
    </label>`;
  const rows = (scenarios ?? []).map((row) => card(
    row.name,
    translate(TITLES, row.title),
    SCENARIO_NOTES[row.name] ? tr(...SCENARIO_NOTES[row.name]) : "",
    source?.kind === "scenario" && source.name === row.name,
  ));
  if (!scenarios) {
    rows.push(`<p class="source-empty">${tr("Сценарии не загружены.", "Scenarios are not loaded.")} <button type="button" id="retry">${tr("Повторить", "Try again")}</button></p>`);
  }
  if (source?.kind === "file") rows.push(card("file", source.fileName, tr("Файл с компьютера", "File from the computer"), true));
  byId("source-list").innerHTML = rows.join("");
  byId("panel-power-block").hidden = !source?.askPanelPower;
}

async function selectScenario(name) {
  const request = ++sourceRequest;
  source = { kind: "scenario", name, data: null };
  showCheck();
  drawSources();
  try {
    const detail = await api.scenario(name);
    if (request !== sourceRequest) return;
    source.data = scenarioData(detail);
    source.panelPower = source.data.panelPower;
    fillLimits(detail.limits);
    showCheck();
  } catch (error) {
    if (request !== sourceRequest) return;
    source = null;
    drawSources();
    showCheck(error.describe, true);
  }
}

async function selectFile(file) {
  const request = ++sourceRequest;
  source = { kind: "file", fileName: file.name, data: null };
  showCheck();
  drawSources();
  try {
    const data = await readFacilityFile(file);
    if (request !== sourceRequest) return;
    source.data = data;
    source.panelPower = data.panelPower;
    source.askPanelPower = !(data.panelPower > 0);
    byId("panel-power").value = "";
    if (data.facility?.limits) fillLimits(data.facility.limits);
    showCheck();
  } catch (error) {
    if (request !== sourceRequest) return;
    if (!(error instanceof FileError)) console.error(error);
    showCheck(error instanceof FileError ? error.describe : () => tr("Не удалось прочитать файл.", "Could not read the file."), true);
  }
  drawSources();
}

const sameLimits = (one, two) => LIMIT_FIELDS.every(({ name }) => one[name] === two[name]);

// The same source with new limits updates the stored run, so the page can compare old and new limits.
async function calculate(limits) {
  const repeated = source.runId && source.runId === current?.id;
  if (repeated && sameLimits(limits, current.limits)) return current;
  if (repeated) {
    const id = source.runId;
    source.runId = null;
    const updated = await api.applyLimits(id, limits);
    source.runId = id;
    return updated;
  }
  let result = source.kind === "scenario" ? await api.runScenario(source.name) : await runFile(source, limits);
  if (!sameLimits(limits, result.limits)) result = await api.applyLimits(result.id, limits);
  source.runId = result.id;
  return result;
}

function render(payload) {
  current = payload;
  decisionError = null;
  fillLimits(payload.limits);
  showCheck();
  draw();
  document.querySelectorAll(".empty").forEach((block) => { block.hidden = true; });
  document.querySelectorAll(".result").forEach((block) => { block.hidden = false; });
}

function draw() {
  renderBalance();
  renderSolarBar();
  renderHours();
  renderPlan();
  renderDecision();
  renderError();
}

function sourceText() {
  return `${translate(TITLES, current.facility_name)} · ${translate(LABELS, current.labelled)}`;
}

function renderLimitCompare() {
  if (!current?.previous_limits || source?.runId !== current.id) {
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

// Solar energy of the main calculation: straight to the load, to the battery, not used.
function renderSolarBar() {
  const { solar_kwh: total, solar_used_kwh: used, solar_utilization: share, unused_surplus_kwh: surplus } = current.main.indicators;
  const battery = current.main.hours.reduce((sum, row) => sum + row.charge_kw, 0);
  const energy = (value) => `${number(value)} ${tr("кВт·ч", "kWh")}`;
  const parts = [
    { name: tr("Сразу на предприятие", "Straight to the facility"), color: COLORS.green, value: Math.max(0, used - battery) },
    { name: tr("В батарею", "To the battery"), color: COLORS.orange, value: battery },
    { name: tr("Излишек", "Surplus"), color: COLORS.gray, value: surplus },
  ].map((part) => ({ ...part, text: energy(part.value) }));

  const title = tr("Куда уходит солнечная энергия", "Where the solar energy goes");
  const label = `${title}. ${parts.map((part) => `${part.name}: ${part.text}`).join(", ")}`;
  byId("solar-bar").innerHTML = `
    <h2>${title}</h2>
    ${splitBar(parts, total, label)}
    <div class="split-values">
      <p><strong>${share === null ? "—" : `${number(share * 100)}%`}</strong><span>${share === null ? tr("Солнца нет", "No solar") : tr("Солнца используется", "Of solar is used")}</span></p>
      ${parts.map((part) => `<p><strong>${part.text}</strong><span><i style="background:${part.color}"></i>${part.name}</span></p>`).join("")}
    </div>`;
}

function renderHours() {
  const rows = current.main.hours;
  const limits = current.limits;
  const hours = rows.map((row) => row.label);
  const values = (key) => rows.map((row) => row[key]);
  const charge = (plan) => plan.hours.map((row) => row.soc_end * 100);
  const kw = tr("кВт", "kW");

  byId("hours-chart").innerHTML = `<h2>${tr("Сутки по часам, основной расчёт", "The day by hour, main calculation")}</h2>${[
    hourChart(tr("Солнце и нагрузка, кВт", "Solar and load, kW"), [
      { name: tr("Солнце", "Solar"), color: COLORS.green, values: values("solar_kw"), area: true },
      { name: tr("Нагрузка", "Load"), color: COLORS.blue, values: values("load_kw") },
    ], { max: niceMax(Math.max(...values("solar_kw"), ...values("load_kw"))), unit: kw, hours }),
    hourChart(tr("Работа батареи, кВт", "Battery power, kW"), [
      { name: tr("Заряд", "Charge"), color: COLORS.orange, values: values("charge_kw") },
      { name: tr("Разряд", "Discharge"), color: COLORS.blue, values: values("discharge_kw").map((value) => (value ? -value : 0)) },
    ], { min: -limits.power_kw, max: limits.power_kw, unit: kw, hours, bars: true }),
    hourChart(tr("Уровень заряда на конец часа, %", "Charge level at the end of the hour, %"), [
      { name: tr("Простое правило", "Simple rule"), color: COLORS.gray, values: charge(current.simple_rule) },
      { name: tr("Основной расчёт", "Main calculation"), color: COLORS.dark, values: charge(current.main) },
    ], {
      max: 100,
      unit: "%",
      hours,
      marks: [
        { name: tr("максимум", "maximum"), value: limits.soc_max * 100, below: true },
        { name: tr("минимум", "minimum"), value: limits.soc_min * 100, below: limits.soc_min > 0.15 },
      ],
    }),
  ].join("")}`;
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

byId("source-list").addEventListener("change", (event) => {
  if (event.target.value !== "file") selectScenario(event.target.value);
});

byId("source-list").addEventListener("click", (event) => {
  if (event.target.id === "retry") loadScenarios();
});

byId("choose-file").addEventListener("click", () => byId("facility-file").click());

byId("facility-file").addEventListener("change", (event) => {
  const [file] = event.target.files;
  event.target.value = "";
  if (file) selectFile(file);
});

byId("panel-power").addEventListener("input", (event) => {
  source.panelPower = event.target.valueAsNumber;
  source.runId = null;
  drawCheck();
});

byId("limits-form").addEventListener("submit", async (event) => {
  event.preventDefault();
  const limits = readLimits();
  if (!limits || byId("calculate").disabled) return;
  if (await run(() => calculate(limits))) openScreen("balance");
});

LIMIT_FIELDS.forEach(({ name }) => {
  limitInput(name).addEventListener("change", readLimits);
  limitInput(name).addEventListener("input", drawCheck);
});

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
  drawSources();
  drawCheck();
  if (byId("limits-error").textContent) readLimits();
  if (current) draw();
});

showCheck();
setBusy(false);
loadScenarios();
