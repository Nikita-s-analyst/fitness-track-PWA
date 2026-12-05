// Простые SVG-графики без библиотек.
const fmt = n => (Math.round(n * 10) / 10).toString().replace(".", ",");

// Мини-график (спарклайн) для списка
export function sparkline(points, { w = 120, h = 40 } = {}) {
  if (points.length < 2) return `<svg class="spark" viewBox="0 0 ${w} ${h}"><line x1="0" y1="${h / 2}" x2="${w}" y2="${h / 2}" class="spark-empty"/></svg>`;
  const vs = points.map(p => p.v), min = Math.min(...vs), max = Math.max(...vs), span = max - min || 1;
  const pad = 4;
  const xy = points.map((p, i) => [pad + (i / (points.length - 1)) * (w - pad * 2), h - pad - ((p.v - min) / span) * (h - pad * 2)]);
  const d = xy.map(([x, y], i) => (i ? "L" : "M") + x.toFixed(1) + " " + y.toFixed(1)).join(" ");
  const area = d + ` L${xy[xy.length - 1][0].toFixed(1)} ${h} L${xy[0][0].toFixed(1)} ${h} Z`;
  const [lx, ly] = xy[xy.length - 1];
  const up = vs[vs.length - 1] >= vs[0];
  return `<svg class="spark ${up ? "up" : "down"}" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none">
    <path d="${area}" class="spark-area"/><path d="${d}" class="spark-line" pathLength="1"/><circle cx="${lx}" cy="${ly}" r="3" class="spark-dot"/></svg>`;
}

// Большой график с осями и точками
export function lineChart(points, { unit = "", w = 340, h = 220 } = {}) {
  if (!points.length) return `<div class="empty">Пока нет данных</div>`;
  const vs = points.map(p => p.v);
  let min = Math.min(...vs), max = Math.max(...vs);
  if (min === max) { min -= 1; max += 1; }
  const padV = (max - min) * 0.15; min -= padV; max += padV;
  const L = 36, R = 10, T = 12, B = 26, iw = w - L - R, ih = h - T - B;
  const X = i => L + (points.length === 1 ? iw / 2 : (i / (points.length - 1)) * iw);
  const Y = v => T + ih - ((v - min) / (max - min)) * ih;
  const ticks = 4, grid = [];
  for (let k = 0; k <= ticks; k++) {
    const v = min + (k / ticks) * (max - min), y = Y(v);
    grid.push(`<line x1="${L}" x2="${w - R}" y1="${y}" y2="${y}" class="grid"/><text x="${L - 6}" y="${y + 4}" class="axis" text-anchor="end">${max - min < 10 ? fmt(v) : Math.round(v)}</text>`);
  }
  const d = points.map((p, i) => (i ? "L" : "M") + X(i).toFixed(1) + " " + Y(p.v).toFixed(1)).join(" ");
  const area = d + ` L${X(points.length - 1)} ${T + ih} L${X(0)} ${T + ih} Z`;
  const step = Math.max(1, Math.ceil(points.length / 5));
  const n = points.length - 1;
  const labels = points.map((p, i) => ((i % step === 0 && (n - i >= step || i === 0)) || i === n)
    ? `<text x="${X(i)}" y="${h - 6}" class="axis" text-anchor="${i === n && n ? "end" : i === 0 && n ? "start" : "middle"}">${new Date(p.t).toLocaleDateString("ru-RU", { day: "numeric", month: "short" }).replace(".", "")}</text>` : "").join("");
  const dots = points.map((p, i) => `<circle cx="${X(i)}" cy="${Y(p.v)}" r="4" class="dot" data-pt="${i}" style="animation-delay:${200 + i * 700 / Math.max(1, points.length - 1)}ms"/>`).join("");
  return `<svg class="chart" viewBox="0 0 ${w} ${h}">
    <defs><linearGradient id="cg" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="var(--accent)" stop-opacity=".35"/><stop offset="1" stop-color="var(--accent)" stop-opacity="0"/></linearGradient></defs>
    ${grid.join("")}<path d="${area}" fill="url(#cg)" stroke="none" class="area"/><path d="${d}" class="line" pathLength="1"/>${dots}${labels}
    <text x="${L}" y="${T - 2}" class="axis" text-anchor="start">${unit}</text></svg>`;
}
export { fmt };
