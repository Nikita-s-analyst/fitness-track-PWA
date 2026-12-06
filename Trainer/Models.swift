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

@Model
final class TemplateExercise {
    var position: Int
    var sets: Int
    var repMin: Int
    var repMax: Int
    var exercise: Exercise?
    var template: WorkoutTemplate?

    init(position: Int, sets: Int, repMin: Int, repMax: Int) {
        self.position = position
        self.sets = sets
        self.repMin = repMin
        self.repMax = repMax
    }
}

@Model
final class Workout {
    var name: String
    var startedAt: Date
    var finishedAt: Date?
    var weekType: String?      // под будущую периодизацию
    var isDemo: Bool = false
    var template: WorkoutTemplate?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout) var items: [WorkoutExercise] = []

    init(name: String, startedAt: Date = .now) {
        self.name = name
        self.startedAt = startedAt
    }

    var sortedItems: [WorkoutExercise] { items.sorted { $0.position < $1.position } }
    var completedSets: [WorkoutSet] { items.flatMap { $0.sets }.filter { $0.isCompleted } }
}

@Model
final class WorkoutExercise {
    var position: Int
    var repMin: Int
    var repMax: Int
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

/// Расчётный 1ПМ по формуле Эпли: вес × (1 + повторы/30)
func e1rm(_ weight: Double?, _ reps: Int?) -> Double {
    guard let w = weight, let r = reps, w > 0, r > 0 else { return 0 }
    return r == 1 ? w : w * (1 + Double(r) / 30)
}

let allModelTypes: [any PersistentModel.Type] = [
    Exercise.self, WorkoutTemplate.self, TemplateExercise.self,
    Workout.self, WorkoutExercise.self, WorkoutSet.self
]
