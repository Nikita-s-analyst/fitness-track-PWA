import Foundation
import SwiftData

enum Seed {
    static let library: [(String, String, ExerciseKind)] = [
        ("Жим гантелей лёжа", "Грудь", .weight), ("Жим гантелей на наклонной", "Грудь", .weight),
        ("Жим штанги лёжа", "Грудь", .weight), ("Жим штанги на наклонной", "Грудь", .weight),
        ("Жим в тренажёре (Хаммер)", "Грудь", .weight), ("Сведение рук в кроссовере", "Грудь", .weight),
        ("Бабочка (пек-дек)", "Грудь", .weight), ("Отжимания на брусьях", "Грудь", .reps),
        ("Тяга верхнего блока широким хватом", "Спина", .weight), ("Тяга верхнего блока узким хватом", "Спина", .weight),
        ("Тяга в рычажном тренажёре", "Спина", .weight), ("Горизонтальная тяга блока", "Спина", .weight),
        ("Тяга гантели одной рукой", "Спина", .weight), ("Тяга Т-грифа", "Спина", .weight),
        ("Подтягивания", "Спина", .reps), ("Гиперэкстензия", "Спина", .reps),
        ("Жим гантелей сидя", "Плечи", .weight), ("Махи гантелями в стороны", "Плечи", .weight),
        ("Махи в кроссовере", "Плечи", .weight), ("Махи в наклоне (задняя дельта)", "Плечи", .weight),
        ("Тяга каната к лицу", "Плечи", .weight), ("Обратная бабочка", "Плечи", .weight),
        ("Подъём гантелей на наклонной скамье", "Бицепс", .weight), ("Молотки с канатом в кроссовере", "Бицепс", .weight),
        ("Подъём штанги на бицепс", "Бицепс", .weight), ("Сгибания на скамье Скотта", "Бицепс", .weight),
        ("Разгибания с канатом вниз", "Трицепс", .weight), ("Разгибания с канатом из-за головы", "Трицепс", .weight),
        ("Разгибание гантели из-за головы", "Трицепс", .weight),
        ("Жим ногами", "Ноги", .weight), ("Румынская тяга", "Ноги", .weight), ("Приседания со штангой", "Ноги", .weight),
        ("Разгибания ног в тренажёре", "Ноги", .weight), ("Сгибания ног лёжа", "Ноги", .weight),
        ("Подъём на носки стоя", "Ноги", .weight),
        ("Скручивания на блоке", "Пресс", .weight), ("Подъём ног в висе", "Пресс", .reps),
        ("Обратные скручивания", "Пресс", .reps), ("Ролик для пресса", "Пресс", .reps)
    ]

    static let program: [(String, [(String, Int, Int, Int)])] = [
        ("День A — грудь/спина", [
            ("Жим гантелей лёжа", 3, 6, 10), ("Тяга в рычажном тренажёре", 3, 6, 10),
            ("Жим гантелей на наклонной", 2, 8, 12), ("Тяга верхнего блока широким хватом", 3, 8, 12),
            ("Махи гантелями в стороны", 4, 12, 20), ("Разгибания с канатом из-за головы", 2, 10, 15),
            ("Скручивания на блоке", 3, 10, 15)]),
        ("День B — ноги + плечи/руки", [
            ("Жим ногами", 3, 8, 12), ("Жим гантелей сидя", 3, 6, 10), ("Горизонтальная тяга блока", 3, 10, 12),
            ("Махи в кроссовере", 4, 12, 20), ("Подъём гантелей на наклонной скамье", 3, 8, 12),
            ("Разгибания с канатом вниз", 3, 10, 15), ("Подъём ног в висе", 3, 8, 15)]),
        ("День C — ноги + грудь/спина + бицепс", [
            ("Румынская тяга", 2, 8, 10), ("Жим гантелей на наклонной", 3, 8, 12), ("Тяга гантели одной рукой", 3, 8, 12),
            ("Тяга верхнего блока узким хватом", 2, 10, 12), ("Сведение рук в кроссовере", 2, 12, 15),
            ("Молотки с канатом в кроссовере", 3, 10, 15), ("Обратные скручивания", 3, 8, 15)])
    ]

    static let demoStart: [String: Double] = [
        "Жим гантелей лёжа": 20, "Тяга в рычажном тренажёре": 50, "Жим гантелей на наклонной": 16,
        "Тяга верхнего блока широким хватом": 50, "Махи гантелями в стороны": 8, "Разгибания с канатом из-за головы": 15,
        "Скручивания на блоке": 30, "Жим ногами": 120, "Жим гантелей сидя": 14, "Горизонтальная тяга блока": 45,
        "Махи в кроссовере": 5, "Подъём гантелей на наклонной скамье": 8, "Разгибания с канатом вниз": 20,
        "Румынская тяга": 50, "Тяга гантели одной рукой": 22, "Тяга верхнего блока узким хватом": 45,
        "Сведение рук в кроссовере": 10, "Молотки с канатом в кроссовере": 15
    ]

    /// Справочник и программа A/B/C — только при первом запуске
    static func seedIfNeeded(_ ctx: ModelContext) {
        let count = (try? ctx.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        guard count == 0 else { return }
        var byName: [String: Exercise] = [:]
        for (name, group, kind) in library {
            let e = Exercise(name: name, group: group, kind: kind)
            ctx.insert(e)
            byName[name] = e
        }
        for (pi, (name, list)) in program.enumerated() {
            let t = WorkoutTemplate(name: name, position: pi)
            ctx.insert(t)
            for (i, (ex, sets, lo, hi)) in list.enumerated() {
                let te = TemplateExercise(position: i, sets: sets, repMin: lo, repMax: hi)
                ctx.insert(te)
                te.exercise = byName[ex]
                te.template = t
            }
        }
        WorkoutService.save(ctx)
    }

    static func hasDemo(_ ctx: ModelContext) -> Bool {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.isDemo == true })
        return ((try? ctx.fetchCount(d)) ?? 0) > 0
    }

    static func deleteDemo(_ ctx: ModelContext) -> Int {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.isDemo == true })
        let list = (try? ctx.fetch(d)) ?? []
        for w in list { ctx.delete(w) }
        WorkoutService.save(ctx)
        return list.count
    }

    /// Демо-история: ~8 недель, A/B/C по кругу (пн/ср/пт), двойная прогрессия с небольшим шумом
    static func addDemo(_ ctx: ModelContext) {
        let templates = ((try? ctx.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []).sorted { $0.position < $1.position }
        guard !templates.isEmpty else { return }
        var rng = SeededRandom(seed: 7)
        var state: [PersistentIdentifier: (w: Double, r: Int)] = [:]
        let cal = Calendar(identifier: .gregorian)
        let start = cal.startOfDay(for: Date().addingTimeInterval(-56 * 86400))
        var k = 0
        for d in 0..<56 {
            let day = start.addingTimeInterval(Double(d) * 86400)
            let wd = cal.component(.weekday, from: day)   // 2 = пн, 4 = ср, 6 = пт
            guard wd == 2 || wd == 4 || wd == 6 else { continue }
            let t = templates[k % templates.count]; k += 1
            let startedAt = day.addingTimeInterval(18.5 * 3600 + Double(rng.int(0...30)) * 60)
            let w = Workout(name: t.name, startedAt: startedAt)
            ctx.insert(w)
            w.template = t
            w.isDemo = true
            w.finishedAt = startedAt.addingTimeInterval(Double(60 + rng.int(0...25)) * 60)
            for (i, x) in t.sortedItems.enumerated() {
                guard let ex = x.exercise else { continue }
                let item = WorkoutExercise(position: i, repMin: x.repMin, repMax: x.repMax)
                ctx.insert(item)
                item.exercise = ex
                item.workout = w
                var st = state[ex.persistentModelID] ?? (demoStart[ex.name] ?? 10, x.repMin)
                let step: Double = st.w >= 40 ? 5 : (st.w >= 15 ? 2.5 : 1)
                var allTop = true
                for s in 0..<x.sets {
                    let reps = max(x.repMin - 1, min(x.repMax, st.r - s + (rng.double() < 0.3 ? 1 : 0)))
                    if reps < x.repMax { allTop = false }
                    let set = WorkoutSet(index: s, weight: ex.kind == .reps ? nil : st.w, reps: reps, done: true)
                    ctx.insert(set)
                    set.item = item
                }
                if allTop && ex.kind != .reps { st = (st.w + step, x.repMin) }
                else { st.r = min(x.repMax + x.sets, st.r + 1 + (rng.double() < 0.4 ? 1 : 0)) }
                state[ex.persistentModelID] = st
            }
        }
        WorkoutService.save(ctx)
    }
}

/// Детерминированный генератор, чтобы демо-история была одинаковой
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state >> 33
    }
    mutating func double() -> Double { Double(next() % 1_000_000) / 1_000_000 }
    mutating func int(_ r: ClosedRange<Int>) -> Int { r.lowerBound + Int(next() % UInt64(r.count)) }
}
