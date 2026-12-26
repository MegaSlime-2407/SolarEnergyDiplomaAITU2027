// SVG charts without libraries.

const COLORS = { green: "#15803d", blue: "#2357d9", orange: "#b86e00", dark: "#111827" };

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
