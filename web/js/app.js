// Connects the screens to the backend.

let current = null;
let arm = "main";
let quantity = "solar";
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
  renderSummary();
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

// Totals of the day for both calculations.
function renderSummary() {
  const plans = [current.main, current.simple_rule];
  const limits = current.limits;
  const total = (key) => current.main.hours.reduce((sum, row) => sum + row[key], 0);
  const endCharge = (plan) => plan.hours.at(-1).soc_end;
  const kw = tr("кВт", "kW");
  const kwh = tr("кВт·ч", "kWh");

  const rows = [
    [`${tr("Солнце использовано", "Solar used")}, ${kwh}`, ({ indicators }) => number(indicators.solar_used_kwh)],
    [tr("Доля солнца", "Share of solar"), ({ indicators }) => (indicators.solar_utilization === null ? "—" : `${number(indicators.solar_utilization * 100)}%`)],
    [`${tr("Из сети", "From grid")}, ${kwh}`, ({ indicators }) => number(indicators.grid_kwh)],
    [`${tr("Пик из сети", "Grid peak")}, ${kw}`, ({ indicators }) => number(indicators.grid_peak_kw)],
    [`${tr("Излишек", "Surplus")}, ${kwh}`, ({ indicators }) => number(indicators.unused_surplus_kwh)],
    [tr(`Циклы батареи, лимит ${fixed(limits.daily_cycle_limit)}`, `Battery cycles, limit ${fixed(limits.daily_cycle_limit)}`),
      ({ indicators }) => (indicators.cycle_limit_held ? fixed(indicators.equivalent_cycles) : `<b class="error-text">${fixed(indicators.equivalent_cycles)}</b>`)],
    [tr(`Заряд в конце дня, в начале ${number(limits.soc_start * 100)}%`, `Charge at the end of the day, ${number(limits.soc_start * 100)}% at the start`),
      (plan) => `${number(endCharge(plan) * 100)}%`],
  ];

  const moreGrid = current.main.indicators.grid_kwh - current.simple_rule.indicators.grid_kwh;
  const moreCharge = (endCharge(current.main) - endCharge(current.simple_rule)) * limits.capacity_kwh;
  const note = moreGrid > 0.05 && moreCharge > 0.05
    ? tr(
      `Основной расчёт берёт из сети на ${number(moreGrid)} ${kwh} больше, но к концу дня в батарее остаётся на ${number(moreCharge)} ${kwh} больше.`,
      `The main calculation takes ${number(moreGrid)} ${kwh} more from the grid, but the battery holds ${number(moreCharge)} ${kwh} more at the end of the day.`,
    )
    : "";

  byId("day-summary").innerHTML = `
    <h2>${tr("Итоги дня", "Daily summary")}</h2>
    <p class="hint">${tr("Прогноз на день", "Forecast for the day")}: ${tr("солнце", "solar")} ${number(total("solar_kw"))} ${kwh}, ${tr("нагрузка", "load")} ${number(total("load_kw"))} ${kwh}.</p>
    <table>
      <thead><tr><th></th><th>${tr("Основной расчёт", "Main calculation")}</th><th>${tr("Простое правило", "Simple rule")}</th></tr></thead>
      <tbody>${rows.map(([name, value]) => `<tr><th scope="row">${name}</th>${plans.map((plan) => `<td>${value(plan)}</td>`).join("")}</tr>`).join("")}</tbody>
    </table>
    ${note && `<p class="hint">${note}</p>`}`;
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

const powerText = (value) => (value < 0.05 ? "—" : number(value));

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
      <td>${powerText(row.grid_kw)}</td>
      <td>${powerText(row.unused_surplus_kw)}</td>
      <td class="text">${escapeHtml(reasonText(row.reason))}</td>
    </tr>`).join("");
}

function renderDecision() {
  const note = byId("decision-note");
  const isMain = arm === "main";
  document.querySelectorAll("[data-decision]").forEach((button) => { button.hidden = !isMain; });
  note.classList.toggle("error-text", isMain && Boolean(decisionError));
  if (!isMain) {
    note.textContent = tr("Простое правило показано для сравнения. Принять или отклонить можно основной расчёт.", "The simple rule is shown for comparison. You can accept or reject the main calculation.");
    return;
  }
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

// Forecast, meter and error of one quantity: solar or load.
function renderError() {
  const forecast = current.forecast;
  const column = (prefix) => forecast.hours.map((row) => row[`${prefix}${quantity}_kw`]);
  const known = (list) => list.every((value) => typeof value === "number");
  const sum = (list) => list.reduce((total, value) => total + value, 0);
  const values = column("");
  const yesterday = column("persistence_");
  const meter = column("meter_");
  const measured = known(meter);
  const isSolar = quantity === "solar";
  const color = isSolar ? COLORS.green : COLORS.blue;
  const kw = tr("кВт", "kW");
  const kwh = tr("кВт·ч", "kWh");

  byId("error-absent").hidden = measured;
  byId("error-summary").hidden = !measured;
  if (measured) {
    const error = forecast[`mae_main_${quantity}`];
    const mean = sum(meter) / meter.length;
    byId("error-summary").innerHTML = `<div class="split-values">${[
      [`${fixed(error)} ${kw}`, tr("Средняя ошибка", "Mean absolute error")],
      [mean > 0 ? `${number((error / mean) * 100)}%` : "—", tr("От среднего значения", "Of the mean value")],
      [`${number(sum(values))} ${kwh}`, `<i style="background:${color}"></i>${tr("Прогноз за сутки", "Forecast for the day")}`],
      [`${number(sum(meter))} ${kwh}`, `<i style="background:${COLORS.dark}"></i>${tr("Счётчик за сутки", "Meter for the day")}`],
    ].map(([value, name]) => `<p><strong>${value}</strong><span>${name}</span></p>`).join("")}</div>`;
  }

  const series = [{ name: tr("Прогноз", "Forecast"), color, values }];
  if (known(yesterday)) series.push({ name: tr("Как вчера", "Same as yesterday"), color: COLORS.orange, values: yesterday });
  if (measured) series.push({ name: tr("Счётчик", "Meter"), color: COLORS.dark, values: meter });
  const title = `${isSolar ? tr("Солнце", "Solar") : tr("Нагрузка", "Load")}: ${measured ? tr("прогноз и счётчик", "forecast and meter") : tr("прогноз", "forecast")}, ${kw}`;
  byId("forecast-chart").innerHTML = lineChart(title, series, niceMax(Math.max(...series.flatMap((item) => item.values))));

  const yesterdayError = forecast[`mae_persistence_${quantity}`];
  byId("forecast-method").textContent = [
    `${tr("Способ прогноза", "Forecast method")}: ${methodText(forecast.main_method)}.`,
    typeof yesterdayError === "number" ? `${tr("Средняя ошибка прогноза «как вчера»", "Mean absolute error of the same-as-yesterday forecast")}: ${fixed(yesterdayError)} ${kw}.` : "",
  ].join(" ").trim();

  const cell = (value) => (typeof value === "number" ? number(value) : "—");
  byId("error-body").innerHTML = forecast.hours.map((row, index) => `
    <tr>
      <th scope="row">${row.label}</th>
      <td>${cell(values[index])}</td>
      <td>${cell(yesterday[index])}</td>
      <td>${cell(meter[index])}</td>
      <td>${measured ? cell(Math.abs(values[index] - meter[index])) : "—"}</td>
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
    if (!current) return;
    renderPlan();
    renderDecision();
  });
});

document.querySelectorAll("[data-quantity]").forEach((button) => {
  button.addEventListener("click", () => {
    quantity = button.dataset.quantity;
    document.querySelectorAll("[data-quantity]").forEach((other) => {
      other.setAttribute("aria-pressed", String(other === button));
    });
    if (current) renderError();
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
