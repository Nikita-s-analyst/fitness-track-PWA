import Foundation
import SwiftData

// Модель данных (SwiftData):
//   Exercise          — справочник упражнений
//   WorkoutTemplate   — шаблон тренировки
//   TemplateExercise  — упражнение в шаблоне (порядок, подходы, диапазон повторов)
//   Workout           — проведённая тренировка (finishedAt == nil → идёт сейчас)
//   WorkoutExercise   — упражнение в тренировке
//   WorkoutSet        — подход (вес, повторы, выполнен)

enum ExerciseKind: String, Codable, CaseIterable {
    case weight   // вес × повторы
    case reps     // только повторы (свой вес)
}

/// Периоды жёстко зашиты: лёгкая, средняя, тяжёлая неделя
enum Period: String, Codable, CaseIterable, Identifiable {
    case light, medium, heavy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .light: return "Лёгкая"
        case .medium: return "Средняя"
        case .heavy: return "Тяжёлая"
        }
    }
}

enum Metric: String, CaseIterable, Identifiable {
    case e1rm, weight
    var id: String { rawValue }
    var title: String { self == .e1rm ? "Расч. 1ПМ" : "Вес" }
}

@Model
final class Exercise {
    var name: String
    var group: String
    var kindRaw: String
    // из справочника: основная мышца, тип (compound/isolation), оборудование — для подбора аналогов
    var muscle: String?
    var mechanic: String?
    var equipment: String?
    @Relationship(deleteRule: .nullify, inverse: \TemplateExercise.exercise) var templateItems: [TemplateExercise] = []
    @Relationship(deleteRule: .nullify, inverse: \WorkoutExercise.exercise) var workoutItems: [WorkoutExercise] = []

    init(name: String, group: String, kind: ExerciseKind) {
        self.name = name
        self.group = group
        self.kindRaw = kind.rawValue
    }

    var kind: ExerciseKind { ExerciseKind(rawValue: kindRaw) ?? .weight }
}

@Model
final class WorkoutTemplate {
    var name: String
    var position: Int
    @Relationship(deleteRule: .cascade, inverse: \TemplateExercise.template) var items: [TemplateExercise] = []
    @Relationship(deleteRule: .nullify, inverse: \Workout.template) var workouts: [Workout] = []

    init(name: String, position: Int) {
        self.name = name
        self.position = position
    }

    var sortedItems: [TemplateExercise] { items.sorted { $0.position < $1.position } }
    var finishedWorkouts: [Workout] { workouts.filter { $0.finishedAt != nil }.sorted { $0.startedAt < $1.startedAt } }
    var lastDoneAt: Date? { finishedWorkouts.last?.startedAt }
}

/// Диапазон повторов
struct RepRange: Codable, Equatable {
    var min: Int
    var max: Int
    var text: String { "\(min)–\(max)" }
}

@Model
final class TemplateExercise {
    var position: Int
    var sets: Int
    // свой диапазон повторов на каждый период
    var lightMin: Int = 10
    var lightMax: Int = 12
    var mediumMin: Int = 8
    var mediumMax: Int = 10
    var heavyMin: Int = 6
    var heavyMax: Int = 8
    var exercise: Exercise?
    var template: WorkoutTemplate?

    init(position: Int, sets: Int, ranges: [Period: RepRange]) {
        self.position = position
        self.sets = sets
        for (p, r) in ranges { setRange(r, for: p) }
    }

    func range(for p: Period) -> RepRange {
        switch p {
        case .light: return RepRange(min: lightMin, max: lightMax)
        case .medium: return RepRange(min: mediumMin, max: mediumMax)
        case .heavy: return RepRange(min: heavyMin, max: heavyMax)
        }
    }

    func setRange(_ r: RepRange, for p: Period) {
        switch p {
        case .light: lightMin = r.min; lightMax = r.max
        case .medium: mediumMin = r.min; mediumMax = r.max
        case .heavy: heavyMin = r.min; heavyMax = r.max
        }
    }

    var ranges: [Period: RepRange] { Dictionary(uniqueKeysWithValues: Period.allCases.map { ($0, range(for: $0)) }) }
}

@Model
final class Workout {
    var name: String
    var startedAt: Date
    var finishedAt: Date?
    var weekType: String?      // период: light / medium / heavy
    var isDemo: Bool = false
    /// позиции упражнений шаблона, убранных из этой тренировки
    var removedPositions: [Int] = []
    var template: WorkoutTemplate?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout) var items: [WorkoutExercise] = []

    init(name: String, startedAt: Date = .now) {
        self.name = name
        self.startedAt = startedAt
    }

    var sortedItems: [WorkoutExercise] { items.sorted { $0.position < $1.position } }
    var completedSets: [WorkoutSet] { items.flatMap { $0.sets }.filter { $0.isCompleted } }
    var period: Period? {
        get { weekType.flatMap(Period.init(rawValue:)) }
        set { weekType = newValue?.rawValue }
    }
}

@Model
final class WorkoutExercise {
    var position: Int
    var repMin: Int
    var repMax: Int
    /// позиция в шаблоне, из которой пришло упражнение (nil — добавлено по ходу тренировки)
    var sourcePosition: Int?
    var exercise: Exercise?
    var workout: Workout?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutSet.item) var sets: [WorkoutSet] = []

    init(position: Int, repMin: Int, repMax: Int) {
        self.position = position
        self.repMin = repMin
        self.repMax = repMax
    }

    var sortedSets: [WorkoutSet] { sets.sorted { $0.index < $1.index } }
}

@Model
final class WorkoutSet {
    var index: Int
    var weight: Double?
    var reps: Int?
    var done: Bool
    var item: WorkoutExercise?

    init(index: Int, weight: Double? = nil, reps: Int? = nil, done: Bool = false) {
        self.index = index
        self.weight = weight
        self.reps = reps
        self.done = done
    }

    var isCompleted: Bool { done && (reps ?? 0) > 0 }
}

/// Нормализация названий для сопоставления: регистр, лишние пробелы, ё = е
func normalizedName(_ s: String) -> String {
    s.lowercased()
        .replacingOccurrences(of: "ё", with: "е")
        .split(whereSeparator: { $0.isWhitespace })
        .joined(separator: " ")
}

/// Расчётный 1ПМ по формуле Эпли: вес × (1 + повторы/30)
func e1rm(_ weight: Double?, _ reps: Int?) -> Double {
    guard let w = weight, let r = reps, w > 0, r > 0 else { return 0 }
    return r == 1 ? w : w * (1 + Double(r) / 30)
}

let allModelTypes: [any PersistentModel.Type] = [
    Exercise.self, WorkoutTemplate.self, TemplateExercise.self,
    Workout.self, WorkoutExercise.self, WorkoutSet.self, BodyEntry.self
]
