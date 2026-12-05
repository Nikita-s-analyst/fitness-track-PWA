import * as D from "./db.js";
import { seedIfEmpty, seedDemo } from "./seed.js";
import { sparkline, lineChart, fmt } from "./charts.js";
import { Idiomorph } from "../vendor/idiomorph.mjs";

const APP_VERSION = "0.2.1";
const REDUCED = matchMedia("(prefers-reduced-motion: reduce)").matches;

/* ================= утилиты ================= */
const $ = s => document.querySelector(s);
const esc = s => String(s ?? "").replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const num = v => { if (v == null || v === "") return null; const n = parseFloat(String(v).replace(",", ".")); return isFinite(n) ? n : null; };
const dshort = t => new Date(t).toLocaleDateString("ru-RU", { day: "numeric", month: "short" }).replace(".", "");
const dlong = t => new Date(t).toLocaleDateString("ru-RU", { weekday: "short", day: "numeric", month: "long" });
const kg = n => n >= 1000 ? fmt(n / 1000) + " т" : Math.round(n) + " кг";
const dur = ms => { const s = Math.max(0, Math.floor(ms / 1000)), h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), ss = s % 60;
  return (h ? h + ":" + String(m).padStart(2, "0") : m) + ":" + String(ss).padStart(2, "0"); };
const plural = (n, a, b, c) => { const m10 = n % 10, m100 = n % 100; return m10 === 1 && m100 !== 11 ? a : m10 >= 2 && m10 <= 4 && (m100 < 10 || m100 >= 20) ? b : c; };
const ls = { get: (k, d) => { try { const v = localStorage.getItem(k); return v == null ? d : JSON.parse(v); } catch { return d; } },
             set: (k, v) => { try { localStorage.setItem(k, JSON.stringify(v)); } catch {} } };
const setTxt = (s, ex) => ex && ex.kind === "reps" ? `${s.reps}` : `${fmt(s.weight || 0)} × ${s.reps}`;

const ICON = {
  dumbbell: `<svg viewBox="0 0 24 24"><path d="M6 7v10M18 7v10M3 10v4M21 10v4M6 12h12"/></svg>`,
  chart: `<svg viewBox="0 0 24 24"><path d="M3 20h18M5 16l5-5 4 3 6-7"/></svg>`,
  gear: `<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 0 0 .3 1.8l.1.1a2 2 0 1 1-2.8 2.8l-.1-.1a1.7 1.7 0 0 0-1.8-.3 1.7 1.7 0 0 0-1 1.5V21a2 2 0 1 1-4 0v-.1a1.7 1.7 0 0 0-1.1-1.5 1.7 1.7 0 0 0-1.8.3l-.1.1a2 2 0 1 1-2.8-2.8l.1-.1a1.7 1.7 0 0 0 .3-1.8 1.7 1.7 0 0 0-1.5-1H3a2 2 0 1 1 0-4h.1a1.7 1.7 0 0 0 1.5-1.1 1.7 1.7 0 0 0-.3-1.8l-.1-.1a2 2 0 1 1 2.8-2.8l.1.1a1.7 1.7 0 0 0 1.8.3H9a1.7 1.7 0 0 0 1-1.5V3a2 2 0 1 1 4 0v.1a1.7 1.7 0 0 0 1 1.5 1.7 1.7 0 0 0 1.8-.3l.1-.1a2 2 0 1 1 2.8 2.8l-.1.1a1.7 1.7 0 0 0-.3 1.8V9a1.7 1.7 0 0 0 1.5 1H21a2 2 0 1 1 0 4h-.1a1.7 1.7 0 0 0-1.5 1z"/></svg>`,
  back: `<svg viewBox="0 0 24 24"><path d="M15 18l-6-6 6-6"/></svg>`,
  down: `<svg viewBox="0 0 24 24"><path d="M6 9l6 6 6-6"/></svg>`,
  up: `<svg viewBox="0 0 24 24"><path d="M18 15l-6-6-6 6"/></svg>`,
  check: `<svg viewBox="0 0 24 24"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg>`,
  x: `<svg viewBox="0 0 24 24"><path d="M6 6l12 12M18 6L6 18"/></svg>`,
  plus: `<svg viewBox="0 0 24 24"><path d="M12 5v14M5 12h14"/></svg>`,
  play: `<svg viewBox="0 0 24 24"><path d="M8 5.5v13l10.5-6.5z" class="fill"/></svg>`,
  dots: `<svg viewBox="0 0 24 24"><circle cx="5" cy="12" r="1.6" class="fill"/><circle cx="12" cy="12" r="1.6" class="fill"/><circle cx="19" cy="12" r="1.6" class="fill"/></svg>`,
  chev: `<svg viewBox="0 0 24 24"><path d="M9 6l6 6-6 6"/></svg>`,
  trash: `<svg viewBox="0 0 24 24"><path d="M4 7h16M10 11v6M14 11v6M6 7l1 13h10l1-13M9 7V4h6v3"/></svg>`
};

/* ================= состояние ================= */
const S = {
  tab: "workouts",
  stacks: { workouts: [{ s: "home" }], charts: [{ s: "charts" }], settings: [{ s: "settings" }] },
  workoutOpen: false,
  activeWid: null,
  metric: ls.get("metric", "e1rm"),
  anim: null
};
const top = () => S.stacks[S.tab][S.stacks[S.tab].length - 1];
function push(screen) { S.stacks[S.tab].push(screen); S.anim = "push"; return render(); }
function pop() { if (S.stacks[S.tab].length > 1) { S.stacks[S.tab].pop(); S.anim = "pop"; render(); } }
function resetTab(tab) { S.stacks[tab] = S.stacks[tab].slice(0, 1); }

/* ================= рендер ================= */
// Ключ экрана: если он не изменился — обновляем DOM точечно (morph), иначе — переход между экранами.
const screenKey = () => S.workoutOpen ? "workout" : S.tab + ":" + S.stacks[S.tab].length + ":" + top().s;
let lastKey = null, renderSeq = 0;
async function render() {
  const seq = ++renderSeq;
  const active = await D.getActiveWorkout();
  S.activeWid = active ? active.id : null;
  if (!active) S.workoutOpen = false;
  let html;
  if (S.workoutOpen) html = await viewWorkout(S.activeWid);
  else {
    const t = top();
    html = await ({ home: viewHome, tplEdit: viewTplEdit, summary: viewSummary, charts: viewCharts, chartEx: viewChartEx, settings: viewSettings }[t.s])(t, active);
  }
  if (seq !== renderSeq) return; // устаревший рендер
  const el = $("#screen"), key = screenKey(), dir = S.anim;
  S.anim = null;
  if (key === lastKey && !dir) {
    Idiomorph.morph(el, html, { morphStyle: "innerHTML", ignoreActiveValue: true });
    updateTabbar(); tick(); afterRender(false);
    return;
  }
  lastKey = key;
  const swap = () => {
    el.innerHTML = html;
    el.classList.toggle("enter", dir === "tab" || !dir);
    if (dir !== "pop") scrollTo(0, 0);
    updateTabbar(); tick(); afterRender(true);
  };
  if (document.startViewTransition && !REDUCED && dir) {
    document.documentElement.dataset.dir = dir;
    const vt = document.startViewTransition(swap);
    // тап во время анимации — сразу завершаем её, чтобы интерфейс не «съедал» касания
    const skip = () => vt.skipTransition();
    addEventListener("pointerdown", skip, { once: true, capture: true });
    vt.finished.finally(() => removeEventListener("pointerdown", skip, { capture: true }));
    vt.finished.catch(() => {}).then(() => { if (document.documentElement.dataset.dir === dir) delete document.documentElement.dataset.dir; });
    // не ждём конца анимации: следующий шаг (например, шторка) может начаться поверх неё
    try { await vt.updateCallbackDone; } catch {}
  } else swap();
}
// Анимации, которые запускаются после появления экрана
function afterRender(fresh) {
  document.querySelectorAll("[data-count]:not([data-counted])").forEach(countUp);
  if (fresh && document.querySelector("[data-confetti]")) setTimeout(confetti, 350);
}
function countUp(el) {
  el.dataset.counted = 1;
  const to = +el.dataset.count, suffix = el.dataset.suffix || "", t0 = performance.now(), d = 900;
  if (REDUCED) { el.textContent = fmt(to) + suffix; return; }
  const step = now => {
    const k = Math.min(1, (now - t0) / d), e = 1 - Math.pow(1 - k, 4);
    el.textContent = (to >= 100 ? Math.round(to * e) : fmt(to * e)) + suffix;
    if (k < 1) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}
const TABS = [["workouts", "Тренировки", ICON.dumbbell], ["charts", "Прогресс", ICON.chart], ["settings", "Ещё", ICON.gear]];
function initTabbar() {
  $("#tabbar").innerHTML = `<i class="pill"></i>` + TABS.map(([k, l, ic]) => `<button data-tab="${k}">${ic}<span>${l}</span></button>`).join("");
}
function updateTabbar() {
  const tb = $("#tabbar"), i = TABS.findIndex(t => t[0] === S.tab);
  tb.classList.toggle("hidden", S.workoutOpen);
  if (+tb.style.getPropertyValue("--i") !== i && tb.style.getPropertyValue("--i") !== "") {
    const pill = tb.querySelector(".pill"); pill.classList.remove("stretch"); void pill.offsetWidth; pill.classList.add("stretch");
  }
  tb.style.setProperty("--i", i);
  tb.querySelectorAll("button").forEach((b, k) => b.classList.toggle("on", k === i));
}
function header(title, { back, right = "", large = true } = {}) {
  return `<header class="hdr glass ${large ? "" : "compact"}">
    <div class="hdr-row">${back ? `<button class="hbtn" data-act="back">${ICON.back}<span>${esc(back)}</span></button>` : "<span></span>"}
    ${large ? "" : `<div class="hdr-title">${esc(title)}</div>`}<div class="hdr-right">${right}</div></div>
    ${large ? `<h1>${esc(title)}</h1>` : ""}</header>`;
}

/* ---------- Тренировки: главный ---------- */
async function viewHome(_, active) {
  const tpls = await D.getTemplates();
  const exMap = await D.exerciseMap();
  let h = header("Тренировки");
  h += `<main class="content">`;
  if (active) {
    h += `<button class="active-banner glass card-glass" data-act="open-workout">
      <div><div class="eyebrow">Идёт тренировка</div><div class="ab-title">${esc(active.name)}</div></div>
      <div class="ab-time" data-timer="${active.startedAt}">0:00</div></button>`;
  }
  h += `<div class="section-title">Шаблоны</div>`;
  if (!tpls.length) h += `<div class="card empty">Шаблонов пока нет</div>`;
  for (const t of tpls) {
    const names = t.exercises.map(x => exMap.get(x.exerciseId)?.name || "?");
    h += `<div class="card tpl" id="tpl-${t.id}">
      <div class="tpl-head"><div><div class="tpl-name">${esc(t.name)}</div>
        <div class="sub">${t.exercises.length} ${plural(t.exercises.length, "упражнение", "упражнения", "упражнений")}${t.lastAt ? " · последняя " + dshort(t.lastAt) : ""}</div></div>
        <button class="icon-btn" data-act="tpl-edit" data-id="${t.id}" aria-label="Изменить">${ICON.dots}</button></div>
      <div class="tpl-ex">${names.map(n => `<span>${esc(n)}</span>`).join("")}</div>
      <button class="btn primary" data-act="start" data-id="${t.id}" ${active ? "disabled" : ""}>${ICON.play}Начать</button></div>`;
  }
  h += `<div class="row2"><button class="btn glass-btn" data-act="tpl-new">${ICON.plus}Новый шаблон</button>
    <button class="btn glass-btn" data-act="start-free" ${active ? "disabled" : ""}>Пустая тренировка</button></div>`;
  h += `</main>`;
  return h;
}

/* ---------- редактор шаблона ---------- */
async function viewTplEdit(t) {
  const d = t.draft, exMap = await D.exerciseMap();
  let h = header(d.id ? "Шаблон" : "Новый шаблон", { back: "Отмена", large: false, right: `<button class="hbtn strong" data-act="tpl-save">Сохранить</button>` });
  h += `<main class="content">
    <label class="field card"><span class="lbl">Название</span><input id="tpl-name" value="${esc(d.name)}" placeholder="Например: Верх А" autocomplete="off"></label>
    <div class="section-title">Упражнения</div>`;
  if (!d.exercises.length) h += `<div class="card empty">Добавь упражнения</div>`;
  d.exercises.forEach((x, i) => {
    const ex = exMap.get(x.exerciseId);
    h += `<div class="card te" id="te-${x.exerciseId}">
      <div class="te-head"><div class="te-name">${esc(ex?.name || "?")}<div class="sub">${esc(ex?.group || "")}${ex?.kind === "reps" ? " · свой вес" : ""}</div></div>
        <div class="te-act"><button class="icon-btn sm" data-act="te-up" data-i="${i}" ${i ? "" : "disabled"}>${ICON.up}</button>
        <button class="icon-btn sm" data-act="te-down" data-i="${i}" ${i < d.exercises.length - 1 ? "" : "disabled"}>${ICON.down}</button>
        <button class="icon-btn sm danger" data-act="te-rm" data-i="${i}">${ICON.x}</button></div></div>
      <div class="te-grid">
        <label><span class="lbl">Подходы</span><input inputmode="numeric" data-te="${i}.sets" value="${x.sets}"></label>
        <label><span class="lbl">Повт. от</span><input inputmode="numeric" data-te="${i}.repMin" value="${x.repMin}"></label>
        <label><span class="lbl">Повт. до</span><input inputmode="numeric" data-te="${i}.repMax" value="${x.repMax}"></label>
      </div></div>`;
  });
  h += `<button class="btn glass-btn wide" data-act="pick" data-mode="tpl">${ICON.plus}Добавить упражнение</button>`;
  if (d.id) h += `<button class="btn danger-btn wide" data-act="tpl-delete">Удалить шаблон</button>`;
  h += `</main>`;
  return h;
}

/* ---------- экран тренировки ---------- */
async function viewWorkout(wid) {
  const v = await D.getWorkoutView(wid);
  if (!v) return "";
  const { workout: w, items } = v;
  const total = items.reduce((a, it) => a + it.sets.length, 0), done = items.reduce((a, it) => a + it.sets.filter(D.isDone).length, 0);
  let h = `<header class="hdr glass compact wk-hdr">
    <div class="hdr-row"><button class="hbtn" data-act="close-workout">${ICON.down}<span>Свернуть</span></button>
    <div class="hdr-title"><div class="wk-time" data-timer="${w.startedAt}">0:00</div></div>
    <div class="hdr-right"><button class="hbtn strong" data-act="finish">Завершить</button></div></div>
    <div class="wk-name">${esc(w.name)}</div>
    <div class="progress"><i style="width:${total ? Math.round(done / total * 100) : 0}%"></i></div></header>
  <main class="content">`;
  for (const it of items) {
    const ex = it.exercise, reps = ex.kind === "reps";
    const prev = it.prev ? it.prev.sets : [];
    h += `<section class="card ex" id="we-${it.id}" data-we="${it.id}">
      <div class="ex-head"><div><div class="ex-name">${esc(ex.name)}</div>
        <div class="sub">${it.sets.length} × ${it.repMin}–${it.repMax}${it.prev ? " · прошлый раз " + dshort(it.prev.workout.startedAt) : " · впервые"}</div></div>
        <button class="icon-btn" data-act="ex-menu" data-we="${it.id}" aria-label="Действия">${ICON.dots}</button></div>
      <div class="sets ${reps ? "no-w" : ""}">
        <div class="set-h"><span>#</span><span>Прошлый</span>${reps ? "" : "<span>кг</span>"}<span>Повт.</span><span></span></div>`;
    it.sets.forEach((s, i) => {
      const p = prev[i] || null;
      const phW = p && p.weight != null ? fmt(p.weight) : (reps ? "" : "кг");
      const phR = p ? p.reps : it.repMax;
      h += `<div class="set ${s.done ? "done" : ""}" id="set-${s.id}" data-set="${s.id}">
        <span class="n">${i + 1}</span>
        <button class="prev ${p ? "has" : ""}" data-act="use-prev" data-set="${s.id}" ${p ? "" : "disabled"}>${p ? esc(setTxt(p, ex)) : "—"}</button>
        ${reps ? "" : `<input inputmode="decimal" data-f="weight" data-set="${s.id}" value="${s.weight ?? ""}" placeholder="${phW}" data-ph="${p && p.weight != null ? p.weight : ""}">`}
        <input inputmode="numeric" data-f="reps" data-set="${s.id}" value="${s.reps ?? ""}" placeholder="${phR}" data-ph="${phR}">
        <button class="ok" data-act="toggle-set" data-set="${s.id}" aria-label="Подход выполнен">${ICON.check}</button>
      </div>`;
    });
    h += `</div><div class="ex-foot"><button class="btn small glass-btn" data-act="add-set" data-ex="${it.exerciseId}">${ICON.plus}Подход</button>
      ${it.sets.length ? `<button class="btn small ghost" data-act="del-last-set" data-set="${it.sets[it.sets.length - 1].id}">Убрать последний</button>` : ""}</div></section>`;
  }
  h += `<button class="btn glass-btn wide" data-act="pick" data-mode="workout">${ICON.plus}Добавить упражнение</button>
    <button class="btn danger-btn wide" data-act="cancel-workout">Отменить тренировку</button></main>`;
  return h;
}

/* ---------- итог ---------- */
async function viewSummary(t) {
  const s = await D.workoutSummary(t.wid);
  const w = s.workout;
  let h = header("Готово 💪");
  h += `<main class="content"><div class="card">
    <div class="tpl-name">${esc(w.name)}</div><div class="sub">${dlong(w.startedAt)}</div>
    <div class="stats">
      <div><b>${dur(w.finishedAt - w.startedAt)}</b><span>время</span></div>
      <div><b data-count="${s.setCount}">0</b><span>${plural(s.setCount, "подход", "подхода", "подходов")}</span></div>
      <div><b data-count="${s.tonnage >= 1000 ? Math.round(s.tonnage / 100) / 10 : Math.round(s.tonnage)}" data-suffix="${s.tonnage >= 1000 ? " т" : " кг"}">0</b><span>тоннаж</span></div></div></div>`;
  if (s.prs.length) h += `<div class="card pr" data-confetti><div class="eyebrow">Личные рекорды</div>${s.prs.map(n => `<div class="pr-row">⭐ ${esc(n)}</div>`).join("")}</div>`;
  h += `<button class="btn primary wide" data-act="summary-done">Готово</button></main>`;
  return h;
}

/* ---------- графики ---------- */
const metricSeg = () => `<div class="seg glass"><button class="${S.metric === "e1rm" ? "on" : ""}" data-act="metric" data-v="e1rm">Расч. 1ПМ</button><button class="${S.metric === "weight" ? "on" : ""}" data-act="metric" data-v="weight">Вес</button></div>`;
async function viewCharts() {
  const tpls = await D.getTemplates(), exMap = await D.exerciseMap();
  let h = header("Прогресс");
  h += `<main class="content">${metricSeg()}
    <div class="hint">${S.metric === "e1rm" ? "Лучший подход каждой тренировки по формуле Эпли: вес × (1 + повторы/30). Учитывает и вес, и повторы — это оценка, не реальный максимум." : "Самый тяжёлый подход каждой тренировки."}</div>`;
  let any = false;
  for (const t of tpls) {
    if (!t.count) continue;
    any = true;
    h += `<div class="card chart-card"><div class="tpl-head"><div><div class="tpl-name">${esc(t.name)}</div>
      <div class="sub">${t.count} ${plural(t.count, "тренировка", "тренировки", "тренировок")}</div></div></div>`;
    for (const x of t.exercises) {
      const ex = exMap.get(x.exerciseId); if (!ex) continue;
      const pts = await D.seriesFor(t.id, x.exerciseId, S.metric, ex.kind);
      if (!pts.length) continue;
      const last = pts[pts.length - 1].v, first = pts[0].v, delta = last - first;
      const unit = ex.kind === "reps" ? "повт." : "кг";
      h += `<button class="cx-row" id="cx-${t.id}-${x.exerciseId}" data-act="chart-ex" data-t="${t.id}" data-ex="${x.exerciseId}">
        <div class="cx-info"><div class="cx-name">${esc(ex.name)}</div>
          <div class="cx-val"><b>${fmt(last)}</b> ${unit} <span class="${delta > 0 ? "pos" : delta < 0 ? "neg" : ""}">${pts.length > 1 ? (delta > 0 ? "+" : "") + fmt(delta) : ""}</span></div></div>
        ${sparkline(pts)}<span class="chev">${ICON.chev}</span></button>`;
    }
    h += `</div>`;
  }
  if (!any) h += `<div class="card empty">Графики появятся после первой завершённой тренировки по шаблону</div>`;
  h += `</main>`;
  return h;
}
async function viewChartEx(t) {
  const [tpl, ex] = await Promise.all([D.db.templates.get(t.t), D.db.exercises.get(t.ex)]);
  const pts = await D.seriesFor(t.t, t.ex, S.metric, ex.kind);
  const unit = ex.kind === "reps" ? "повт." : "кг";
  const best = pts.length ? Math.max(...pts.map(p => p.v)) : 0, last = pts.length ? pts[pts.length - 1].v : 0;
  let h = header(ex.name, { back: "Назад", large: false });
  h += `<main class="content"><div class="sub center">${esc(tpl?.name || "")}</div>
    ${ex.kind === "reps" ? "" : metricSeg()}
    <div class="card"><div class="stats">
      <div><b>${fmt(last)}</b><span>последний, ${unit}</span></div>
      <div><b>${fmt(best)}</b><span>лучший, ${unit}</span></div>
      <div><b class="${last - (pts[0]?.v || 0) >= 0 ? "pos" : "neg"}">${pts.length > 1 ? (last - pts[0].v > 0 ? "+" : "") + fmt(last - pts[0].v) : "—"}</b><span>с начала</span></div></div>
      <div class="chart-wrap">${lineChart(pts, { unit })}</div></div>
    <div class="section-title">История</div><div class="card list">`;
  for (const p of [...pts].reverse()) {
    h += `<div class="hist-row"><div><div class="hist-date">${dlong(p.t)}</div>
      <div class="sub">${p.all.map(s => setTxt(s, ex)).join(" · ")}</div></div><div class="hist-v">${fmt(p.v)}</div></div>`;
  }
  h += `</div></main>`;
  return h;
}

/* ---------- настройки ---------- */
async function viewSettings() {
  const demo = await D.hasDemo();
  const counts = await Promise.all([D.db.workouts.filter(w => !!w.finishedAt).count(), D.db.sets.count()]);
  const standalone = matchMedia("(display-mode: standalone)").matches || navigator.standalone;
  let persisted = null; try { persisted = await navigator.storage?.persisted?.(); } catch {}
  let h = header("Ещё");
  h += `<main class="content">`;
  if (!standalone) h += `<div class="card hint-card"><div class="eyebrow">Установка</div>
    Открой в Safari → «Поделиться» → «На экран „Домой“». Так приложение работает во весь экран, без интернета, и iOS не будет чистить его данные.</div>`;
  h += `<div class="section-title">Данные</div><div class="card list">
    <div class="li"><span>Тренировок</span><b>${counts[0]}</b></div>
    <div class="li"><span>Подходов</span><b>${counts[1]}</b></div>
    <div class="li"><span>Защита от очистки</span><b>${persisted ? "включена" : persisted === false ? "нет" : "—"}</b></div></div>
    <button class="btn glass-btn wide" data-act="export">Экспорт в JSON</button>
    <label class="btn glass-btn wide file-btn">Импорт из JSON<input type="file" accept="application/json,.json" id="import-file"></label>
    <div class="hint">Экспорт сохраняет все таблицы в один файл. Импорт полностью заменяет текущие данные.</div>
    <div class="section-title">Демо-данные</div>
    ${demo ? `<button class="btn danger-btn wide" data-act="demo-del">Удалить демо-тренировки</button><div class="hint">Демо-история нужна, чтобы посмотреть графики. Твои тренировки не затронет.</div>`
           : `<button class="btn glass-btn wide" data-act="demo-add">Загрузить демо-тренировки</button>`}
    <div class="section-title">Внешний вид</div>
    <div class="card list"><label class="li"><span>Размытие на карточках</span><input type="checkbox" class="switch" id="blur-cards" ${document.body.classList.contains("blur-cards") ? "checked" : ""}></label></div>
    <div class="hint">Стеклянное размытие на всех карточках красиво, но может подтормаживать при прокрутке. Если лагает — выключи.</div>
    <div class="foot">Версия ${APP_VERSION}</div></main>`;
  return h;
}

/* ================= шторки ================= */
let sheetResolve = null;
function openSheet(html) { $("#sheet").innerHTML = html; $("#sheet-bg").classList.add("on"); }
function closeSheet(val) {
  const sh = $("#sheet"); sh.style.transition = ""; sh.style.transform = "";
  $("#sheet-bg").classList.remove("on"); setTimeout(() => sh.classList.remove("tall"), 300);
  const r = sheetResolve; sheetResolve = null; r && r(val);
}
// Смахивание шторки вниз
(() => {
  let y0 = null, dy = 0, t0 = 0;
  const sh = () => $("#sheet");
  document.addEventListener("pointerdown", e => {
    const s = e.target.closest("#sheet");
    if (!s || s.scrollTop > 0 || e.target.closest("input, .chips, .pk-list")) return;
    y0 = e.clientY; dy = 0; t0 = performance.now(); s.style.transition = "none";
  });
  document.addEventListener("pointermove", e => {
    if (y0 == null) return;
    dy = Math.max(0, e.clientY - y0);
    sh().style.transform = `translateY(${dy < 0 ? 0 : dy}px)`;
    $("#sheet-bg").style.setProperty("--dim", Math.max(0, 1 - dy / 400));
  });
  const end = () => {
    if (y0 == null) return;
    const v = dy / Math.max(1, performance.now() - t0);
    y0 = null; sh().style.transition = ""; $("#sheet-bg").style.removeProperty("--dim");
    if (dy > 110 || (v > 0.6 && dy > 30)) closeSheet(null); else sh().style.transform = "";
  };
  document.addEventListener("pointerup", end); document.addEventListener("pointercancel", end);
})();
function confirmSheet(text, ok = "Да", danger = false) {
  return new Promise(res => {
    sheetResolve = res;
    openSheet(`<div class="sheet-text">${text}</div>
      <button class="btn ${danger ? "danger-solid" : "primary"} wide" data-act="sheet-ok">${esc(ok)}</button>
      <button class="btn glass-btn wide" data-act="sheet-cancel">Отмена</button>`);
  });
}
function menuSheet(title, items) {
  return new Promise(res => {
    sheetResolve = res;
    openSheet(`<div class="sheet-title">${esc(title)}</div>${items.map(([k, l, cls]) => `<button class="btn ${cls || "glass-btn"} wide" data-act="sheet-pick" data-v="${k}">${l}</button>`).join("")}
      <button class="btn ghost wide" data-act="sheet-cancel">Отмена</button>`);
  });
}
const PK = { q: "", group: "Все", mode: null };
async function openPicker(mode) {
  PK.q = ""; PK.group = "Все"; PK.mode = mode;
  sheetResolve = null;
  openSheet(`<div class="sheet-title">Упражнение</div><input id="pk-q" placeholder="Поиск или новое название" autocomplete="off"><div id="pk-body"></div>`);
  $("#sheet").classList.add("tall");
  await renderPicker();
}
async function renderPicker() {
  const all = await D.allExercises();
  const groups = ["Все", ...new Set(all.map(e => e.group))];
  const q = PK.q.trim().toLowerCase();
  const list = all.filter(e => (PK.group === "Все" || e.group === PK.group) && (!q || e.name.toLowerCase().includes(q)));
  const exact = all.some(e => e.name.toLowerCase() === q);
  $("#pk-body").innerHTML = `<div class="chips">${groups.map(g => `<button class="${g === PK.group ? "on" : ""}" data-act="pk-group" data-v="${esc(g)}">${esc(g)}</button>`).join("")}</div>
    ${q && !exact ? `<div class="pk-new"><div class="sub">Создать «${esc(PK.q.trim())}»</div><div class="row2">
      <button class="btn small primary" data-act="pk-create" data-kind="weight">С весом</button><button class="btn small glass-btn" data-act="pk-create" data-kind="reps">Свой вес</button></div></div>` : ""}
    <div class="pk-list">${list.map(e => `<button class="pk-item" data-act="pk-add" data-id="${e.id}"><span>${esc(e.name)}</span><span class="sub">${esc(e.group)}</span></button>`).join("") || `<div class="empty">Ничего не нашлось</div>`}</div>`;
}
async function pickerChoose(exerciseId) {
  closeSheet();
  if (PK.mode === "workout") { await D.addExerciseToWorkout(S.activeWid, exerciseId); await render(); document.querySelector(".ex:last-of-type")?.scrollIntoView({ behavior: "smooth", block: "center" }); }
  else { const t = top(); if (!t.draft.exercises.some(x => x.exerciseId === exerciseId)) t.draft.exercises.push({ exerciseId, sets: 3, repMin: 8, repMax: 12 }); render(); }
}

/* ================= анимации ================= */
function animateOut(el) {
  if (!el || REDUCED) return Promise.resolve();
  const h = el.offsetHeight;
  return el.animate([
    { opacity: 1, transform: "scale(1)", height: h + "px" },
    { opacity: 0, transform: "scale(.96)", height: h + "px", offset: .5 },
    { opacity: 0, transform: "scale(.96)", height: "0px", marginTop: "0px", marginBottom: "0px", paddingTop: "0px", paddingBottom: "0px" }
  ], { duration: 320, easing: "cubic-bezier(.32,.72,0,1)", fill: "forwards" }).finished.catch(() => {});
}
function confetti() {
  if (REDUCED) return;
  const c = document.createElement("canvas"), dpr = devicePixelRatio || 1;
  c.className = "confetti"; c.width = innerWidth * dpr; c.height = innerHeight * dpr; document.body.appendChild(c);
  const g = c.getContext("2d"); g.scale(dpr, dpr);
  const colors = ["#6f9bff", "#34d399", "#ffd166", "#ff6b9a", "#a78bfa", "#ffffff"];
  const P = Array.from({ length: 140 }, () => ({
    x: innerWidth / 2 + (Math.random() - .5) * 80, y: innerHeight * .35,
    vx: (Math.random() - .5) * 14, vy: -Math.random() * 14 - 4, r: Math.random() * Math.PI,
    vr: (Math.random() - .5) * .4, s: 5 + Math.random() * 6, c: colors[Math.random() * colors.length | 0]
  }));
  const t0 = performance.now();
  (function frame(now) {
    const k = (now - t0) / 2200;
    g.clearRect(0, 0, innerWidth, innerHeight);
    for (const p of P) {
      p.vy += .38; p.vx *= .985; p.x += p.vx; p.y += p.vy; p.r += p.vr;
      g.save(); g.globalAlpha = Math.max(0, 1 - k * k); g.translate(p.x, p.y); g.rotate(p.r);
      g.fillStyle = p.c; g.fillRect(-p.s / 2, -p.s / 4, p.s, p.s / 2); g.restore();
    }
    if (k < 1) requestAnimationFrame(frame); else c.remove();
  })(t0);
}

/* ================= toast ================= */
function toast(msg) { const t = $("#toast"); t.textContent = msg; t.classList.add("on"); clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove("on"), 2400); }

/* ================= события ================= */
document.addEventListener("click", async e => {
  if (e.target.id === "sheet-bg") { closeSheet(null); return; }
  const tab = e.target.closest("[data-tab]");
  if (tab) {
    if (S.tab === tab.dataset.tab) { if (S.stacks[S.tab].length > 1) { resetTab(S.tab); S.anim = "pop"; render(); } return; }
    S.tab = tab.dataset.tab; S.anim = "tab"; render(); return;
  }
  const el = e.target.closest("[data-act]");
  if (!el || el.disabled) return;
  const a = el.dataset.act, id = +el.dataset.id;
  switch (a) {
    case "back": pop(); break;
    /* шаблоны */
    case "tpl-new": push({ s: "tplEdit", draft: { id: null, name: "", exercises: [] } }); break;
    case "tpl-edit": {
      const pick = await menuSheet("Шаблон", [["edit", "Изменить"], ["start", "Начать тренировку", "primary"]]);
      if (pick === "edit") { const t = await D.getTemplate(id); push({ s: "tplEdit", draft: { id: t.id, name: t.name, exercises: t.exercises.map(x => ({ exerciseId: x.exerciseId, sets: x.sets, repMin: x.repMin, repMax: x.repMax })) } }); }
      if (pick === "start") startWorkout(id);
      break;
    }
    case "te-up": case "te-down": { const ex = top().draft.exercises, i = +el.dataset.i, j = a === "te-up" ? i - 1 : i + 1; [ex[i], ex[j]] = [ex[j], ex[i]]; render(); break; }
    case "te-rm": top().draft.exercises.splice(+el.dataset.i, 1); render(); break;
    case "tpl-save": {
      const d = top().draft; d.name = ($("#tpl-name")?.value || "").trim();
      if (!d.name) return toast("Введи название");
      if (!d.exercises.length) return toast("Добавь хотя бы одно упражнение");
      for (const x of d.exercises) {
        if (!(x.sets >= 1 && x.repMin >= 1 && x.repMax >= 1)) return toast("Подходы и повторы — числа больше нуля");
        if (x.repMin > x.repMax) return toast("«Повт. от» больше, чем «до»");
      }
      await D.saveTemplate(d); pop(); toast("Шаблон сохранён"); break;
    }
    case "tpl-delete": if (await confirmSheet("Удалить шаблон? История тренировок останется.", "Удалить", true)) { await D.deleteTemplate(top().draft.id); pop(); } break;
    case "pick": openPicker(el.dataset.mode); break;
    case "pk-group": PK.group = el.dataset.v; renderPicker(); break;
    case "pk-add": pickerChoose(id); break;
    case "pk-create": { const nid = await D.addExercise(PK.q, PK.group === "Все" ? "Другое" : PK.group, el.dataset.kind); pickerChoose(nid); break; }
    /* тренировка */
    case "start": startWorkout(id); break;
    case "start-free": startWorkout(null); break;
    case "open-workout": S.workoutOpen = true; S.anim = "up"; render(); break;
    case "close-workout": S.workoutOpen = false; S.anim = "down"; render(); break;
    case "toggle-set": await toggleSet(+el.dataset.set); break;
    case "use-prev": await usePrev(+el.dataset.set); break;
    case "add-set": await D.addSet(S.activeWid, +el.dataset.ex); render(); break;
    case "del-last-set": await animateOut(document.getElementById("set-" + el.dataset.set)); await D.deleteSet(+el.dataset.set); render(); break;
    case "ex-menu": {
      const weId = +el.dataset.we;
      const pick = await menuSheet("Упражнение", [["up", "Переместить выше"], ["down", "Переместить ниже"], ["rm", "Убрать из тренировки", "danger-btn"]]);
      if (pick === "up" || pick === "down") { await D.moveExercise(S.activeWid, weId, pick === "up" ? -1 : 1); render(); }
      if (pick === "rm" && await confirmSheet("Убрать упражнение вместе с подходами?", "Убрать", true)) { await animateOut(document.getElementById("we-" + weId)); await D.removeExerciseFromWorkout(weId); render(); }
      break;
    }
    case "finish": {
      await flushInputs();
      const v = await D.getWorkoutView(S.activeWid);
      const left = v.items.reduce((acc, it) => acc + it.sets.filter(s => !D.isDone(s)).length, 0);
      const doneN = v.items.reduce((acc, it) => acc + it.sets.filter(D.isDone).length, 0);
      if (!doneN) return toast("Отметь хотя бы один подход галочкой");
      if (!await confirmSheet(left ? `Завершить тренировку? Неотмеченные подходы (${left}) не сохранятся.` : "Завершить тренировку?", "Завершить")) return;
      const wid = S.activeWid;
      await D.finishWorkout(wid);
      S.workoutOpen = false; S.tab = "workouts"; resetTab("workouts"); S.stacks.workouts.push({ s: "summary", wid }); S.anim = "down"; render();
      break;
    }
    case "cancel-workout": if (await confirmSheet("Отменить тренировку? Все подходы будут удалены.", "Отменить тренировку", true)) { await D.deleteWorkout(S.activeWid); S.workoutOpen = false; S.anim = "down"; render(); } break;
    case "summary-done": resetTab("workouts"); S.anim = "pop"; render(); break;
    /* графики */
    case "metric": S.metric = el.dataset.v; ls.set("metric", S.metric); render(); break;
    case "chart-ex": push({ s: "chartEx", t: +el.dataset.t, ex: +el.dataset.ex }); break;
    /* настройки */
    case "export": doExport(); break;
    case "demo-add": await seedDemo(); toast("Демо-тренировки загружены"); render(); break;
    case "demo-del": if (await confirmSheet("Удалить все демо-тренировки?", "Удалить", true)) { const n = await D.deleteDemo(); toast(`Удалено: ${n}`); render(); } break;
    /* шторка */
    case "sheet-ok": closeSheet(true); break;
    case "sheet-cancel": closeSheet(null); break;
    case "sheet-pick": closeSheet(el.dataset.v); break;
  }
});

async function startWorkout(templateId) {
  if (S.activeWid) return toast("Сначала заверши текущую тренировку");
  await D.startWorkout(templateId);
  S.workoutOpen = true; S.anim = "up"; await render();
  if (!templateId) openPicker("workout");
}

// ✓ — если поля пустые, берём значения из подсказки (прошлый раз)
async function toggleSet(setId) {
  await flushInputs();
  const s = await D.db.sets.get(setId); if (!s) return;
  if (s.done) { await D.updateSet(setId, { done: false }); return render(); }
  const row = document.querySelector(`.set[data-set="${setId}"]`);
  const wIn = row?.querySelector('[data-f="weight"]'), rIn = row?.querySelector('[data-f="reps"]');
  const patch = { done: true };
  if (s.reps == null) patch.reps = num(rIn?.dataset.ph);
  if (wIn && s.weight == null) patch.weight = num(wIn.dataset.ph);
  if (!(patch.reps ?? s.reps)) return toast("Введи количество повторов");
  if (wIn && (patch.weight ?? s.weight) == null) return toast("Введи вес (для работы без веса — 0)");
  await D.updateSet(setId, patch);
  render();
}
async function usePrev(setId) {
  const row = document.querySelector(`.set[data-set="${setId}"]`);
  const wIn = row?.querySelector('[data-f="weight"]'), rIn = row?.querySelector('[data-f="reps"]');
  const patch = {};
  if (wIn && wIn.dataset.ph) patch.weight = num(wIn.dataset.ph);
  if (rIn && rIn.dataset.ph) patch.reps = num(rIn.dataset.ph);
  await D.updateSet(setId, patch); render();
}

// Ввод в подходах: пишем в базу сразу (по очереди), без перерисовки
let writeChain = Promise.resolve();
const queueSet = (id, patch) => (writeChain = writeChain.then(() => D.updateSet(id, patch)).catch(console.error));
document.addEventListener("input", e => {
  const el = e.target;
  if (el.id === "pk-q") { PK.q = el.value; renderPicker(); return; }
  if (el.dataset.te) { const [i, f] = el.dataset.te.split("."); const x = top().draft?.exercises[+i]; if (x) x[f] = Math.round(num(el.value) || 0); return; }
  if (el.id === "tpl-name") { top().draft.name = el.value; return; }
  if (el.dataset.f && el.dataset.set) {
    let v = num(el.value);
    if (v != null && v < 0) { el.value = ""; v = null; toast("Отрицательные значения не принимаются"); }
    if (el.dataset.f === "reps" && v != null) v = Math.round(v);
    queueSet(+el.dataset.set, { [el.dataset.f]: v });
  }
});
const flushInputs = () => writeChain;
document.addEventListener("change", async e => {
  if (e.target.id === "blur-cards") { document.body.classList.toggle("blur-cards", e.target.checked); ls.set("blurCards", e.target.checked); }
  if (e.target.id === "import-file") {
    const f = e.target.files[0]; if (!f) return;
    try {
      let data;
      try { data = JSON.parse(await f.text()); } catch { throw new Error("Файл не читается как JSON"); }
      D.validateBackup(data);
      const n = data.workouts.filter(w => w.finishedAt).length;
      if (!await confirmSheet(`Импорт заменит все текущие данные (в файле тренировок: ${n}). Продолжить?`, "Заменить", true)) { e.target.value = ""; return; }
      await D.importAll(data); toast("Данные восстановлены"); resetTab("workouts"); resetTab("charts"); render();
    } catch (err) { toast(err.message || "Не удалось прочитать файл"); }
    e.target.value = "";
  }
});
// Перед уходом приложения в фон — сохранить ввод
document.addEventListener("visibilitychange", () => { if (document.hidden) flushInputs(); });
// Выделять содержимое поля при фокусе — быстрее перебивать значения
document.addEventListener("focusin", e => { if (e.target.matches?.(".set input")) setTimeout(() => e.target.select(), 0); });

async function doExport() {
  const data = await D.exportAll();
  const name = `fitness-backup-${new Date().toISOString().slice(0, 10)}.json`;
  const blob = new Blob([JSON.stringify(data, null, 1)], { type: "application/json" });
  const file = new File([blob], name, { type: "application/json" });
  try {
    if (navigator.canShare && navigator.canShare({ files: [file] })) { await navigator.share({ files: [file], title: name }); return; }
  } catch (err) { if (err.name === "AbortError") return; }
  const a = document.createElement("a"); a.href = URL.createObjectURL(blob); a.download = name; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 5000);
}

/* ================= таймер ================= */
function tick() { document.querySelectorAll("[data-timer]").forEach(el => el.textContent = dur(Date.now() - +el.dataset.timer)); }
setInterval(tick, 1000);

/* ================= старт ================= */
(async function init() {
  if (ls.get("blurCards", true)) document.body.classList.add("blur-cards");
  initTabbar();
  try {
    const fresh = await seedIfEmpty();
    if (fresh) await seedDemo();
  } catch (err) { console.error(err); }
  try { await navigator.storage?.persist?.(); } catch {}
  const active = await D.getActiveWorkout();
  if (active) S.workoutOpen = true;
  await render();
  if ("serviceWorker" in navigator && isSecureContext) navigator.serviceWorker.register("sw.js").catch(() => {});
})();
