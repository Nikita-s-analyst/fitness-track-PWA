import Foundation
import ActivityKit

// Общее для приложения и расширения: данные плашки Live Activity.
// Файл собирается в обе цели (см. project.yml).

struct TrainerActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// light / medium / heavy
        var period: String
        /// Текущее упражнение — первое, где остался невыполненный подход; nil, если всё сделано
        var exercise: String?
        /// Номер текущего подхода в упражнении (с 1) и сколько их всего в нём
        var setNumber: Int
        var setCount: Int
        /// Цель повторов, «6–8»
        var target: String
        /// Прошлый раз для этого подхода на этом периоде, «24 × 6»
        var previous: String?
        /// Выполнено подходов / всего в тренировке
        var done: Int
        var total: Int
    }

    var workoutName: String
    var startedAt: Date
}

extension TrainerActivityAttributes.ContentState {
    var periodTitle: String {
        switch period {
        case "light": return "Лёгкая"
        case "medium": return "Средняя"
        case "heavy": return "Тяжёлая"
        default: return ""
        }
    }
    var progress: Double { total > 0 ? Double(done) / Double(total) : 0 }
}
