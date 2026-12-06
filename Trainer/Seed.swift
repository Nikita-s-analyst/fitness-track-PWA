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

    /// Тестовые диапазоны по периодам из «среднего» диапазона: лёгкая — больше повторов, тяжёлая — меньше
    static func testRanges(_ lo: Int, _ hi: Int) -> [Period: RepRange] {
        [.light: RepRange(min: lo + 2, max: hi + 2),
         .medium: RepRange(min: lo, max: hi),
         .heavy: RepRange(min: max(3, lo - 2), max: max(lo, hi - 2))]
    }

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
                let te = TemplateExercise(position: i, sets: sets, ranges: testRanges(lo, hi))
                ctx.insert(te)
                te.exercise = byName[ex]
                te.template = t
            }
        }
        WorkoutService.save(ctx)
    }

    static func hasDemo(_ ctx: ModelContext) -> Bool {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.isDemo == true })
        let b = FetchDescriptor<BodyEntry>(predicate: #Predicate { $0.isDemo == true })
        return ((try? ctx.fetchCount(d)) ?? 0) + ((try? ctx.fetchCount(b)) ?? 0) > 0
    }

    static func deleteDemo(_ ctx: ModelContext) -> Int {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.isDemo == true })
        let list = (try? ctx.fetch(d)) ?? []
        for w in list { ctx.delete(w) }
        let b = FetchDescriptor<BodyEntry>(predicate: #Predicate { $0.isDemo == true })
        for e in (try? ctx.fetch(b)) ?? [] { ctx.delete(e) }
        WorkoutService.save(ctx)
        return list.count
    }

    /// Демо-история: ~9 недель, недели идут по кругу лёгкая → средняя → тяжёлая,
    /// A/B/C по пн/ср/пт, двойная прогрессия отдельно на каждом периоде
    static func addDemo(_ ctx: ModelContext) {
        let templates = ((try? ctx.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []).sorted { $0.position < $1.position }
        guard !templates.isEmpty else { return }
        var rng = SeededRandom(seed: 7)
        var state: [String: (w: Double, r: Int)] = [:]
        let cal = Calendar(identifier: .gregorian)
        let days = 63
        let start = cal.startOfDay(for: Date().addingTimeInterval(-Double(days) * 86400))
        var k = 0
        for d in 0..<days {
            let day = start.addingTimeInterval(Double(d) * 86400)
            let wd = cal.component(.weekday, from: day)   // 2 = пн, 4 = ср, 6 = пт
            guard wd == 2 || wd == 4 || wd == 6 else { continue }
            let period = Period.allCases[(d / 7) % 3]
            let t = templates[k % templates.count]; k += 1
            let startedAt = day.addingTimeInterval(18.5 * 3600 + Double(rng.int(0...30)) * 60)
            let w = Workout(name: t.name, startedAt: startedAt)
            ctx.insert(w)
            w.template = t
            w.period = period
            w.isDemo = true
            w.finishedAt = startedAt.addingTimeInterval(Double(60 + rng.int(0...25)) * 60)
            for (i, x) in t.sortedItems.enumerated() {
                guard let ex = x.exercise else { continue }
                let range = x.range(for: period)
                let item = WorkoutExercise(position: i, repMin: range.min, repMax: range.max)
                ctx.insert(item)
                item.exercise = ex
                item.workout = w
                let key = ex.name + "|" + period.rawValue
                let base = demoStart[ex.name] ?? 10
                let factor: Double = period == .light ? 0.8 : (period == .medium ? 0.9 : 1.0)
                var st = state[key] ?? ((base * factor / 2.5).rounded() * 2.5, range.min)
                let step: Double = st.w >= 40 ? 5 : (st.w >= 15 ? 2.5 : 1)
                var allTop = true
                for s in 0..<x.sets {
                    let reps = max(range.min - 1, min(range.max, st.r - s + (rng.double() < 0.3 ? 1 : 0)))
                    if reps < range.max { allTop = false }
                    let set = WorkoutSet(index: s, weight: ex.kind == .reps ? nil : st.w, reps: reps, done: true)
                    ctx.insert(set)
                    set.item = item
                }
                if allTop && ex.kind != .reps { st = (st.w + step, range.min) }
                else { st.r = min(range.max + x.sets, st.r + 1 + (rng.double() < 0.4 ? 1 : 0)) }
                state[key] = st
            }
        }
        addDemoBody(ctx, from: start, days: days, rng: &rng)
        WorkoutService.save(ctx)
    }

    /// Демо-замеры: вес через день с медленным снижением, обхваты раз в 2 недели
    static func addDemoBody(_ ctx: ModelContext, from start: Date, days: Int, rng: inout SeededRandom) {
        func add(_ d: Date, _ m: BodyMetric, _ v: Double) {
            let e = BodyEntry(date: d, metric: m, value: (v * 10).rounded() / 10)
            ctx.insert(e)
            e.isDemo = true
        }
        add(start, .height, 188)
        for d in stride(from: 0, to: days, by: 2) {
            let day = start.addingTimeInterval(Double(d) * 86400 + 8 * 3600)
            add(day, .weight, 81.2 - Double(d) * 0.025 + (rng.double() - 0.5) * 0.9)
        }
        let base: [BodyMetric: (Double, Double)] = [   // старт, изменение за весь период
            .waist: (84, -2.5), .neck: (38.5, 0), .chest: (101, 0.5), .shoulders: (118, 1.0),
            .bicepsL: (36.0, 0.6), .bicepsR: (36.5, 0.7), .forearm: (30, 0.3), .hips: (98, -1.0),
            .thighL: (57, 0.2), .thighR: (57.5, 0.2), .calf: (38, 0)
        ]
        for d in stride(from: 0, to: days, by: 14) {
            let day = start.addingTimeInterval(Double(d) * 86400 + 8 * 3600 + 600)
            let k = Double(d) / Double(days)
            for (m, (s, delta)) in base { add(day, m, s + delta * k + (rng.double() - 0.5) * 0.4) }
        }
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
