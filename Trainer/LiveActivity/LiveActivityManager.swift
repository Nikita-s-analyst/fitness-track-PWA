import Foundation
import ActivityKit
import UIKit

/// Плашка тренировки на экране блокировки и в Dynamic Island.
/// Тренировка идёт — плашка есть и обновляется по подходам; завершена или отменена — исчезает.
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()
    /// Последняя ошибка запуска — для диагностики в «Ещё»
    private(set) var lastError: String?

    var statusText: String {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return "выключены в настройках" }
        if let lastError { return "ошибка: \(lastError)" }
        return Activity<TrainerActivityAttributes>.activities.isEmpty ? "включены, плашки нет" : "плашка показана"
    }

    /// Привести плашки в соответствие с текущей тренировкой (nil — тренировки нет)
    func sync(_ workout: Workout?) {
        guard !LaunchArgs.isUITest else { return }
        let running = Activity<TrainerActivityAttributes>.activities
        guard let workout, workout.finishedAt == nil, !workout.isDeleted else {
            for a in running { Task { await a.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        let content = ActivityContent(state: Self.state(for: workout), staleDate: nil)
        let started = workout.startedAt

        for a in running where abs(a.attributes.startedAt.timeIntervalSince(started)) > 1 {
            Task { await a.end(nil, dismissalPolicy: .immediate) }
        }
        if let same = running.first(where: { abs($0.attributes.startedAt.timeIntervalSince(started)) <= 1 }) {
            Task { await same.update(content) }
            return
        }
        // Запустить плашку можно только из открытого приложения; из фона — при следующем открытии
        guard UIApplication.shared.applicationState == .active,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        do {
            _ = try Activity.request(attributes: TrainerActivityAttributes(workoutName: workout.name, startedAt: started),
                                     content: content, pushType: nil)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    /// Строка-«отпечаток» тренировки: меняется, когда плашку пора обновить
    static func signature(_ w: Workout?) -> String {
        guard let w, w.finishedAt == nil, !w.isDeleted else { return "" }
        let sets = w.sortedItems.map { item in
            (item.exercise?.name ?? "") + ":" + item.sortedSets.map { $0.isCompleted ? "1" : "0" }.joined()
        }
        return "\(w.startedAt.timeIntervalSince1970)|\(w.period?.rawValue ?? "")|" + sets.joined(separator: ",")
    }

    static func state(for w: Workout) -> TrainerActivityAttributes.ContentState {
        let items = w.sortedItems
        let total = items.reduce(0) { $0 + $1.sets.count }
        let done = w.completedSets.count
        let period = w.period?.rawValue ?? ""
        for item in items {
            let sets = item.sortedSets
            guard let i = sets.firstIndex(where: { !$0.isCompleted }) else { continue }
            let prev = WorkoutService.previousSets(for: item.exercise, period: w.period, excluding: w)
            let kind = item.exercise?.kind ?? .weight
            let prevText = prev.flatMap { $0.sets.indices.contains(i) ? Fmt.set($0.sets[i], kind: kind) : $0.sets.last.map { Fmt.set($0, kind: kind) } }
            return .init(period: period, exercise: item.exercise?.name ?? "Упражнение",
                         setNumber: i + 1, setCount: sets.count,
                         target: "\(item.repMin)–\(item.repMax)", previous: prevText,
                         done: done, total: total)
        }
        return .init(period: period, exercise: nil, setNumber: 0, setCount: 0, target: "", previous: nil, done: done, total: total)
    }
}
