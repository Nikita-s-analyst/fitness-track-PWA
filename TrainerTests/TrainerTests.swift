import XCTest
import SwiftData
@testable import Trainer

@MainActor
final class TrainerTests: XCTestCase {
    var container: ModelContainer!
    var ctx: ModelContext { container.mainContext }

    override func setUp() async throws {
        let schema = Schema(allModelTypes)
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        Seed.seedIfNeeded(ctx)
    }

    private func templates() throws -> [WorkoutTemplate] {
        try ctx.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.position)]))
    }
    private func exercise(_ name: String) throws -> Exercise {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<Exercise>()).first { $0.name == name })
    }
    private func complete(_ w: Workout, weight: Double, reps: Int, count: Int = 1) {
        for item in w.sortedItems {
            for s in item.sortedSets.prefix(count) { s.weight = weight; s.reps = reps; s.done = true }
        }
    }

    func testSeedIsIdempotent() throws {
        Seed.seedIfNeeded(ctx)
        XCTAssertEqual(try templates().count, 3)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Exercise>()), Seed.library.count)
        XCTAssertEqual(try templates()[0].sortedItems.count, 7)
        XCTAssertEqual(try templates()[0].sortedItems.first?.exercise?.name, "Жим гантелей лёжа")
    }

    func testE1RM() {
        XCTAssertEqual(e1rm(100, 1), 100)
        XCTAssertEqual(e1rm(30, 12), 42, accuracy: 0.001)
        XCTAssertEqual(e1rm(nil, 10), 0)
        XCTAssertEqual(e1rm(20, 0), 0)
    }

    func testStartCreatesSetsAndOnlyOneActive() throws {
        let t = try templates()[0]
        let w = WorkoutService.start(template: t, in: ctx)
        XCTAssertEqual(w.sortedItems.count, 7)
        XCTAssertEqual(w.sortedItems[0].sets.count, 3)
        let again = WorkoutService.start(template: try templates()[1], in: ctx)
        XCTAssertEqual(again.persistentModelID, w.persistentModelID, "вторая активная тренировка не создаётся")
    }

    func testFinishDropsIncompleteAndReindexes() throws {
        let w = WorkoutService.start(template: try templates()[0], in: ctx)
        XCTAssertFalse(WorkoutService.finish(w, in: ctx), "пустую тренировку завершить нельзя")
        let first = w.sortedItems[0]
        let sets = first.sortedSets
        sets[1].weight = 22.5; sets[1].reps = 9; sets[1].done = true
        sets[2].weight = 22.5; sets[2].reps = 8; sets[2].done = true
        XCTAssertTrue(WorkoutService.finish(w, in: ctx))
        XCTAssertNotNil(w.finishedAt)
        XCTAssertEqual(w.items.count, 1, "упражнения без подходов удалены")
        XCTAssertEqual(w.items[0].sortedSets.map(\.index), [0, 1])
        XCTAssertEqual(w.items[0].sortedSets.map(\.reps), [9, 8])
        XCTAssertNil(WorkoutService.activeWorkout(in: ctx))
    }

    func testPreviousSetsTakesLatestFinished() throws {
        let t = try templates()[0]
        let w1 = WorkoutService.start(template: t, in: ctx, at: .now.addingTimeInterval(-7 * 86400))
        complete(w1, weight: 20, reps: 10)
        WorkoutService.finish(w1, in: ctx, at: .now.addingTimeInterval(-7 * 86400 + 3600))
        let w2 = WorkoutService.start(template: t, in: ctx, at: .now.addingTimeInterval(-3 * 86400))
        complete(w2, weight: 22.5, reps: 8)
        WorkoutService.finish(w2, in: ctx, at: .now.addingTimeInterval(-3 * 86400 + 3600))
        let cur = WorkoutService.start(template: t, in: ctx)
        let ex = try exercise("Жим гантелей лёжа")
        let prev = try XCTUnwrap(WorkoutService.previousSets(for: ex, excluding: cur))
        XCTAssertEqual(prev.sets.first?.weight, 22.5)
        XCTAssertEqual(prev.sets.first?.reps, 8)
    }

    func testSummaryRecordsAndTonnage() throws {
        let t = try templates()[0]
        let w1 = WorkoutService.start(template: t, in: ctx, at: .now.addingTimeInterval(-86400))
        complete(w1, weight: 20, reps: 10)
        WorkoutService.finish(w1, in: ctx, at: .now.addingTimeInterval(-86400 + 3600))
        let w2 = WorkoutService.start(template: t, in: ctx)
        let first = w2.sortedItems[0].sortedSets[0]
        first.weight = 25; first.reps = 10; first.done = true
        WorkoutService.finish(w2, in: ctx)
        let s = WorkoutService.summary(w2)
        XCTAssertEqual(s.setCount, 1)
        XCTAssertEqual(s.tonnage, 250, accuracy: 0.01)
        XCTAssertEqual(s.records, ["Жим гантелей лёжа"])
    }

    func testSeriesByMetric() throws {
        let t = try templates()[0]
        for (k, (w, r)) in [(20.0, 12), (22.5, 8)].enumerated() {
            let wk = WorkoutService.start(template: t, in: ctx, at: .now.addingTimeInterval(Double(k - 5) * 86400))
            let s = wk.sortedItems[0].sortedSets[0]
            s.weight = w; s.reps = r; s.done = true
            WorkoutService.finish(wk, in: ctx, at: .now.addingTimeInterval(Double(k - 5) * 86400 + 3600))
        }
        let ex = try exercise("Жим гантелей лёжа")
        let byWeight = WorkoutService.series(template: t, exercise: ex, metric: .weight)
        XCTAssertEqual(byWeight.map(\.value), [20, 22.5])
        let by1RM = WorkoutService.series(template: t, exercise: ex, metric: .e1rm)
        XCTAssertEqual(by1RM[0].value, 28, accuracy: 0.01)
        XCTAssertEqual(by1RM[1].value, 28.5, accuracy: 0.01)
    }

    func testRepsExerciseSeries() throws {
        let t = try templates()[1]
        let w = WorkoutService.start(template: t, in: ctx)
        let item = try XCTUnwrap(w.sortedItems.first { $0.exercise?.kind == .reps })
        let s = item.sortedSets[0]; s.reps = 15; s.done = true
        WorkoutService.finish(w, in: ctx)
        let pts = WorkoutService.series(template: t, exercise: try XCTUnwrap(item.exercise), metric: .e1rm)
        XCTAssertEqual(pts.map(\.value), [15])
    }

    func testAddRemoveMoveSets() throws {
        let w = WorkoutService.start(template: try templates()[0], in: ctx)
        let item = w.sortedItems[0]
        WorkoutService.addSet(to: item, in: ctx)
        XCTAssertEqual(item.sortedSets.map(\.index), [0, 1, 2, 3])
        WorkoutService.deleteSet(item.sortedSets[1], in: ctx)
        XCTAssertEqual(item.sortedSets.map(\.index), [0, 1, 2])
        let secondName = w.sortedItems[1].exercise?.name
        WorkoutService.move(item, by: 1, in: ctx)
        XCTAssertEqual(w.sortedItems[0].exercise?.name, secondName)
        let pull = try exercise("Подтягивания")
        WorkoutService.addExercise(pull, to: w, in: ctx)
        WorkoutService.addExercise(pull, to: w, in: ctx)
        XCTAssertEqual(w.items.filter { $0.exercise?.name == "Подтягивания" }.count, 1, "без дублей")
    }

    func testTemplateSaveEditDelete() throws {
        var d = TemplateDraft()
        d.name = "Руки"
        d.items = [DraftItem(exercise: try exercise("Подъём штанги на бицепс"), sets: 4, repMin: 8, repMax: 10)]
        WorkoutService.saveTemplate(d, in: ctx)
        let t = try XCTUnwrap(try templates().first { $0.name == "Руки" })
        XCTAssertEqual(t.position, 3)
        XCTAssertEqual(t.sortedItems.map(\.sets), [4])
        var e = TemplateDraft(t)
        e.name = "Руки 2"
        e.items.append(DraftItem(exercise: try exercise("Разгибания с канатом вниз")))
        WorkoutService.saveTemplate(e, in: ctx)
        XCTAssertEqual(t.name, "Руки 2")
        XCTAssertEqual(t.sortedItems.count, 2)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<TemplateExercise>()), 21 + 2, "старые строки шаблона удалены")
        let w = WorkoutService.start(template: t, in: ctx)
        complete(w, weight: 10, reps: 10)
        WorkoutService.finish(w, in: ctx)
        WorkoutService.deleteTemplate(t, in: ctx)
        XCTAssertEqual(try templates().count, 3)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 1, "история остаётся")
    }

    func testDemoAddDeleteKeepsRealWorkouts() throws {
        let w = WorkoutService.start(template: try templates()[0], in: ctx)
        complete(w, weight: 20, reps: 10)
        WorkoutService.finish(w, in: ctx)
        Seed.addDemo(ctx)
        XCTAssertTrue(Seed.hasDemo(ctx))
        XCTAssertGreaterThan(try ctx.fetchCount(FetchDescriptor<Workout>()), 15)
        _ = Seed.deleteDemo(ctx)
        XCTAssertFalse(Seed.hasDemo(ctx))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 1)
    }

    func testBackupRoundTrip() throws {
        Seed.addDemo(ctx)
        let counts = { [
            try self.ctx.fetchCount(FetchDescriptor<Exercise>()),
            try self.ctx.fetchCount(FetchDescriptor<WorkoutTemplate>()),
            try self.ctx.fetchCount(FetchDescriptor<TemplateExercise>()),
            try self.ctx.fetchCount(FetchDescriptor<Workout>()),
            try self.ctx.fetchCount(FetchDescriptor<WorkoutExercise>()),
            try self.ctx.fetchCount(FetchDescriptor<WorkoutSet>())
        ] }
        let before = try counts()
        let data = try Backup.export(ctx)
        let file = try Backup.decode(data)
        try Backup.restore(file, into: ctx)
        XCTAssertEqual(try counts(), before)
        // графики после восстановления строятся так же
        let t = try templates()[0]
        XCTAssertFalse(WorkoutService.series(template: t, exercise: try exercise("Жим гантелей лёжа"), metric: .e1rm).isEmpty)
    }

    func testImportFromOldWebVersion() throws {
        let json = """
        {"app":"fitness-track-pwa","version":1,"exportedAt":"2026-12-05T20:00:00.000Z",
         "exercises":[{"id":1,"name":"Жим","group":"Грудь","kind":"weight"},{"id":2,"name":"Подтягивания","group":"Спина","kind":"reps"}],
         "templates":[{"id":1,"name":"День A","position":0}],
         "templateExercises":[{"id":1,"templateId":1,"exerciseId":1,"position":0,"sets":3,"repMin":6,"repMax":10}],
         "workouts":[{"id":5,"templateId":1,"name":"День A","startedAt":1764950000000,"finishedAt":1764953600000,"weekType":null,"demo":true}],
         "workoutExercises":[{"id":9,"workoutId":5,"exerciseId":1,"position":0,"sets":3,"repMin":6,"repMax":10}],
         "sets":[{"id":1,"workoutId":5,"exerciseId":1,"index":0,"weight":22.5,"reps":9,"done":true},
                 {"id":2,"workoutId":5,"exerciseId":1,"index":1,"weight":null,"reps":null,"done":false}]}
        """
        let f = try Backup.decode(Data(json.utf8))
        try Backup.restore(f, into: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Exercise>()), 2)
        let w = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Workout>()).first)
        XCTAssertTrue(w.isDemo)
        XCTAssertEqual(w.template?.name, "День A")
        XCTAssertEqual(w.completedSets.map(\.weight), [22.5])
    }

    func testBadBackupRejected() {
        XCTAssertThrowsError(try Backup.decode(Data("not json".utf8)))
        XCTAssertThrowsError(try Backup.decode(Data(#"{"foo":1}"#.utf8)))
        let newer = #"{"app":"fitness-track-pwa","version":99,"exportedAt":"","exercises":[],"templates":[],"templateExercises":[],"workouts":[],"workoutExercises":[],"sets":[]}"#
        XCTAssertThrowsError(try Backup.decode(Data(newer.utf8))) { XCTAssertEqual($0 as? BackupError, .tooNew) }
    }

    func testCancelDeletesEverything() throws {
        let w = WorkoutService.start(template: try templates()[0], in: ctx)
        WorkoutService.cancel(w, in: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutExercise>()), 0)
    }

    func testNumberParsing() {
        XCTAssertEqual(SetRow.parse("27,5"), 27.5)
        XCTAssertEqual(SetRow.parse("30"), 30)
        XCTAssertNil(SetRow.parse("-5"))
        XCTAssertNil(SetRow.parse("abc"))
        XCTAssertEqual(Fmt.num(1250, digits: 2), "1250")
    }
}
