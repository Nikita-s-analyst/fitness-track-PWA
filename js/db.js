// Слой данных: IndexedDB через Dexie.
// Модель:
//   exercises         — справочник упражнений
//   templates         — шаблоны тренировок
//   templateExercises — состав шаблона (упражнение, порядок, подходы, диапазон повторов)
//   workouts          — проведённые тренировки (finishedAt = null → идёт сейчас)
//   workoutExercises  — какие упражнения и в каком порядке были в тренировке
//   sets              — подходы (вес, повторы, выполнен ли)
import Dexie from "../vendor/dexie.mjs";

export const db = new Dexie("fitness-tracker");
db.version(1).stores({
  exercises: "++id, name",
  templates: "++id, position",
  templateExercises: "++id, templateId, exerciseId",
  workouts: "++id, templateId, startedAt, finishedAt",
  workoutExercises: "++id, workoutId, exerciseId",
  sets: "++id, workoutId, exerciseId"
});

export const TABLES = ["exercises", "templates", "templateExercises", "workouts", "workoutExercises", "sets"];
export const EXPORT_VERSION = 1;

/* ---------- метрики ---------- */
export const e1rm = (w, r) => (!w || !r) ? 0 : (r === 1 ? w : w * (1 + r / 30));
export const isDone = s => s.done && s.reps != null && s.reps > 0;

/* ---------- справочник ---------- */
export const allExercises = () => db.exercises.orderBy("name").toArray();
export async function exerciseMap() {
  const list = await db.exercises.toArray();
  return new Map(list.map(e => [e.id, e]));
}
export async function addExercise(name, group = "Другое", kind = "weight") {
  return db.exercises.add({ name: name.trim(), group, kind });
}

/* ---------- шаблоны ---------- */
export async function getTemplates() {
  const [tpls, tes, last] = await Promise.all([
    db.templates.orderBy("position").toArray(),
    db.templateExercises.toArray(),
    db.workouts.where("finishedAt").above(0).toArray()
  ]);
  return tpls.map(t => {
    const ex = tes.filter(x => x.templateId === t.id).sort((a, b) => a.position - b.position);
    const done = last.filter(w => w.templateId === t.id);
    const lastAt = done.length ? Math.max(...done.map(w => w.startedAt)) : null;
    return { ...t, exercises: ex, lastAt, count: done.length };
  });
}
export async function getTemplate(id) {
  const t = await db.templates.get(id);
  if (!t) return null;
  const ex = (await db.templateExercises.where("templateId").equals(id).toArray()).sort((a, b) => a.position - b.position);
  return { ...t, exercises: ex };
}
// Сохраняет шаблон целиком: название + список упражнений
export async function saveTemplate(draft) {
  return db.transaction("rw", db.templates, db.templateExercises, async () => {
    let id = draft.id;
    if (id) await db.templates.update(id, { name: draft.name });
    else {
      const max = await db.templates.orderBy("position").last();
      id = await db.templates.add({ name: draft.name, position: max ? max.position + 1 : 0 });
    }
    await db.templateExercises.where("templateId").equals(id).delete();
    await db.templateExercises.bulkAdd(draft.exercises.map((x, i) => ({
      templateId: id, exerciseId: x.exerciseId, position: i,
      sets: x.sets, repMin: x.repMin, repMax: x.repMax
    })));
    return id;
  });
}
// Удаляет шаблон; история тренировок остаётся
export async function deleteTemplate(id) {
  return db.transaction("rw", db.templates, db.templateExercises, async () => {
    await db.templateExercises.where("templateId").equals(id).delete();
    await db.templates.delete(id);
  });
}

/* ---------- тренировка ---------- */
export async function getActiveWorkout() {
  const list = await db.workouts.filter(w => !w.finishedAt).toArray();
  return list.sort((a, b) => b.startedAt - a.startedAt)[0] || null;
}

// Последние выполненные подходы упражнения (до указанной тренировки)
export async function previousSets(exerciseId, beforeWorkoutId) {
  const sets = await db.sets.where("exerciseId").equals(exerciseId).toArray();
  const byW = new Map();
  for (const s of sets) {
    if (s.workoutId === beforeWorkoutId || !isDone(s)) continue;
    (byW.get(s.workoutId) || byW.set(s.workoutId, []).get(s.workoutId)).push(s);
  }
  if (!byW.size) return null;
  const ws = (await db.workouts.bulkGet([...byW.keys()])).filter(w => w && w.finishedAt);
  if (!ws.length) return null;
  ws.sort((a, b) => b.startedAt - a.startedAt);
  const w = ws[0];
  return { workout: w, sets: byW.get(w.id).sort((a, b) => a.index - b.index) };
}

export async function startWorkout(templateId) {
  const active = await getActiveWorkout();
  if (active) return active.id;
  const tpl = templateId ? await getTemplate(templateId) : null;
  return db.transaction("rw", db.workouts, db.workoutExercises, db.sets, async () => {
    const wid = await db.workouts.add({
      templateId: tpl ? tpl.id : null,
      name: tpl ? tpl.name : "Свободная тренировка",
      startedAt: Date.now(), finishedAt: null, weekType: null
    });
    if (tpl) {
      for (const [i, x] of tpl.exercises.entries()) {
        await db.workoutExercises.add({ workoutId: wid, exerciseId: x.exerciseId, position: i, sets: x.sets, repMin: x.repMin, repMax: x.repMax });
        for (let k = 0; k < x.sets; k++)
          await db.sets.add({ workoutId: wid, exerciseId: x.exerciseId, index: k, weight: null, reps: null, done: false });
      }
    }
    return wid;
  });
}

// Полное состояние тренировки для экрана
export async function getWorkoutView(wid) {
  const w = await db.workouts.get(wid);
  if (!w) return null;
  const [wes, sets, exMap] = await Promise.all([
    db.workoutExercises.where("workoutId").equals(wid).toArray(),
    db.sets.where("workoutId").equals(wid).toArray(),
    exerciseMap()
  ]);
  wes.sort((a, b) => a.position - b.position);
  const items = [];
  for (const we of wes) {
    const prev = await previousSets(we.exerciseId, wid);
    items.push({
      ...we,
      exercise: exMap.get(we.exerciseId) || { name: "?", kind: "weight" },
      sets: sets.filter(s => s.exerciseId === we.exerciseId).sort((a, b) => a.index - b.index),
      prev
    });
  }
  return { workout: w, items };
}

export const updateSet = (id, patch) => db.sets.update(id, patch);
export async function addSet(wid, exerciseId) {
  const sets = await db.sets.where("workoutId").equals(wid).filter(s => s.exerciseId === exerciseId).toArray();
  const idx = sets.length ? Math.max(...sets.map(s => s.index)) + 1 : 0;
  return db.sets.add({ workoutId: wid, exerciseId, index: idx, weight: null, reps: null, done: false });
}
export async function deleteSet(id) {
  const s = await db.sets.get(id);
  if (!s) return;
  await db.sets.delete(id);
  // перенумеровать оставшиеся
  const rest = (await db.sets.where("workoutId").equals(s.workoutId).filter(x => x.exerciseId === s.exerciseId).toArray()).sort((a, b) => a.index - b.index);
  await Promise.all(rest.map((x, i) => db.sets.update(x.id, { index: i })));
}
export async function addExerciseToWorkout(wid, exerciseId) {
  const wes = await db.workoutExercises.where("workoutId").equals(wid).toArray();
  if (wes.some(x => x.exerciseId === exerciseId)) return;
  const pos = wes.length ? Math.max(...wes.map(x => x.position)) + 1 : 0;
  await db.workoutExercises.add({ workoutId: wid, exerciseId, position: pos, sets: 3, repMin: 8, repMax: 12 });
  for (let k = 0; k < 3; k++) await db.sets.add({ workoutId: wid, exerciseId, index: k, weight: null, reps: null, done: false });
}
export async function removeExerciseFromWorkout(weId) {
  const we = await db.workoutExercises.get(weId);
  if (!we) return;
  await db.transaction("rw", db.workoutExercises, db.sets, async () => {
    await db.sets.where("workoutId").equals(we.workoutId).filter(s => s.exerciseId === we.exerciseId).delete();
    await db.workoutExercises.delete(weId);
  });
}
export async function moveExercise(wid, weId, dir) {
  const wes = (await db.workoutExercises.where("workoutId").equals(wid).toArray()).sort((a, b) => a.position - b.position);
  const i = wes.findIndex(x => x.id === weId), j = i + dir;
  if (i < 0 || j < 0 || j >= wes.length) return;
  await db.workoutExercises.update(wes[i].id, { position: wes[j].position });
  await db.workoutExercises.update(wes[j].id, { position: wes[i].position });
}

// Завершение: невыполненные подходы удаляются. Возвращает false, если нечего сохранять.
export async function finishWorkout(wid) {
  return db.transaction("rw", db.workouts, db.workoutExercises, db.sets, async () => {
    const sets = await db.sets.where("workoutId").equals(wid).toArray();
    const done = sets.filter(isDone);
    if (!done.length) return false;
    await db.sets.bulkDelete(sets.filter(s => !isDone(s)).map(s => s.id));
    const keepEx = new Set(done.map(s => s.exerciseId));
    const wes = await db.workoutExercises.where("workoutId").equals(wid).toArray();
    await db.workoutExercises.bulkDelete(wes.filter(x => !keepEx.has(x.exerciseId)).map(x => x.id));
    // перенумеровать подходы по порядку
    const byEx = {};
    done.sort((a, b) => a.index - b.index).forEach(s => (byEx[s.exerciseId] = byEx[s.exerciseId] || []).push(s));
    for (const list of Object.values(byEx)) for (const [i, s] of list.entries()) if (s.index !== i) await db.sets.update(s.id, { index: i });
    await db.workouts.update(wid, { finishedAt: Date.now() });
    return true;
  });
}
export async function deleteWorkout(wid) {
  return db.transaction("rw", db.workouts, db.workoutExercises, db.sets, async () => {
    await db.sets.where("workoutId").equals(wid).delete();
    await db.workoutExercises.where("workoutId").equals(wid).delete();
    await db.workouts.delete(wid);
  });
}

export async function workoutSummary(wid) {
  const w = await db.workouts.get(wid);
  const sets = (await db.sets.where("workoutId").equals(wid).toArray()).filter(isDone);
  const tonnage = sets.reduce((a, s) => a + (s.weight || 0) * s.reps, 0);
  const exCount = new Set(sets.map(s => s.exerciseId)).size;
  // рекорды: лучший 1ПМ по упражнению против всей прошлой истории
  const prs = [];
  const exMap = await exerciseMap();
  for (const exId of new Set(sets.map(s => s.exerciseId))) {
    const ex = exMap.get(exId);
    const metric = s => ex && ex.kind === "reps" ? s.reps : e1rm(s.weight, s.reps);
    const cur = Math.max(...sets.filter(s => s.exerciseId === exId).map(metric));
    const hist = (await db.sets.where("exerciseId").equals(exId).toArray()).filter(s => s.workoutId !== wid && isDone(s));
    const histW = await db.workouts.bulkGet([...new Set(hist.map(s => s.workoutId))]);
    const earlier = new Set(histW.filter(x => x && x.finishedAt && x.startedAt < w.startedAt).map(x => x.id));
    const prevBest = Math.max(0, ...hist.filter(s => earlier.has(s.workoutId)).map(metric));
    if (prevBest > 0 && cur > prevBest + 1e-9) prs.push(ex ? ex.name : "?");
  }
  return { workout: w, setCount: sets.length, exCount, tonnage, prs };
}

/* ---------- графики ---------- */
// Серия «лучший подход за тренировку» по упражнению в рамках шаблона
export async function seriesFor(templateId, exerciseId, metric, kind) {
  const ws = (await db.workouts.where("templateId").equals(templateId).toArray()).filter(w => w.finishedAt);
  if (!ws.length) return [];
  const ids = new Set(ws.map(w => w.id));
  const sets = (await db.sets.where("exerciseId").equals(exerciseId).toArray()).filter(s => ids.has(s.workoutId) && isDone(s));
  const out = [];
  for (const w of ws.sort((a, b) => a.startedAt - b.startedAt)) {
    const ss = sets.filter(s => s.workoutId === w.id);
    if (!ss.length) continue;
    let best;
    if (kind === "reps") best = ss.reduce((a, s) => (s.reps > a.reps ? s : a));
    else if (metric === "weight") best = ss.reduce((a, s) => ((s.weight || 0) > (a.weight || 0) || ((s.weight || 0) === (a.weight || 0) && s.reps > a.reps) ? s : a));
    else best = ss.reduce((a, s) => (e1rm(s.weight, s.reps) > e1rm(a.weight, a.reps) ? s : a));
    const v = kind === "reps" ? best.reps : metric === "weight" ? (best.weight || 0) : e1rm(best.weight, best.reps);
    out.push({ t: w.startedAt, v, set: best, all: ss.sort((a, b) => a.index - b.index) });
  }
  return out;
}

/* ---------- экспорт / импорт ---------- */
export async function exportAll() {
  const data = { app: "fitness-track-pwa", version: EXPORT_VERSION, exportedAt: new Date().toISOString() };
  for (const t of TABLES) data[t] = await db[t].toArray();
  return data;
}
export function validateBackup(data) {
  if (!data || data.app !== "fitness-track-pwa" || !TABLES.every(t => Array.isArray(data[t])))
    throw new Error("Это не файл бэкапа трекера");
  if (data.version > EXPORT_VERSION) throw new Error("Бэкап из более новой версии приложения");
}
export async function importAll(data) {
  validateBackup(data);
  await db.transaction("rw", TABLES.map(t => db[t]), async () => {
    for (const t of TABLES) { await db[t].clear(); await db[t].bulkAdd(data[t]); }
  });
}
export async function deleteDemo() {
  const demo = await db.workouts.filter(w => w.demo).toArray();
  for (const w of demo) await deleteWorkout(w.id);
  return demo.length;
}
export const hasDemo = async () => (await db.workouts.filter(w => !!w.demo).count()) > 0;
