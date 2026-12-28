// SVG charts without libraries.

const COLORS = { green: "#15803d", blue: "#2357d9", orange: "#b86e00", dark: "#111827", gray: "#8a94a6" };

function legend(items) {
  return `<div class="legend">${items.map((item) => `<span><i style="background:${item.color}"></i>${item.name}</span>`).join("")}</div>`;
}

// Rounds the top of the scale up to 1, 2 or 5 with zeros.
function niceMax(value) {
  const power = 10 ** Math.floor(Math.log10(Math.max(value, 1)));
  return [1, 2, 5, 10].map((step) => step * power).find((top) => top >= value);
}

function gridLines(max, width, pad, innerH) {
  return [0, 0.5, 1].map((part) => {
    const y = pad.top + innerH * (1 - part);
    return `<line x1="${pad.left}" x2="${width - pad.right}" y1="${y}" y2="${y}" stroke="#e5e7eb"/>
      <text x="${pad.left - 8}" y="${y + 4}" text-anchor="end">${number(max * part, 2)}</text>`;
  }).join("");
}

function barChart(title, categories, series, unit) {
  const width = categories.length === 1 ? 310 : 640;
  const height = 230;
  const pad = { left: 48, right: 12, top: 22, bottom: 32 };
  const max = niceMax(Math.max(...series.flatMap((item) => item.values)));
  const innerH = height - pad.top - pad.bottom;
  const groupW = (width - pad.left - pad.right) / categories.length;
  const barW = Math.min(56, groupW / (series.length + 1));
  const bars = series.map((item, position) => item.values.map((value, index) => {
    const barH = (value / max) * innerH;
    const x = pad.left + (index + 0.5) * groupW + (position - series.length / 2) * barW;
    const y = pad.top + innerH - barH;
    return `<rect x="${x + 2}" y="${y}" width="${barW - 4}" height="${barH}" fill="${item.color}" rx="3"><title>${item.name}: ${number(value, 2)} ${unit}</title></rect>
      <text x="${x + barW / 2}" y="${y - 6}" text-anchor="middle">${number(value, value < 10 ? 2 : 0)}</text>`;
  }).join("")).join("");
  const labels = categories.map((name, index) => (
    `<text x="${pad.left + (index + 0.5) * groupW}" y="${height - 10}" text-anchor="middle">${name}</text>`
  )).join("");
  return `<h2>${title}</h2>${legend(series)}<svg viewBox="0 0 ${width} ${height}" role="img" aria-label="${title}">${gridLines(max, width, pad, innerH)}${bars}${labels}</svg>`;
}

function lineChart(title, series, max) {
  const width = 860;
  const height = 230;
  const pad = { left: 48, right: 12, top: 12, bottom: 28 };
  const innerW = width - pad.left - pad.right;
  const innerH = height - pad.top - pad.bottom;
  const count = series[0].values.length;
  const x = (index) => pad.left + (index / Math.max(1, count - 1)) * innerW;
  const y = (value) => pad.top + innerH * (1 - value / max);
  const lines = series.map((item) => (
    `<polyline fill="none" stroke="${item.color}" stroke-width="2" stroke-linejoin="round" points="${item.values.map((value, index) => `${x(index).toFixed(1)},${y(value).toFixed(1)}`).join(" ")}"/>`
  )).join("");
  const hours = [];
  for (let hour = 0; hour < count; hour += 3) {
    hours.push(`<text x="${x(hour)}" y="${height - 8}" text-anchor="${hour === 0 ? "start" : "middle"}">${String(hour).padStart(2, "0")}:00</text>`);
  }
  return `<h2>${title}</h2>${legend(series)}<svg viewBox="0 0 ${width} ${height}" role="img" aria-label="${title}">${gridLines(max, width, pad, innerH)}${lines}${hours.join("")}</svg>`;
}

// One bar split into parts, for example where the solar energy goes.
function splitBar(parts, total, label) {
  const pieces = parts
    .filter((part) => part.value > 0)
    .map((part) => `<i style="flex-grow:${part.value / total};background:${part.color}" title="${part.name}: ${part.text}"></i>`);
  return `<div class="split-bar" role="img" aria-label="${label}">${pieces.join("")}</div>`;
}

// Hourly lines or bars from min to max. Every hour has a tooltip with its values.
function hourChart(title, series, { min = 0, max, unit, hours, bars = false, marks = [] }) {
  const width = 1120;
  const height = bars ? 120 : 190;
  const pad = { left: 52, right: 12, top: 14, bottom: 26 };
  const innerH = height - pad.top - pad.bottom;
  const step = (width - pad.left - pad.right) / hours.length;
  const x = (index) => pad.left + (index + 0.5) * step;
  const y = (value) => pad.top + innerH * (1 - (value - min) / (max - min));

  const grid = [min, (min + max) / 2, max].map((value) => `
    <line x1="${pad.left}" x2="${width - pad.right}" y1="${y(value)}" y2="${y(value)}" stroke="#e5e7eb"/>
    <text x="${pad.left - 8}" y="${y(value) + 4}" text-anchor="end">${min < 0 && value > 0 ? "+" : ""}${number(value)}</text>`);

  const shapes = series.map((item) => {
    if (bars) {
      return item.values.map((value, index) => (value === 0 ? "" : `
        <rect x="${x(index) - step * 0.3}" y="${Math.min(y(value), y(0))}" width="${step * 0.6}" height="${Math.abs(y(value) - y(0))}" fill="${item.color}" rx="2"/>`)).join("");
    }
    const points = item.values.map((value, index) => `${x(index).toFixed(1)},${y(value).toFixed(1)}`).join(" ");
    const area = item.area ? `<polygon points="${x(0)},${y(0)} ${points} ${x(hours.length - 1)},${y(0)}" fill="${item.color}" opacity="0.18"/>` : "";
    return `${area}<polyline points="${points}" fill="none" stroke="${item.color}" stroke-width="2" stroke-linejoin="round"/>`;
  });

  const markLines = marks.map((mark) => `
    <line x1="${pad.left}" x2="${width - pad.right}" y1="${y(mark.value)}" y2="${y(mark.value)}" stroke="#5b6472" stroke-dasharray="5 4"/>
    <text x="${pad.left + 6}" y="${y(mark.value) + (mark.below ? 14 : -5)}">${mark.name}</text>`);

  const labels = hours.map((hour, index) => (index % 3 ? "" : `<text x="${x(index)}" y="${height - 6}" text-anchor="middle">${hour.slice(0, 5)}</text>`));

  const tooltips = hours.map((hour, index) => {
    const lines = series
      .filter((item) => !bars || item.values[index] !== 0)
      .map((item) => `${item.name}: ${number(item.values[index])} ${unit}`);
    return `<rect class="hour" x="${x(index) - step / 2}" y="${pad.top}" width="${step}" height="${innerH}"><title>${[hour, ...lines].join("\n")}</title></rect>`;
  });

  return `<h3>${title}</h3>${legend(series)}<svg viewBox="0 0 ${width} ${height}" role="img" aria-label="${title}">${[...grid, ...shapes, ...markLines, ...labels, ...tooltips].join("")}</svg>`;
}
