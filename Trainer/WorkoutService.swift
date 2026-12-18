import Foundation
import SwiftData

struct ChartPoint: Identifiable {
    var id: Date { date }
    let date: Date
    let value: Double
    let sets: [WorkoutSet]
}

struct WorkoutSummary {
    let duration: TimeInterval
    let setCount: Int
    let tonnage: Double
    let records: [String]
}

struct TemplateChange {
    let templateName: String
    let lines: [String]
    let draft: TemplateDraft
}

struct TemplateDraft: Identifiable {
    let id = UUID()
    var template: WorkoutTemplate?
    var name: String = ""
    var items: [DraftItem] = []

    init() {}
    init(_ t: WorkoutTemplate) {
        template = t
        name = t.name
        items = t.sortedItems.compactMap { x in
            guard let ex = x.exercise else { return nil }
            return DraftItem(exercise: ex, sets: x.sets, ranges: x.ranges)
        }
    }
}

struct DraftItem: Identifiable {
    let id = UUID()
    var exercise: Exercise
    var sets: Int = 3
    var ranges: [Period: RepRange] = DraftItem.defaultRanges

    static let defaultRanges: [Period: RepRange] = [
        .light: RepRange(min: 10, max: 12), .medium: RepRange(min: 8, max: 10), .heavy: RepRange(min: 6, max: 8)
    ]

    func range(_ p: Period) -> RepRange { ranges[p] ?? DraftItem.defaultRanges[p]! }
}

enum WorkoutService {
    static func save(_ ctx: ModelContext) {
        do { try ctx.save() } catch { print("save error:", error) }
    }

    // MARK: шаблоны

    static func saveTemplate(_ d: TemplateDraft, in ctx: ModelContext) {
        let t: WorkoutTemplate
        if let existing = d.template {
            t = existing
            t.name = d.name
            for item in t.items { ctx.delete(item) }
        } else {
            let all = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
            t = WorkoutTemplate(name: d.name, position: (all.map(\.position).max() ?? -1) + 1)
            ctx.insert(t)
        }
        for (i, x) in d.items.enumerated() {
            let te = TemplateExercise(position: i, sets: x.sets, ranges: x.ranges)
            ctx.insert(te)
            te.exercise = x.exercise
            te.template = t
        }
        save(ctx)
    }

    static func deleteTemplate(_ t: WorkoutTemplate, in ctx: ModelContext) {
        ctx.delete(t)
        save(ctx)
    }

    // MARK: тренировка

    static func activeWorkout(in ctx: ModelContext) -> Workout? {
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.finishedAt == nil })
        return (try? ctx.fetch(d))?.first
    }

    @discardableResult
    static func start(template: WorkoutTemplate?, period: Period, in ctx: ModelContext, at date: Date = .now) -> Workout {
        if let active = activeWorkout(in: ctx) { return active }
        let w = Workout(name: template?.name ?? "Свободная тренировка", startedAt: date)
        ctx.insert(w)
        w.template = template
        w.period = period
        if let template {
            for (i, x) in template.sortedItems.enumerated() {
                guard let ex = x.exercise else { continue }
                let r = x.range(for: period)
                let item = WorkoutExercise(position: i, repMin: r.min, repMax: r.max)
                ctx.insert(item)
                item.exercise = ex
                item.workout = w
                item.sourcePosition = i
                for k in 0..<max(1, x.sets) {
                    let s = WorkoutSet(index: k)
                    ctx.insert(s)
                    s.item = item
                }
            }
        }
        save(ctx)
        return w
    }

    /// Последние выполненные подходы упражнения на том же периоде — из любого шаблона, в т.ч. удалённого.
    /// Нет истории на этом периоде → nil (ничего не подставляем).
    static func previousSets(for exercise: Exercise?, period: Period?, excluding workout: Workout?) -> (date: Date, sets: [WorkoutSet])? {
        guard let exercise, let period else { return nil }
        var best: (date: Date, sets: [WorkoutSet])?
        for item in exercise.workoutItems {
            guard let w = item.workout, w.finishedAt != nil, w.period == period else { continue }
            if let workout, w.persistentModelID == workout.persistentModelID { continue }
            if let workout, w.startedAt > workout.startedAt { continue }
            let done = item.sortedSets.filter { $0.isCompleted }
            if done.isEmpty { continue }
            if best == nil || w.startedAt > best!.date { best = (w.startedAt, done) }
        }
        return best
    }

    static func addSet(to item: WorkoutExercise, in ctx: ModelContext) {
        let s = WorkoutSet(index: (item.sets.map(\.index).max() ?? -1) + 1)
        ctx.insert(s)
        s.item = item
        save(ctx)
    }

    static func deleteSet(_ s: WorkoutSet, in ctx: ModelContext) {
        let item = s.item
        ctx.delete(s)
        save(ctx)
        if let item { reindex(item) ; save(ctx) }
    }

    static func reindex(_ item: WorkoutExercise) {
        for (i, s) in item.sortedSets.enumerated() where s.index != i { s.index = i }
    }

    static func addExercise(_ ex: Exercise, to w: Workout, in ctx: ModelContext) {
        if w.items.contains(where: { $0.exercise?.persistentModelID == ex.persistentModelID }) { return }
        let item = WorkoutExercise(position: (w.items.map(\.position).max() ?? -1) + 1, repMin: 8, repMax: 12)
        ctx.insert(item)
        item.exercise = ex
        item.workout = w
        for k in 0..<3 {
            let s = WorkoutSet(index: k)
            ctx.insert(s)
            s.item = item
        }
        save(ctx)
    }

    static func removeItem(_ item: WorkoutExercise, in ctx: ModelContext) {
        if let p = item.sourcePosition, let w = item.workout { w.removedPositions.append(p) }
        ctx.delete(item)
        save(ctx)
    }

    /// Замена упражнения в текущей тренировке: место и число подходов сохраняются, введённое очищается
    static func replace(_ item: WorkoutExercise, with ex: Exercise, in ctx: ModelContext) {
        guard let w = item.workout, ex.persistentModelID != item.exercise?.persistentModelID else { return }
        if w.items.contains(where: { $0.exercise?.persistentModelID == ex.persistentModelID }) { return }
        item.exercise = ex
        for s in item.sets { s.weight = nil; s.reps = nil; s.done = false }
        save(ctx)
    }

    /// Сменить период прошлой тренировки: цели повторов берутся из шаблона для нового периода
    static func changePeriod(_ w: Workout, to p: Period, in ctx: ModelContext) {
        guard w.period != p else { return }
        w.period = p
        if let t = w.template {
            let tItems = t.sortedItems
            for item in w.items {
                if let sp = item.sourcePosition, sp < tItems.count,
                   tItems[sp].exercise?.persistentModelID == item.exercise?.persistentModelID {
                    let r = tItems[sp].range(for: p)
                    item.repMin = r.min
                    item.repMax = r.max
                }
            }
        }
        save(ctx)
    }

    // MARK: изменения программы по ходу тренировки

    /// Что поменялось относительно шаблона; nil — ничего (или тренировка без шаблона)
    static func templateChange(for w: Workout) -> TemplateChange? {
        guard let t = w.template else { return nil }
        let tItems = t.sortedItems
        let items = w.sortedItems
        var lines: [String] = []
        var draft = TemplateDraft(t)
        draft.items = []
        for item in items {
            guard let ex = item.exercise else { continue }
            if let p = item.sourcePosition, p < tItems.count {
                let src = tItems[p]
                if src.exercise?.persistentModelID != ex.persistentModelID {
                    lines.append("\(src.exercise?.name ?? "?") → \(ex.name)")
                }
                draft.items.append(DraftItem(exercise: ex, sets: src.sets, ranges: src.ranges))
            } else {
                lines.append("+ \(ex.name)")
                draft.items.append(DraftItem(exercise: ex, sets: max(1, item.sets.count)))
            }
        }
        for p in w.removedPositions.sorted() where p < tItems.count {
            lines.append("− \(tItems[p].exercise?.name ?? "?")")
        }
        let order = items.compactMap(\.sourcePosition)
        if order != order.sorted() { lines.append("Изменён порядок упражнений") }
        guard !lines.isEmpty, !draft.items.isEmpty else { return nil }
        return TemplateChange(templateName: t.name, lines: lines, draft: draft)
    }

    static func move(_ item: WorkoutExercise, by delta: Int, in ctx: ModelContext) {
        guard let w = item.workout else { return }
        let list = w.sortedItems
        guard let i = list.firstIndex(where: { $0.persistentModelID == item.persistentModelID }) else { return }
        let j = i + delta
        guard j >= 0, j < list.count else { return }
        let a = list[i].position
        list[i].position = list[j].position
        list[j].position = a
        save(ctx)
    }

    /// Завершение: неотмеченные подходы и пустые упражнения удаляются. false — если сохранять нечего.
    @discardableResult
    static func finish(_ w: Workout, in ctx: ModelContext, at date: Date = .now) -> Bool {
        guard !w.completedSets.isEmpty else { return false }
        for item in w.items {
            let keep = item.sortedSets.filter { $0.isCompleted }
            for s in item.sets where !s.isCompleted { ctx.delete(s) }
            if keep.isEmpty {
                ctx.delete(item)
            } else {
                for (i, s) in keep.enumerated() { s.index = i }
            }
        }
        w.finishedAt = date
        save(ctx)
        // позиции упражнений подряд
        for (i, item) in w.sortedItems.enumerated() where item.position != i { item.position = i }
        save(ctx)
        return true
    }

    /// Удаление по id: записи берутся заново, уже удалённые пропускаются
    /// Тоннаж тренировки, кг: вес × повторы по выполненным подходам (подходы без веса не считаются)
    static func tonnage(_ w: Workout) -> Double {
        w.completedSets.reduce(0) { $0 + max(0, $1.weight ?? 0) * Double($1.reps ?? 0) }
    }

    /// Тоннаж по завершённым тренировкам шаблона на одном периоде, в тоннах, по возрастанию даты.
    /// Тренировки с нулевым тоннажем (только упражнения без веса) пропускаются
    static func tonnageSeries(template: WorkoutTemplate, period: Period) -> [ChartPoint] {
        template.finishedWorkouts
            .filter { !$0.isDeleted && $0.period == period }
            .compactMap { w in
                let t = tonnage(w)
                return t > 0 ? ChartPoint(date: w.startedAt, value: t / 1000, sets: []) : nil
            }
    }

    static func deleteWorkouts(_ ids: [PersistentIdentifier], in ctx: ModelContext) {
        for id in ids {
            var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.persistentModelID == id })
            d.fetchLimit = 1
            if let w = (try? ctx.fetch(d))?.first { ctx.delete(w) }
        }
        save(ctx)
    }

    static func cancel(_ w: Workout, in ctx: ModelContext) {
        ctx.delete(w)
        save(ctx)
    }

    // MARK: итоги и графики

    static func metric(_ s: WorkoutSet, kind: ExerciseKind) -> Double {
        kind == .reps ? Double(s.reps ?? 0) : e1rm(s.weight, s.reps)
    }

    static func summary(_ w: Workout) -> WorkoutSummary {
        let sets = w.completedSets
        let tonnage = sets.reduce(0.0) { $0 + ($1.weight ?? 0) * Double($1.reps ?? 0) }
        var records: [String] = []
        for item in w.sortedItems {
            guard let ex = item.exercise else { continue }
            let mine = item.sets.filter { $0.isCompleted }
            guard let cur = mine.map({ metric($0, kind: ex.kind) }).max() else { continue }
            var prevBest = 0.0
            for other in ex.workoutItems {
                guard let ow = other.workout, ow.finishedAt != nil,
                      ow.persistentModelID != w.persistentModelID, ow.startedAt < w.startedAt else { continue }
                for s in other.sets where s.isCompleted { prevBest = max(prevBest, metric(s, kind: ex.kind)) }
            }
            if prevBest > 0 && cur > prevBest + 1e-9 { records.append(ex.name) }
        }
        let duration = (w.finishedAt ?? .now).timeIntervalSince(w.startedAt)
        return WorkoutSummary(duration: duration, setCount: sets.count, tonnage: tonnage, records: records)
    }

    /// Лучший подход упражнения в каждой завершённой тренировке этого периода (по всей истории, без привязки к шаблону)
    static func series(exercise: Exercise, period: Period, metric m: Metric) -> [ChartPoint] {
        exercise.workoutItems.compactMap { item -> ChartPoint? in
            guard let w = item.workout, w.finishedAt != nil, w.period == period else { return nil }
            let done = item.sortedSets.filter { $0.isCompleted }
            guard !done.isEmpty else { return nil }
            let v: Double
            if exercise.kind == .reps {
                v = Double(done.compactMap(\.reps).max() ?? 0)
            } else if m == .weight {
                v = done.compactMap(\.weight).max() ?? 0
            } else {
                v = done.map { e1rm($0.weight, $0.reps) }.max() ?? 0
            }
            return ChartPoint(date: w.startedAt, value: v, sets: done)
        }
        .sorted { $0.date < $1.date }
    }
}
