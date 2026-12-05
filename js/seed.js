// Первичное наполнение: справочник упражнений, программа A/B/C и (по желанию) демо-история.
import { db } from "./db.js";

// [название, группа, kind]  kind: weight — вес × повторы, reps — только повторы (свой вес)
const LIBRARY = [
  ["Жим гантелей лёжа", "Грудь", "weight"], ["Жим гантелей на наклонной", "Грудь", "weight"],
  ["Жим штанги лёжа", "Грудь", "weight"], ["Жим штанги на наклонной", "Грудь", "weight"],
  ["Жим в тренажёре (Хаммер)", "Грудь", "weight"], ["Сведение рук в кроссовере", "Грудь", "weight"],
  ["Бабочка (пек-дек)", "Грудь", "weight"], ["Отжимания на брусьях", "Грудь", "reps"],
  ["Тяга верхнего блока широким хватом", "Спина", "weight"], ["Тяга верхнего блока узким хватом", "Спина", "weight"],
  ["Тяга в рычажном тренажёре", "Спина", "weight"], ["Горизонтальная тяга блока", "Спина", "weight"],
  ["Тяга гантели одной рукой", "Спина", "weight"], ["Тяга Т-грифа", "Спина", "weight"],
  ["Подтягивания", "Спина", "reps"], ["Гиперэкстензия", "Спина", "reps"],
  ["Жим гантелей сидя", "Плечи", "weight"], ["Махи гантелями в стороны", "Плечи", "weight"],
  ["Махи в кроссовере", "Плечи", "weight"], ["Махи в наклоне (задняя дельта)", "Плечи", "weight"],
  ["Тяга каната к лицу", "Плечи", "weight"], ["Обратная бабочка", "Плечи", "weight"],
  ["Подъём гантелей на наклонной скамье", "Бицепс", "weight"], ["Молотки с канатом в кроссовере", "Бицепс", "weight"],
  ["Подъём штанги на бицепс", "Бицепс", "weight"], ["Сгибания на скамье Скотта", "Бицепс", "weight"],
  ["Разгибания с канатом вниз", "Трицепс", "weight"], ["Разгибания с канатом из-за головы", "Трицепс", "weight"],
  ["Разгибание гантели из-за головы", "Трицепс", "weight"],
  ["Жим ногами", "Ноги", "weight"], ["Румынская тяга", "Ноги", "weight"], ["Приседания со штангой", "Ноги", "weight"],
  ["Разгибания ног в тренажёре", "Ноги", "weight"], ["Сгибания ног лёжа", "Ноги", "weight"],
  ["Подъём на носки стоя", "Ноги", "weight"],
  ["Скручивания на блоке", "Пресс", "weight"], ["Подъём ног в висе", "Пресс", "reps"],
  ["Обратные скручивания", "Пресс", "reps"], ["Ролик для пресса", "Пресс", "reps"]
];

// [упражнение, подходы, повт. от, повт. до]
const PROGRAM = [
  ["День A — грудь/спина", [
    ["Жим гантелей лёжа", 3, 6, 10], ["Тяга в рычажном тренажёре", 3, 6, 10],
    ["Жим гантелей на наклонной", 2, 8, 12], ["Тяга верхнего блока широким хватом", 3, 8, 12],
    ["Махи гантелями в стороны", 4, 12, 20], ["Разгибания с канатом из-за головы", 2, 10, 15],
    ["Скручивания на блоке", 3, 10, 15]]],
  ["День B — ноги + плечи/руки", [
    ["Жим ногами", 3, 8, 12], ["Жим гантелей сидя", 3, 6, 10], ["Горизонтальная тяга блока", 3, 10, 12],
    ["Махи в кроссовере", 4, 12, 20], ["Подъём гантелей на наклонной скамье", 3, 8, 12],
    ["Разгибания с канатом вниз", 3, 10, 15], ["Подъём ног в висе", 3, 8, 15]]],
  ["День C — ноги + грудь/спина + бицепс", [
    ["Румынская тяга", 2, 8, 10], ["Жим гантелей на наклонной", 3, 8, 12], ["Тяга гантели одной рукой", 3, 8, 12],
    ["Тяга верхнего блока узким хватом", 2, 10, 12], ["Сведение рук в кроссовере", 2, 12, 15],
    ["Молотки с канатом в кроссовере", 3, 10, 15], ["Обратные скручивания", 3, 8, 15]]]
];

// стартовые веса для демо-истории
const DEMO_START = {
  "Жим гантелей лёжа": 20, "Тяга в рычажном тренажёре": 50, "Жим гантелей на наклонной": 16,
  "Тяга верхнего блока широким хватом": 50, "Махи гантелями в стороны": 8, "Разгибания с канатом из-за головы": 15,
  "Скручивания на блоке": 30, "Жим ногами": 120, "Жим гантелей сидя": 14, "Горизонтальная тяга блока": 45,
  "Махи в кроссовере": 5, "Подъём гантелей на наклонной скамье": 8, "Разгибания с канатом вниз": 20,
  "Румынская тяга": 50, "Тяга гантели одной рукой": 22, "Тяга верхнего блока узким хватом": 45,
  "Сведение рук в кроссовере": 10, "Молотки с канатом в кроссовере": 15
};

export async function seedIfEmpty() {
  if (await db.exercises.count()) return false;
  await db.transaction("rw", db.exercises, db.templates, db.templateExercises, async () => {
    const ids = await db.exercises.bulkAdd(LIBRARY.map(([name, group, kind]) => ({ name, group, kind })), { allKeys: true });
    const byName = new Map(LIBRARY.map(([n], i) => [n, ids[i]]));
    for (const [pi, [name, list]] of PROGRAM.entries()) {
      const tid = await db.templates.add({ name, position: pi });
      await db.templateExercises.bulkAdd(list.map(([ex, sets, repMin, repMax], i) => ({
        templateId: tid, exerciseId: byName.get(ex), position: i, sets, repMin, repMax
      })));
    }
  });
  return true;
}

// Демо-история: ~8 недель, A/B/C по кругу, двойная прогрессия с небольшим шумом
export async function seedDemo() {
  const tpls = await db.templates.orderBy("position").toArray();
  const tes = await db.templateExercises.toArray();
  const exs = new Map((await db.exercises.toArray()).map(e => [e.id, e]));
  const state = {}; // exerciseId -> {w, r}
  let rnd = 7;
  const rand = () => (rnd = (rnd * 16807) % 2147483647) / 2147483647;
  const DAY = 864e5, start = Date.now() - 56 * DAY;
  const days = [];
  for (let d = 0; d < 56; d++) { const dow = new Date(start + d * DAY).getDay(); if (dow === 1 || dow === 3 || dow === 5) days.push(start + d * DAY); }
  await db.transaction("rw", db.workouts, db.workoutExercises, db.sets, async () => {
    for (const [k, day] of days.entries()) {
      const t = tpls[k % tpls.length]; if (!t) break;
      const startedAt = new Date(day).setHours(18, 30 + Math.round(rand() * 30), 0, 0);
      const wid = await db.workouts.add({ templateId: t.id, name: t.name, startedAt, finishedAt: startedAt + (60 + Math.round(rand() * 25)) * 60000, weekType: null, demo: true });
      const list = tes.filter(x => x.templateId === t.id).sort((a, b) => a.position - b.position);
      for (const [i, x] of list.entries()) {
        const ex = exs.get(x.exerciseId);
        await db.workoutExercises.add({ workoutId: wid, exerciseId: x.exerciseId, position: i, sets: x.sets, repMin: x.repMin, repMax: x.repMax });
        let st = state[x.exerciseId];
        if (!st) st = state[x.exerciseId] = { w: DEMO_START[ex.name] || 10, r: x.repMin };
        const step = st.w >= 40 ? 5 : st.w >= 15 ? 2.5 : 1;
        let allTop = true;
        for (let s = 0; s < x.sets; s++) {
          const reps = Math.max(x.repMin - 1, Math.min(x.repMax, st.r - s + (rand() < 0.3 ? 1 : 0)));
          if (reps < x.repMax) allTop = false;
          await db.sets.add({ workoutId: wid, exerciseId: x.exerciseId, index: s, weight: ex.kind === "reps" ? null : st.w, reps, done: true });
        }
        if (allTop && ex.kind !== "reps") { st.w += step; st.r = x.repMin; } else st.r = Math.min(x.repMax + x.sets, st.r + 1 + (rand() < 0.4 ? 1 : 0));
      }
    }
  });
}
