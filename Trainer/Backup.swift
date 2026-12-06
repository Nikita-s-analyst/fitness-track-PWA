import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// Формат бэкапа совпадает с экспортом из старой веб-версии:
// все таблицы плоскими массивами со связями по id. Поэтому старый JSON можно импортировать сюда.

struct BackupFile: Codable {
    var app: String = "fitness-track-pwa"
    var version: Int = Backup.currentVersion
    var exportedAt: String = ISO8601DateFormatter().string(from: .now)
    var exercises: [BExercise] = []
    var templates: [BTemplate] = []
    var templateExercises: [BTemplateExercise] = []
    var workouts: [BWorkout] = []
    var workoutExercises: [BWorkoutExercise] = []
    var sets: [BSet] = []
    var body: [BBody]? = []
}
struct BBody: Codable { var date: Double; var metric: String; var value: Double; var demo: Bool? }
struct BExercise: Codable { var id: Int; var name: String; var group: String; var kind: String }
struct BTemplate: Codable { var id: Int; var name: String; var position: Int }
/// v1 (веб-версия): один диапазон repMin/repMax. v2: свой диапазон на каждый период.
struct BTemplateExercise: Codable {
    var id: Int?; var templateId: Int; var exerciseId: Int; var position: Int; var sets: Int
    var repMin: Int?; var repMax: Int?
    var lightMin: Int?; var lightMax: Int?; var mediumMin: Int?; var mediumMax: Int?; var heavyMin: Int?; var heavyMax: Int?

    func ranges() -> [Period: RepRange] {
        let lo = repMin ?? 8, hi = repMax ?? 12
        return [.light: RepRange(min: lightMin ?? lo, max: lightMax ?? hi),
                .medium: RepRange(min: mediumMin ?? lo, max: mediumMax ?? hi),
                .heavy: RepRange(min: heavyMin ?? lo, max: heavyMax ?? hi)]
    }
}
struct BWorkout: Codable { var id: Int; var templateId: Int?; var name: String; var startedAt: Double; var finishedAt: Double?; var weekType: String?; var demo: Bool? }
struct BWorkoutExercise: Codable { var id: Int?; var workoutId: Int; var exerciseId: Int; var position: Int; var sets: Int?; var repMin: Int; var repMax: Int }
struct BSet: Codable { var id: Int?; var workoutId: Int; var exerciseId: Int; var index: Int; var weight: Double?; var reps: Int?; var done: Bool }

enum BackupError: LocalizedError {
    case notBackup, tooNew
    var errorDescription: String? {
        switch self {
        case .notBackup: return "Это не файл бэкапа трекера"
        case .tooNew: return "Бэкап из более новой версии приложения"
        }
    }
}

enum Backup {
    static let ms = 1000.0
    static let currentVersion = 2

    static func export(_ ctx: ModelContext) throws -> Data {
        var f = BackupFile()
        let exercises = try ctx.fetch(FetchDescriptor<Exercise>())
        let templates = try ctx.fetch(FetchDescriptor<WorkoutTemplate>())
        let workouts = try ctx.fetch(FetchDescriptor<Workout>())
        var exId: [PersistentIdentifier: Int] = [:]
        var tId: [PersistentIdentifier: Int] = [:]
        for (i, e) in exercises.enumerated() {
            exId[e.persistentModelID] = i + 1
            f.exercises.append(BExercise(id: i + 1, name: e.name, group: e.group, kind: e.kindRaw))
        }
        var teN = 0
        for (i, t) in templates.enumerated() {
            tId[t.persistentModelID] = i + 1
            f.templates.append(BTemplate(id: i + 1, name: t.name, position: t.position))
            for x in t.sortedItems {
                guard let e = x.exercise, let eid = exId[e.persistentModelID] else { continue }
                teN += 1
                f.templateExercises.append(BTemplateExercise(
                    id: teN, templateId: i + 1, exerciseId: eid, position: x.position, sets: x.sets,
                    repMin: x.mediumMin, repMax: x.mediumMax,
                    lightMin: x.lightMin, lightMax: x.lightMax, mediumMin: x.mediumMin, mediumMax: x.mediumMax,
                    heavyMin: x.heavyMin, heavyMax: x.heavyMax))
            }
        }
        var weN = 0, sN = 0
        for (i, w) in workouts.enumerated() {
            let wid = i + 1
            f.workouts.append(BWorkout(id: wid, templateId: w.template.flatMap { tId[$0.persistentModelID] }, name: w.name,
                                       startedAt: w.startedAt.timeIntervalSince1970 * ms,
                                       finishedAt: w.finishedAt.map { $0.timeIntervalSince1970 * ms },
                                       weekType: w.weekType, demo: w.isDemo ? true : nil))
            for item in w.sortedItems {
                guard let e = item.exercise, let eid = exId[e.persistentModelID] else { continue }
                weN += 1
                f.workoutExercises.append(BWorkoutExercise(id: weN, workoutId: wid, exerciseId: eid, position: item.position, sets: item.sets.count, repMin: item.repMin, repMax: item.repMax))
                for s in item.sortedSets {
                    sN += 1
                    f.sets.append(BSet(id: sN, workoutId: wid, exerciseId: eid, index: s.index, weight: s.weight, reps: s.reps, done: s.done))
                }
            }
        }
        f.body = try ctx.fetch(FetchDescriptor<BodyEntry>()).sorted { $0.date < $1.date }.map {
            BBody(date: $0.date.timeIntervalSince1970 * ms, metric: $0.metricRaw, value: $0.value, demo: $0.isDemo ? true : nil)
        }
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(f)
    }

    static func decode(_ data: Data) throws -> BackupFile {
        let f: BackupFile
        do { f = try JSONDecoder().decode(BackupFile.self, from: data) } catch { throw BackupError.notBackup }
        guard f.app == "fitness-track-pwa" else { throw BackupError.notBackup }
        guard f.version <= currentVersion else { throw BackupError.tooNew }
        return f
    }

    /// Полная замена данных содержимым бэкапа
    static func restore(_ f: BackupFile, into ctx: ModelContext) throws {
        // удаляем по одной записи: пакетное удаление SwiftData ненадёжно при наличии связей
        for w in try ctx.fetch(FetchDescriptor<Workout>()) { ctx.delete(w) }
        for t in try ctx.fetch(FetchDescriptor<WorkoutTemplate>()) { ctx.delete(t) }
        try ctx.save()
        for e in try ctx.fetch(FetchDescriptor<Exercise>()) { ctx.delete(e) }
        for b in try ctx.fetch(FetchDescriptor<BodyEntry>()) { ctx.delete(b) }
        try ctx.save()

        var ex: [Int: Exercise] = [:]
        for b in f.exercises {
            let e = Exercise(name: b.name, group: b.group, kind: ExerciseKind(rawValue: b.kind) ?? .weight)
            ctx.insert(e); ex[b.id] = e
        }
        var tpl: [Int: WorkoutTemplate] = [:]
        for b in f.templates {
            let t = WorkoutTemplate(name: b.name, position: b.position)
            ctx.insert(t); tpl[b.id] = t
        }
        for b in f.templateExercises {
            let te = TemplateExercise(position: b.position, sets: b.sets, ranges: b.ranges())
            ctx.insert(te)
            te.exercise = ex[b.exerciseId]
            te.template = tpl[b.templateId]
        }
        var wk: [Int: Workout] = [:]
        for b in f.workouts {
            let w = Workout(name: b.name, startedAt: Date(timeIntervalSince1970: b.startedAt / ms))
            ctx.insert(w)
            w.finishedAt = b.finishedAt.map { Date(timeIntervalSince1970: $0 / ms) }
            w.weekType = b.weekType
            w.isDemo = b.demo ?? false
            w.template = b.templateId.flatMap { tpl[$0] }
            wk[b.id] = w
        }
        // упражнение тренировки ищем по паре (тренировка, упражнение)
        var items: [String: WorkoutExercise] = [:]
        for b in f.workoutExercises {
            let item = WorkoutExercise(position: b.position, repMin: b.repMin, repMax: b.repMax)
            ctx.insert(item)
            item.exercise = ex[b.exerciseId]
            item.workout = wk[b.workoutId]
            items["\(b.workoutId)-\(b.exerciseId)"] = item
        }
        for b in f.sets {
            guard let item = items["\(b.workoutId)-\(b.exerciseId)"] else { continue }
            let s = WorkoutSet(index: b.index, weight: b.weight, reps: b.reps, done: b.done)
            ctx.insert(s)
            s.item = item
        }
        for b in f.body ?? [] where BodyMetric(rawValue: b.metric) != nil {
            let e = BodyEntry(date: Date(timeIntervalSince1970: b.date / ms), metric: BodyMetric(rawValue: b.metric)!, value: b.value)
            ctx.insert(e)
            e.isDemo = b.demo ?? false
        }
        try ctx.save()
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
