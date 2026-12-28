// Battery limits form. The page shows charge levels in percent, the API uses fractions from 0 to 1.

const LIMIT_FIELDS = [
  { name: "power_kw", label: ["Мощность", "Power"], percent: false },
  { name: "capacity_kwh", label: ["Ёмкость", "Capacity"], percent: false },
  { name: "soc_min", label: ["Мин. заряд", "Min. charge"], percent: true },
  { name: "soc_max", label: ["Макс. заряд", "Max. charge"], percent: true },
  { name: "soc_start", label: ["Нач. заряд", "Initial charge"], percent: true },
  { name: "daily_cycle_limit", label: ["Лимит циклов", "Cycle limit"], percent: false },
];

const limitInput = (name) => document.querySelector(`#limits-form [name="${name}"]`);
const round = (value) => Number(value.toFixed(6));

function limitProblems() {
  const problems = [];
  const values = {};
  const add = (name, text) => problems.push({ name, text });

  LIMIT_FIELDS.forEach(({ name, label, percent }) => {
    const input = limitInput(name);
    const value = input.valueAsNumber;
    const title = tr(...label);
    values[name] = value;
    if (Number.isNaN(value)) add(name, tr(`Введите число в поле «${title}».`, `Enter a number in “${title}”.`));
    else if (value < 0) add(name, tr(`«${title}» не может быть меньше нуля.`, `“${title}” cannot be below zero.`));
    else if (percent && value > 100) add(name, tr(`«${title}» не может быть больше 100%.`, `“${title}” cannot be above 100%.`));
  });
  if (values.capacity_kwh === 0) add("capacity_kwh", tr("«Ёмкость» должна быть больше нуля.", "“Capacity” must be above zero."));
  if (problems.length) return problems;

  if (values.soc_min > values.soc_max) {
    add("soc_min", tr("Минимальный заряд больше максимального.", "The minimum charge is above the maximum."));
  } else if (values.soc_start < values.soc_min || values.soc_start > values.soc_max) {
    const [low, high] = [number(values.soc_min), number(values.soc_max)];
    add("soc_start", tr(`Начальный заряд должен быть от ${low}% до ${high}%.`, `The initial charge must be from ${low}% to ${high}%.`));
  }
  return problems;
}

// Returns the limits for the API, or null when the form has an error.
function readLimits() {
  const problems = limitProblems();
  const invalid = new Set(problems.map((problem) => problem.name));
  LIMIT_FIELDS.forEach(({ name }) => {
    limitInput(name).setAttribute("aria-invalid", String(invalid.has(name)));
  });
  document.getElementById("limits-error").textContent = problems.map((problem) => problem.text).join(" ");
  if (problems.length) return null;

  return Object.fromEntries(LIMIT_FIELDS.map(({ name, percent }) => {
    const value = limitInput(name).valueAsNumber;
    return [name, percent ? round(value / 100) : value];
  }));
}

function fillLimits(limits) {
  LIMIT_FIELDS.forEach(({ name, percent }) => {
    if (typeof limits[name] === "number") limitInput(name).value = percent ? round(limits[name] * 100) : limits[name];
  });
  readLimits();
}

function limitsSummary(limits) {
  const percent = (value) => `${number(value * 100)}%`;
  const power = number(limits.power_kw);
  const capacity = number(limits.capacity_kwh);
  const range = `${percent(limits.soc_min)}–${percent(limits.soc_max)}`;
  const start = percent(limits.soc_start);
  const cycles = fixed(limits.daily_cycle_limit);
  return tr(
    `${power} кВт, ${capacity} кВт·ч, заряд ${range}, начальный ${start}, лимит циклов ${cycles}`,
    `${power} kW, ${capacity} kWh, charge ${range}, initial ${start}, cycle limit ${cycles}`,
  );
}
