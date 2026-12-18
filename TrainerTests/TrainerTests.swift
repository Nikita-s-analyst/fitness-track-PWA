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

    // MARK: helpers

    private func templates() throws -> [WorkoutTemplate] {
        try ctx.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.position)]))
    }
    private func exercise(_ name: String) throws -> Exercise {
        try XCTUnwrap(try ctx.fetch(FetchDescriptor<Exercise>()).first { $0.name == name })
    }
    /// Провести и завершить тренировку: первый подход каждого упражнения = weight × reps
    @discardableResult
    private func done(_ t: WorkoutTemplate?, _ period: Period, daysAgo: Double, weight: Double, reps: Int, onlyFirst: Bool = false) -> Workout {
        let at = Date.now.addingTimeInterval(-daysAgo * 86400)
        let w = WorkoutService.start(template: t, period: period, in: ctx, at: at)
        for item in (onlyFirst ? Array(w.sortedItems.prefix(1)) : w.sortedItems) {
            let s = item.sortedSets[0]
            s.weight = weight; s.reps = reps; s.done = true
        }
        WorkoutService.finish(w, in: ctx, at: at.addingTimeInterval(3600))
        return w
    }
    private func data(_ json: String) -> Data { Data(json.utf8) }
    private func issues(_ json: String) -> [ProgramIssue] {
        if case .failed(let i) = ProgramImport.check(data(json), in: ctx) { return i }
        return []
    }
    private func plan(_ json: String) throws -> ProgramPlan {
        switch ProgramImport.check(data(json), in: ctx) {
        case .ok(let p): return p
        case .failed(let i): XCTFail("ожидался успешный разбор, а ошибки: \(i.map { $0.place + ": " + $0.message })"); throw CancellationError()
        }
    }
    private func program(_ exercisesJSON: String, template: String = "День A — грудь/спина") -> String {
        """
        {"format":"trainer-program","version":1,"templates":[{"name":"\(template)","exercises":[\(exercisesJSON)]}]}
        """
    }
    private let bench = #"{"name":"Жим гантелей лёжа","sets":4,"reps":{"light":[12,15],"medium":[9,11],"heavy":[5,7]}}"#

    // MARK: базовое

    func testSeedIsIdempotentAndHasPeriodRanges() throws {
        Seed.seedIfNeeded(ctx)
        XCTAssertEqual(try templates().count, 3)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Exercise>()), Seed.library.count)
        let first = try XCTUnwrap(try templates()[0].sortedItems.first)
        XCTAssertEqual(first.exercise?.name, "Жим гантелей лёжа")
        XCTAssertEqual(first.range(for: .medium), RepRange(min: 6, max: 10))
        XCTAssertEqual(first.range(for: .light), RepRange(min: 8, max: 12))
        XCTAssertEqual(first.range(for: .heavy), RepRange(min: 4, max: 8))
    }

    func testE1RM() {
        XCTAssertEqual(e1rm(100, 1), 100)
        XCTAssertEqual(e1rm(30, 12), 42, accuracy: 0.001)
        XCTAssertEqual(e1rm(nil, 10), 0)
        XCTAssertEqual(e1rm(20, 0), 0)
    }

    func testNormalizedName() {
        XCTAssertEqual(normalizedName("  Жим  гантелей  ЛЁЖА "), normalizedName("жим гантелей лежа"))
        XCTAssertNotEqual(normalizedName("Жим гантелей лёжа"), normalizedName("Жим гантелей горизонтальный"))
    }

    // MARK: периоды

    func testStartUsesPeriodRangeAndStoresPeriod() throws {
        let t = try templates()[0]
        let w = WorkoutService.start(template: t, period: .heavy, in: ctx)
        XCTAssertEqual(w.period, .heavy)
        let item = w.sortedItems[0]
        XCTAssertEqual(item.repMin, t.sortedItems[0].range(for: .heavy).min)
        XCTAssertEqual(item.repMax, t.sortedItems[0].range(for: .heavy).max)
        XCTAssertEqual(item.sets.count, t.sortedItems[0].sets, "подходы одинаковые для всех периодов")
        let again = WorkoutService.start(template: try templates()[1], period: .light, in: ctx)
        XCTAssertEqual(again.persistentModelID, w.persistentModelID, "вторая активная тренировка не создаётся")
    }

    func testPreviousSetsOnlyFromSamePeriod() throws {
        let t = try templates()[0]
        done(t, .heavy, daysAgo: 10, weight: 30, reps: 6)
        done(t, .light, daysAgo: 3, weight: 20, reps: 12)
        let ex = try exercise("Жим гантелей лёжа")
        XCTAssertEqual(WorkoutService.previousSets(for: ex, period: .heavy, excluding: nil)?.sets.first?.weight, 30)
        XCTAssertEqual(WorkoutService.previousSets(for: ex, period: .light, excluding: nil)?.sets.first?.weight, 20)
        XCTAssertNil(WorkoutService.previousSets(for: ex, period: .medium, excluding: nil), "нет истории на периоде — пусто")
    }

    func testPreviousSetsTakesLatestOnPeriod() throws {
        let t = try templates()[0]
        done(t, .medium, daysAgo: 14, weight: 20, reps: 10)
        done(t, .medium, daysAgo: 7, weight: 22.5, reps: 8)
        let cur = WorkoutService.start(template: t, period: .medium, in: ctx)
        let prev = try XCTUnwrap(WorkoutService.previousSets(for: try exercise("Жим гантелей лёжа"), period: .medium, excluding: cur))
        XCTAssertEqual(prev.sets.first?.weight, 22.5)
    }

    func testPreviousSetsSurviveTemplateDeletionAndWorkAcrossTemplates() throws {
        let t = try templates()[0]
        done(t, .heavy, daysAgo: 5, weight: 50, reps: 6, onlyFirst: true)
        WorkoutService.deleteTemplate(t, in: ctx)
        // новая программа с тем же упражнением
        var d = TemplateDraft()
        d.name = "Новая программа"
        d.items = [DraftItem(exercise: try exercise("Жим гантелей лёжа"))]
        WorkoutService.saveTemplate(d, in: ctx)
        let nt = try XCTUnwrap(try templates().first { $0.name == "Новая программа" })
        let w = WorkoutService.start(template: nt, period: .heavy, in: ctx)
        let prev = WorkoutService.previousSets(for: w.sortedItems[0].exercise, period: .heavy, excluding: w)
        XCTAssertEqual(prev?.sets.first?.weight, 50, "вес с тяжёлой недели подтянулся из удалённой программы")
        XCTAssertNil(WorkoutService.previousSets(for: w.sortedItems[0].exercise, period: .light, excluding: w))
    }

    func testSeriesPerPeriodAcrossTemplates() throws {
        let a = try templates()[0], c = try templates()[2]
        done(a, .heavy, daysAgo: 20, weight: 20, reps: 8, onlyFirst: true)       // жим лёжа в A
        done(a, .light, daysAgo: 15, weight: 16, reps: 12, onlyFirst: true)
        done(a, .heavy, daysAgo: 6, weight: 22.5, reps: 8, onlyFirst: true)
        // жим на наклонной есть и в A (3-м), и в C (2-м)
        let incline = try exercise("Жим гантелей на наклонной")
        let wc = WorkoutService.start(template: c, period: .heavy, in: ctx, at: .now.addingTimeInterval(-2 * 86400))
        let item = try XCTUnwrap(wc.items.first { $0.exercise?.name == incline.name })
        item.sortedSets[0].weight = 18; item.sortedSets[0].reps = 8; item.sortedSets[0].done = true
        WorkoutService.finish(wc, in: ctx)

        let bench = try exercise("Жим гантелей лёжа")
        XCTAssertEqual(WorkoutService.series(exercise: bench, period: .heavy, metric: .weight).map(\.value), [20, 22.5])
        XCTAssertEqual(WorkoutService.series(exercise: bench, period: .light, metric: .weight).map(\.value), [16])
        XCTAssertTrue(WorkoutService.series(exercise: bench, period: .medium, metric: .weight).isEmpty)
        XCTAssertEqual(WorkoutService.series(exercise: incline, period: .heavy, metric: .weight).map(\.value), [18], "из шаблона C тоже попадает")
        XCTAssertEqual(WorkoutService.series(exercise: bench, period: .heavy, metric: .e1rm).last?.value ?? 0, 22.5 * (1 + 8.0 / 30), accuracy: 0.01)
    }

    func testRepsExerciseSeries() throws {
        let t = try templates()[1]
        let w = WorkoutService.start(template: t, period: .medium, in: ctx)
        let item = try XCTUnwrap(w.sortedItems.first { $0.exercise?.kind == .reps })
        let s = item.sortedSets[0]; s.reps = 15; s.done = true
        WorkoutService.finish(w, in: ctx)
        XCTAssertEqual(WorkoutService.series(exercise: try XCTUnwrap(item.exercise), period: .medium, metric: .e1rm).map(\.value), [15])
    }

    // MARK: тренировка

    func testFinishDropsIncompleteAndReindexes() throws {
        let w = WorkoutService.start(template: try templates()[0], period: .medium, in: ctx)
        XCTAssertFalse(WorkoutService.finish(w, in: ctx), "пустую тренировку завершить нельзя")
        let sets = w.sortedItems[0].sortedSets
        sets[1].weight = 22.5; sets[1].reps = 9; sets[1].done = true
        sets[2].weight = 22.5; sets[2].reps = 8; sets[2].done = true
        XCTAssertTrue(WorkoutService.finish(w, in: ctx))
        XCTAssertNotNil(w.finishedAt)
        XCTAssertEqual(w.items.count, 1, "упражнения без подходов удалены")
        XCTAssertEqual(w.items[0].sortedSets.map(\.index), [0, 1])
        XCTAssertEqual(w.items[0].sortedSets.map(\.reps), [9, 8])
        XCTAssertNil(WorkoutService.activeWorkout(in: ctx))
    }

    func testTonnageSeriesByPeriod() throws {
        let t = try templates()[0]
        done(t, .heavy, daysAgo: 7, weight: 20, reps: 10, onlyFirst: true)
        done(t, .heavy, daysAgo: 2, weight: 30, reps: 10, onlyFirst: true)
        done(t, .light, daysAgo: 4, weight: 10, reps: 10, onlyFirst: true)
        let heavy = WorkoutService.tonnageSeries(template: t, period: .heavy)
        XCTAssertEqual(heavy.count, 2)
        XCTAssertLessThan(heavy[0].date, heavy[1].date, "по возрастанию даты")
        XCTAssertEqual(heavy[1].value, WorkoutService.tonnage(t.finishedWorkouts.last { $0.period == .heavy }!) / 1000, accuracy: 0.0001)
        XCTAssertEqual(WorkoutService.tonnageSeries(template: t, period: .light).count, 1)
        XCTAssertTrue(WorkoutService.tonnageSeries(template: t, period: .medium).isEmpty)
    }

    func testTonnageIgnoresIncompleteAndBodyweight() throws {
        let w = WorkoutService.start(template: try templates()[0], period: .medium, in: ctx)
        let sets = w.sortedItems[0].sortedSets
        sets[0].weight = 20; sets[0].reps = 10; sets[0].done = true
        sets[1].weight = 20; sets[1].reps = 10; sets[1].done = false
        sets[2].weight = 0; sets[2].reps = 15; sets[2].done = true
        XCTAssertEqual(WorkoutService.tonnage(w), 200, accuracy: 0.01)
    }

    @MainActor
    func testLiveActivityStatePointsAtFirstUnfinishedSet() throws {
        let t = try templates()[0]
        done(t, .heavy, daysAgo: 3, weight: 24, reps: 7)
        let w = WorkoutService.start(template: t, period: .heavy, in: ctx)
        let first = w.sortedItems[0]
        for s in first.sortedSets.prefix(2) { s.weight = 26; s.reps = 8; s.done = true }
        let st = LiveActivityManager.state(for: w)
        XCTAssertEqual(st.period, "heavy")
        XCTAssertEqual(st.exercise, first.exercise?.name)
        XCTAssertEqual(st.setNumber, 3)
        XCTAssertEqual(st.setCount, first.sets.count)
        XCTAssertEqual(st.target, "\(first.repMin)–\(first.repMax)")
        XCTAssertEqual(st.previous, "24 × 7")
        XCTAssertEqual(st.done, 2)
        XCTAssertEqual(st.total, w.items.reduce(0) { $0 + $1.sets.count })
        let sig1 = LiveActivityManager.signature(w)
        first.sortedSets[2].weight = 26; first.sortedSets[2].reps = 6; first.sortedSets[2].done = true
        XCTAssertNotEqual(sig1, LiveActivityManager.signature(w), "отметка подхода меняет отпечаток")
        XCTAssertEqual(LiveActivityManager.state(for: w).exercise, w.sortedItems[1].exercise?.name, "переходит к следующему упражнению")
        XCTAssertEqual(LiveActivityManager.signature(nil), "")
    }

    func testInfoPlistSupportsLiveActivities() {
        XCTAssertEqual(Bundle(for: WorkoutTemplate.self).object(forInfoDictionaryKey: "NSSupportsLiveActivities") as? Bool, true)
        let plugins = Bundle(for: WorkoutTemplate.self).builtInPlugInsURL.flatMap { try? FileManager.default.contentsOfDirectory(atPath: $0.path) } ?? []
        XCTAssertTrue(plugins.contains("TrainerWidget.appex"), "расширение вложено в приложение: \(plugins)")
    }

    func testSummaryRecordsAndTonnage() throws {
        let t = try templates()[0]
        done(t, .medium, daysAgo: 1, weight: 20, reps: 10)
        let w2 = WorkoutService.start(template: t, period: .medium, in: ctx)
        let first = w2.sortedItems[0].sortedSets[0]
        first.weight = 25; first.reps = 10; first.done = true
        WorkoutService.finish(w2, in: ctx)
        let s = WorkoutService.summary(w2)
        XCTAssertEqual(s.setCount, 1)
        XCTAssertEqual(s.tonnage, 250, accuracy: 0.01)
        XCTAssertEqual(s.records, ["Жим гантелей лёжа"])
    }

    func testAddRemoveMoveSets() throws {
        let w = WorkoutService.start(template: try templates()[0], period: .light, in: ctx)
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

    func testCancelDeletesEverything() throws {
        let w = WorkoutService.start(template: try templates()[0], period: .light, in: ctx)
        WorkoutService.cancel(w, in: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutSet>()), 0)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<WorkoutExercise>()), 0)
    }

    func testTemplateSaveEditDelete() throws {
        var d = TemplateDraft()
        d.name = "Руки"
        d.items = [DraftItem(exercise: try exercise("Подъём штанги на бицепс"), sets: 4,
                             ranges: [.light: RepRange(min: 12, max: 15), .medium: RepRange(min: 10, max: 12), .heavy: RepRange(min: 6, max: 8)])]
        WorkoutService.saveTemplate(d, in: ctx)
        let t = try XCTUnwrap(try templates().first { $0.name == "Руки" })
        XCTAssertEqual(t.position, 3)
        XCTAssertEqual(t.sortedItems[0].sets, 4)
        XCTAssertEqual(t.sortedItems[0].range(for: .light), RepRange(min: 12, max: 15))
        XCTAssertEqual(t.sortedItems[0].range(for: .heavy), RepRange(min: 6, max: 8))
        var e = TemplateDraft(t)
        XCTAssertEqual(e.items[0].range(.medium), RepRange(min: 10, max: 12), "черновик берёт диапазоны из шаблона")
        e.name = "Руки 2"
        e.items.append(DraftItem(exercise: try exercise("Разгибания с канатом вниз")))
        WorkoutService.saveTemplate(e, in: ctx)
        XCTAssertEqual(t.name, "Руки 2")
        XCTAssertEqual(t.sortedItems.count, 2)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<TemplateExercise>()), 21 + 2, "старые строки шаблона удалены")
        done(t, .light, daysAgo: 1, weight: 10, reps: 10)
        WorkoutService.deleteTemplate(t, in: ctx)
        XCTAssertEqual(try templates().count, 3)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 1, "история остаётся")
    }

    // MARK: демо

    func testDemoHasAllPeriodsAndDeletesCleanly() throws {
        done(try templates()[0], .medium, daysAgo: 0.5, weight: 20, reps: 10)
        Seed.addDemo(ctx)
        XCTAssertTrue(Seed.hasDemo(ctx))
        let periods = Set(try ctx.fetch(FetchDescriptor<Workout>()).filter(\.isDemo).compactMap(\.period))
        XCTAssertEqual(periods, Set(Period.allCases))
        let bench = try exercise("Жим гантелей лёжа")
        for p in Period.allCases { XCTAssertFalse(WorkoutService.series(exercise: bench, period: p, metric: .e1rm).isEmpty, "\(p)") }
        _ = Seed.deleteDemo(ctx)
        XCTAssertFalse(Seed.hasDemo(ctx))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 1)
        XCTAssertNil(WorkoutService.previousSets(for: bench, period: .heavy, excluding: nil), "демо-веса больше не подтягиваются")
    }

    // MARK: бэкап

    func testBackupRoundTripKeepsPeriods() throws {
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
        let rangesBefore = try templates()[0].sortedItems[0].ranges
        let heavyBefore = WorkoutService.series(exercise: try exercise("Жим гантелей лёжа"), period: .heavy, metric: .weight).map(\.value)
        try Backup.restore(try Backup.decode(try Backup.export(ctx)), into: ctx)
        XCTAssertEqual(try counts(), before)
        XCTAssertEqual(try templates()[0].sortedItems[0].ranges, rangesBefore)
        XCTAssertEqual(WorkoutService.series(exercise: try exercise("Жим гантелей лёжа"), period: .heavy, metric: .weight).map(\.value), heavyBefore)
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
        try Backup.restore(try Backup.decode(data(json)), into: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Exercise>()), 2)
        let w = try XCTUnwrap(try ctx.fetch(FetchDescriptor<Workout>()).first)
        XCTAssertTrue(w.isDemo)
        XCTAssertEqual(w.template?.name, "День A")
        XCTAssertEqual(w.completedSets.map(\.weight), [22.5])
        let te = try XCTUnwrap(try ctx.fetch(FetchDescriptor<TemplateExercise>()).first)
        for p in Period.allCases { XCTAssertEqual(te.range(for: p), RepRange(min: 6, max: 10), "v1: один диапазон на все периоды") }
    }

    func testBadBackupRejected() {
        XCTAssertThrowsError(try Backup.decode(data("not json")))
        XCTAssertThrowsError(try Backup.decode(data(#"{"foo":1}"#)))
        let newer = #"{"app":"fitness-track-pwa","version":99,"exportedAt":"","exercises":[],"templates":[],"templateExercises":[],"workouts":[],"workoutExercises":[],"sets":[]}"#
        XCTAssertThrowsError(try Backup.decode(data(newer))) { XCTAssertEqual($0 as? BackupError, .tooNew) }
    }

    // MARK: импорт программы

    func testProgramImportUpdatesExistingByNameKeepsHistory() throws {
        let t = try templates()[0]
        done(t, .heavy, daysAgo: 3, weight: 50, reps: 6, onlyFirst: true)
        let tplCount = try templates().count
        // то же название шаблона другим регистром, жим через «е»
        let json = program(#"{"name":"жим  гантелей ЛЕЖА","sets":4,"reps":{"light":[12,15],"medium":[9,11],"heavy":[5,7]}},"#
                           + #"{"name":"Новое упражнение","group":"Спина","kind":"reps","sets":2,"reps":{"light":[15,20],"medium":[12,15],"heavy":[8,12]}}"#,
                           template: "день a — грудь/спина")
        let p = try plan(json)
        XCTAssertEqual(p.updatedTemplates.count, 1)
        XCTAssertEqual(p.newTemplates, [])
        XCTAssertEqual(p.newExercises, ["Новое упражнение"])
        XCTAssertEqual(p.untouchedTemplates.count, 2)
        ProgramImport.apply(p, in: ctx)

        XCTAssertEqual(try templates().count, tplCount, "шаблон обновлён, а не создан заново")
        XCTAssertEqual(t.sortedItems.count, 2)
        XCTAssertEqual(t.sortedItems[0].exercise?.name, "Жим гантелей лёжа", "сопоставлен с существующим упражнением")
        XCTAssertEqual(t.sortedItems[0].sets, 4)
        XCTAssertEqual(t.sortedItems[0].range(for: .heavy), RepRange(min: 5, max: 7))
        XCTAssertEqual(t.sortedItems[1].exercise?.kind, .reps)
        XCTAssertEqual(t.sortedItems[1].exercise?.group, "Спина")
        XCTAssertEqual(WorkoutService.previousSets(for: t.sortedItems[0].exercise, period: .heavy, excluding: nil)?.sets.first?.weight, 50,
                       "история весов сохранилась")
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Workout>()), 1)
    }

    func testProgramImportCreatesNewTemplatesAtEnd() throws {
        let p = try plan(program(bench, template: "День D — руки"))
        XCTAssertEqual(p.newTemplates, ["День D — руки"])
        ProgramImport.apply(p, in: ctx)
        let t = try XCTUnwrap(try templates().last)
        XCTAssertEqual(t.name, "День D — руки")
        XCTAssertEqual(t.position, 3)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<Exercise>()), Seed.library.count, "упражнение не задублировалось")
    }

    func testProgramImportValidation() throws {
        func has(_ list: [ProgramIssue], _ part: String, file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertTrue(list.contains { $0.message.contains(part) || $0.place.contains(part) },
                          "нет ошибки «\(part)» среди: \(list.map { $0.place + ": " + $0.message })", file: file, line: line)
        }
        has(issues("not json"), "не JSON")
        has(issues(#"{"format":"x","version":1,"templates":[]}"#), "trainer-program")
        has(issues(#"{"format":"trainer-program","version":2,"templates":[]}"#), "версия")
        has(issues(#"{"format":"trainer-program","version":1}"#), "templates")
        has(issues(#"{"format":"trainer-program","version":1,"templates":[{"name":"A","exercises":[{"name":"X","sets":"3","reps":{}}]}]}"#), "целое число")
        has(issues(program(#"{"name":"X","sets":3,"reps":{"light":[10,12],"medium":[8,10]}}"#)), "heavy")
        has(issues(program(#"{"name":"X","sets":3,"reps":{"light":[12,10],"medium":[8,10],"heavy":[6,8]}}"#)), "«от» больше")
        has(issues(program(#"{"name":"X","sets":3,"reps":{"light":[10],"medium":[8,10],"heavy":[6,8]}}"#)), "два числа")
        has(issues(program(#"{"name":"X","sets":3,"reps":{"light":[10,12],"medium":[8,10],"heavy":[6,8],"тяжёлая":[1,2]}}"#)), "Неизвестный период")
        has(issues(program(#"{"name":"X","sets":0,"reps":{"light":[10,12],"medium":[8,10],"heavy":[6,8]}}"#)), "от 1 до 10")
        has(issues(program(#"{"name":"X","kind":"cardio","sets":3,"reps":{"light":[10,12],"medium":[8,10],"heavy":[6,8]}}"#)), "kind")
        has(issues(program(bench + "," + bench)), "повторяется")
        has(issues(program(#"{"name":"Подтягивания","kind":"weight","sets":3,"reps":{"light":[10,12],"medium":[8,10],"heavy":[6,8]}}"#)), "свой вес")
        has(issues(#"{"format":"trainer-program","version":1,"templates":[{"name":"A","exercises":[\#(bench)]},{"name":" a ","exercises":[\#(bench)]}]}"#), "уже есть в файле")
        has(issues(#"{"format":"trainer-program","version":1,"templates":[{"name":"  ","exercises":[]}]}"#), "Пустое название шаблона")
        // ошибки не меняют данные
        XCTAssertEqual(try templates().count, 3)
    }

    func testProgramExampleFileIsValid() throws {
        // тот же пример, что в docs/program-example.json (сокращённо)
        let json = """
        {"format":"trainer-program","version":1,"templates":[
          {"name":"День A — грудь/спина","exercises":[
            {"name":"Жим гантелей лёжа","group":"Грудь","kind":"weight","sets":3,"reps":{"light":[10,12],"medium":[8,10],"heavy":[6,8]}},
            {"name":"Подъём ног в висе","group":"Пресс","kind":"reps","sets":3,"reps":{"light":[12,15],"medium":[10,12],"heavy":[8,10]}}]}]}
        """
        _ = try plan(json)
    }

    // MARK: профиль

    func testBMIAndLevels() throws {
        XCTAssertEqual(try XCTUnwrap(BodyCalc.bmi(weight: 80, heightCm: 188)), 22.63, accuracy: 0.01)
        XCTAssertEqual(BodyCalc.bmiLevel(22.6).text, "норма")
        XCTAssertEqual(BodyCalc.bmiLevel(27).text, "избыточный вес")
        XCTAssertEqual(BodyCalc.bmiLevel(31).text, "ожирение I ст.")
        XCTAssertEqual(BodyCalc.bmiLevel(17).text, "недостаток веса")
        XCTAssertNil(BodyCalc.bmi(weight: 80, heightCm: 0))
        XCTAssertEqual(try XCTUnwrap(BodyCalc.waistToHeight(waist: 84, heightCm: 188)), 0.4468, accuracy: 0.001)
        XCTAssertEqual(BodyCalc.whtrLevel(0.45).text, "норма")
        XCTAssertEqual(BodyCalc.whtrLevel(0.55).text, "повышенный риск")
    }

    func testNavyBodyFat() throws {
        // 495 / (1.0324 − 0.19077·log10(82−38) + 0.15456·log10(188)) − 450 ≈ 12.46
        XCTAssertEqual(try XCTUnwrap(BodyCalc.navyBodyFat(heightCm: 188, waist: 82, neck: 38)), 12.46, accuracy: 0.05)
        XCTAssertNil(BodyCalc.navyBodyFat(heightCm: 188, waist: 38, neck: 40), "талия меньше шеи — не считается")
    }

    func testBodySaveValidationAndHistory() throws {
        XCTAssertNotNil(BodyCalc.save([.weight: 800], date: .now, in: ctx), "опечатка ловится")
        XCTAssertNotNil(BodyCalc.save([:], date: .now, in: ctx))
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<BodyEntry>()), 0)
        let d0 = Date.now.addingTimeInterval(-20 * 86400), d1 = Date.now.addingTimeInterval(-10 * 86400), d2 = Date.now
        XCTAssertNil(BodyCalc.save([.height: 188, .weight: 82, .waist: 86, .neck: 38], date: d0, in: ctx))
        XCTAssertNil(BodyCalc.save([.weight: 81, .waist: 85], date: d1, in: ctx))
        XCTAssertNil(BodyCalc.save([.weight: 80], date: d2, in: ctx))
        let all = try ctx.fetch(FetchDescriptor<BodyEntry>())
        XCTAssertEqual(BodyCalc.latest(all, .weight), 80)
        XCTAssertEqual(BodyCalc.points(all, .weight).map(\.value), [82, 81, 80])
        XCTAssertEqual(BodyCalc.derived(all, .bmi).count, 3)
        XCTAssertEqual(BodyCalc.derived(all, .waistToHeight).map { ($0.value * 1000).rounded() / 1000 }, [0.457, 0.452])
        let bf = BodyCalc.derived(all, .bodyFat)
        XCTAssertEqual(bf.count, 2, "шея с первого замера используется и для второго")
        XCTAssertGreaterThan(bf[0].value, bf[1].value, "талия уменьшилась — % жира тоже")
    }

    func testRollingAverage() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let pts = [80.0, 82, 81, 90].enumerated().map { BodyPoint(date: base.addingTimeInterval(Double($0.offset) * 3 * 86400), value: $0.element) }
        let avg = BodyCalc.rollingAverage(pts).map(\.value)
        XCTAssertEqual(avg[0], 80)
        XCTAssertEqual(avg[1], 81)          // 80, 82
        XCTAssertEqual(avg[2], 81)          // день 6: окно (−1; 6] → 80, 82, 81
        XCTAssertEqual(avg[3], (82 + 81 + 90) / 3.0, accuracy: 0.001)   // день 9: окно (2; 9]
    }

    func testBodyInBackupAndDemo() throws {
        Seed.addDemo(ctx)
        BodyCalc.save([.weight: 79], date: .now, in: ctx)
        let total = try ctx.fetchCount(FetchDescriptor<BodyEntry>())
        XCTAssertGreaterThan(total, 30)
        try Backup.restore(try Backup.decode(try Backup.export(ctx)), into: ctx)
        XCTAssertEqual(try ctx.fetchCount(FetchDescriptor<BodyEntry>()), total)
        _ = Seed.deleteDemo(ctx)
        let left = try ctx.fetch(FetchDescriptor<BodyEntry>())
        XCTAssertEqual(left.map(\.value), [79], "демо-замеры удалены, мой остался")
        XCTAssertFalse(Seed.hasDemo(ctx))
    }

    // MARK: справочник, поиск, замена

    private func syncCatalog() { Catalog.sync(ctx, force: true) }
    private func allEx() throws -> [Exercise] { try ctx.fetch(FetchDescriptor<Exercise>()) }

    func testCatalogSyncAddsWithoutDuplicatesAndFillsSeed() throws {
        let catalog = Catalog.load()
        XCTAssertGreaterThan(catalog.count, 300, "справочник лежит в приложении")
        syncCatalog(); syncCatalog()
        let all = try allEx()
        let names = all.map { normalizedName($0.name) }
        XCTAssertEqual(names.count, Set(names).count, "нет дублей")
        let seedNames = Set(Seed.library.map { normalizedName($0.0) })
        let catNames = Set(catalog.map { normalizedName($0.name) })
        XCTAssertEqual(all.count, seedNames.union(catNames).count)
        let bench = try exercise("Жим гантелей лёжа")
        XCTAssertEqual(bench.muscle, "Грудь", "упражнения программы получили данные справочника")
        XCTAssertEqual(bench.mechanic, "compound")
        XCTAssertEqual(try exercise("Подтягивания").kind, .reps, "вид существующего не меняется")
    }

    func testSearchByWordsAnyOrderPrefixAndRanking() throws {
        syncCatalog()
        let all = try allEx()
        let r = ExerciseSearch.rank("жим гантел", in: all)
        XCTAssertFalse(r.isEmpty)
        let top = r.prefix(5).map(\.name)
        XCTAssertTrue(top.allSatisfy { normalizedName($0).contains("жим") && normalizedName($0).contains("гантел") }, "сверху — где совпали все слова: \(top)")
        XCTAssertTrue(r.contains { $0.name == "Жим штанги лёжа" }, "совпадение одного слова тоже в выдаче")
        let iAll = try XCTUnwrap(r.firstIndex { $0.name == "Жим гантелей лёжа" })
        let iOne = try XCTUnwrap(r.firstIndex { $0.name == "Жим штанги лёжа" })
        XCTAssertLessThan(iAll, iOne)
        XCTAssertEqual(ExerciseSearch.rank("ГАНТЕЛЕЙ ЖИМ", in: all).first.map { normalizedName($0.name).contains("гантел") }, true, "порядок слов и регистр не важны")
        XCTAssertTrue(ExerciseSearch.rank("лежа", in: all).contains { $0.name == "Жим гантелей лёжа" }, "ё = е")
        XCTAssertTrue(ExerciseSearch.rank("блок", in: all).allSatisfy { normalizedName($0.name).contains("блок") || normalizedName($0.group).hasPrefix("блок") })
        XCTAssertTrue(ExerciseSearch.rank("абракадабра", in: all).isEmpty)
    }

    func testSearchByGroupReturnsWholeGroup() throws {
        syncCatalog()
        let all = try allEx()
        let abs = all.filter { $0.group == "Пресс" }
        let r = ExerciseSearch.rank("Пресс", in: all)
        XCTAssertTrue(Set(abs.map(\.persistentModelID)).isSubset(of: Set(r.map(\.persistentModelID))), "все упражнения группы «Пресс»")
        XCTAssertTrue(r.contains { $0.name == "Подъём ног в висе" }, "даже без слова «пресс» в названии")
        let back = ExerciseSearch.rank("спина", in: all)
        XCTAssertTrue(back.contains { $0.name == "Тяга гантели одной рукой" })
    }

    func testAnalogsSameMuscleRankedByTypeAndEquipment() throws {
        syncCatalog()
        let all = try allEx()
        let bench = try exercise("Жим гантелей лёжа")
        let a = Catalog.analogs(for: bench, among: all, used: [])
        XCTAssertFalse(a.isEmpty)
        XCTAssertTrue(a.allSatisfy { $0.muscle == "Грудь" })
        XCTAssertFalse(a.contains { $0.persistentModelID == bench.persistentModelID })
        XCTAssertEqual(a.first?.mechanic, "compound", "сначала того же типа: база вместо базы")
        let lateral = try exercise("Махи гантелями в стороны")
        XCTAssertTrue(Catalog.analogs(for: lateral, among: all, used: []).allSatisfy { $0.muscle == "Дельты" })
    }

    func testReplaceKeepsSlotAndClearsInput() throws {
        syncCatalog()
        let w = WorkoutService.start(template: try templates()[0], period: .medium, in: ctx)
        let item = w.sortedItems[0]
        item.sortedSets[0].weight = 20; item.sortedSets[0].reps = 10; item.sortedSets[0].done = true
        let n = item.sets.count
        WorkoutService.replace(item, with: try exercise("Жим в тренажёре (Хаммер)"), in: ctx)
        XCTAssertEqual(w.sortedItems[0].exercise?.name, "Жим в тренажёре (Хаммер)")
        XCTAssertEqual(item.sets.count, n)
        XCTAssertTrue(item.sets.allSatisfy { !$0.done && $0.weight == nil })
        // на упражнение, которое уже есть в тренировке, не меняем
        let second = w.sortedItems[1].exercise!
        WorkoutService.replace(item, with: second, in: ctx)
        XCTAssertEqual(w.sortedItems[0].exercise?.name, "Жим в тренажёре (Хаммер)")
    }

    func testTemplateChangeDetectsReplaceAddRemoveAndApplies() throws {
        syncCatalog()
        let t = try templates()[0]
        let before = t.sortedItems
        let w = WorkoutService.start(template: t, period: .medium, in: ctx)
        XCTAssertNil(WorkoutService.templateChange(for: w), "без изменений — окна нет")
        WorkoutService.addSet(to: w.sortedItems[0], in: ctx)
        XCTAssertNil(WorkoutService.templateChange(for: w), "лишний подход — не изменение программы")

        WorkoutService.replace(w.sortedItems[0], with: try exercise("Жим в тренажёре (Хаммер)"), in: ctx)
        WorkoutService.removeItem(w.sortedItems.last!, in: ctx)
        WorkoutService.addExercise(try exercise("Шраги с гантелями"), to: w, in: ctx)
        let c = try XCTUnwrap(WorkoutService.templateChange(for: w))
        XCTAssertTrue(c.lines.contains("Жим гантелей лёжа → Жим в тренажёре (Хаммер)"))
        XCTAssertTrue(c.lines.contains("+ Шраги с гантелями"))
        XCTAssertTrue(c.lines.contains("− Скручивания на блоке"))
        XCTAssertFalse(c.lines.contains("Изменён порядок упражнений"))

        // завершение удаляет пустые упражнения — изменение считаем до него
        w.sortedItems[0].sortedSets[0].weight = 60; w.sortedItems[0].sortedSets[0].reps = 10; w.sortedItems[0].sortedSets[0].done = true
        WorkoutService.finish(w, in: ctx)
        WorkoutService.saveTemplate(c.draft, in: ctx)
        let after = t.sortedItems
        XCTAssertEqual(after.count, before.count, "−1 +1")
        XCTAssertEqual(after[0].exercise?.name, "Жим в тренажёре (Хаммер)")
        XCTAssertEqual(after[0].sets, before[0].sets, "замена берёт подходы заменённого")
        XCTAssertEqual(after[0].ranges, before[0].ranges, "и его диапазоны по периодам")
        XCTAssertEqual(after.last?.exercise?.name, "Шраги с гантелями")
        XCTAssertEqual(after.last?.range(for: .heavy), RepRange(min: 6, max: 8), "добавленное — диапазоны по умолчанию")
        XCTAssertFalse(after.contains { $0.exercise?.name == "Скручивания на блоке" })
    }

    func testTemplateChangeDetectsReorder() throws {
        let w = WorkoutService.start(template: try templates()[0], period: .light, in: ctx)
        WorkoutService.move(w.sortedItems[0], by: 1, in: ctx)
        let c = try XCTUnwrap(WorkoutService.templateChange(for: w))
        XCTAssertEqual(c.lines, ["Изменён порядок упражнений"])
        XCTAssertEqual(c.draft.items[0].exercise.name, "Тяга в рычажном тренажёре")
    }

    func testFreeWorkoutHasNoTemplateChange() throws {
        let w = WorkoutService.start(template: nil, period: .light, in: ctx)
        WorkoutService.addExercise(try exercise("Подтягивания"), to: w, in: ctx)
        XCTAssertNil(WorkoutService.templateChange(for: w))
    }

    // MARK: защита данных

    private func tempDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "t-\(UUID().uuidString)")! }

    func testVersionedContainerOpens() throws {
        let c = try Persistence.makeContainer(inMemory: true)
        Seed.seedIfNeeded(c.mainContext)
        XCTAssertEqual(try c.mainContext.fetchCount(FetchDescriptor<WorkoutTemplate>()), 3)
        XCTAssertEqual(SchemaV1.versionIdentifier, Schema.Version(1, 0, 0))
    }

    func testSignatureExpiryParsing() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict><key>ExpirationDate</key><date>2026-12-13T10:30:00Z</date><key>Name</key><string>x</string></dict></plist>
        """
        var data = Data([0x30, 0x82, 0x01, 0x02, 0xFF, 0x00])      // мусор CMS до plist
        data.append(Data(plist.utf8))
        data.append(Data([0xA0, 0x00, 0x31]))                      // и после
        let d = try XCTUnwrap(Signing.expirationDate(fromProvision: data))
        XCTAssertEqual(d, ISO8601DateFormatter().date(from: "2026-12-13T10:30:00Z"))
        XCTAssertNil(Signing.expirationDate(fromProvision: Data("garbage".utf8)))
        XCTAssertNil(Signing.expirationDate(bundle: Bundle(for: Self.self)), "в тестах профиля нет")
    }

    func testSignatureReminderDates() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Moscow")!
        let f = { (s: String) in ISO8601DateFormatter().date(from: s)! }
        let expiry = f("2026-12-13T07:30:00Z")                       // 13 дек, 10:30 МСК
        let r = try XCTUnwrap(Signing.reminderDate(for: expiry, now: f("2026-12-06T12:00:00Z"), calendar: cal))
        XCTAssertEqual(r, f("2026-12-12T16:00:00Z"), "накануне в 19:00 МСК")
        XCTAssertNil(Signing.reminderDate(for: expiry, now: f("2026-12-12T17:00:00Z"), calendar: cal), "время прошло — не планируем")
        XCTAssertEqual(Signing.daysLeft(until: expiry, now: f("2026-12-06T12:00:00Z"), calendar: cal), 7)
        XCTAssertEqual(Signing.daysLeft(until: expiry, now: f("2026-12-13T05:00:00Z"), calendar: cal), 0)
    }

    func testBackupReminderRule() {
        let now = Date.now
        XCTAssertFalse(Persistence.shouldRemindBackup(hasOwnData: false, lastBackup: nil, now: now), "нечего терять — молчим")
        XCTAssertTrue(Persistence.shouldRemindBackup(hasOwnData: true, lastBackup: nil, now: now))
        XCTAssertFalse(Persistence.shouldRemindBackup(hasOwnData: true, lastBackup: now.addingTimeInterval(-6 * 86400), now: now))
        XCTAssertTrue(Persistence.shouldRemindBackup(hasOwnData: true, lastBackup: now.addingTimeInterval(-7 * 86400), now: now))
        let d = freshDefaults()
        XCTAssertNil(Persistence.lastManualBackup(d))
        Persistence.markManualBackup(d, now: now)
        XCTAssertEqual(Persistence.lastManualBackup(d)?.timeIntervalSince1970 ?? 0, now.timeIntervalSince1970, accuracy: 0.001)
    }

    func testAutoBackupDailyOnlyWithOwnDataKeepsSeven() throws {
        let dir = try tempDir(), d = freshDefaults()
        Seed.addDemo(ctx)
        XCTAssertNil(Persistence.autoBackupIfNeeded(ctx, dir: dir, defaults: d), "одни демо — не сохраняем")
        done(try templates()[0], .light, daysAgo: 0.2, weight: 20, reps: 10)
        let base = Date(timeIntervalSince1970: 1_800_000_000)
        let first = try XCTUnwrap(Persistence.autoBackupIfNeeded(ctx, dir: dir, defaults: d, now: base))
        XCTAssertNotNil(try? Backup.decode(Data(contentsOf: first)), "это валидный бэкап")
        XCTAssertNil(Persistence.autoBackupIfNeeded(ctx, dir: dir, defaults: d, now: base.addingTimeInterval(3600)), "не чаще раза в день")
        for k in 1...9 { Persistence.autoBackupIfNeeded(ctx, dir: dir, defaults: d, now: base.addingTimeInterval(Double(k) * 86400)) }
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("Автокопия ") }
        XCTAssertEqual(files.count, 7, "храним 7 последних")
        XCTAssertFalse(files.contains(first.lastPathComponent), "самая старая удалена")
    }

    func testStoreCopyOnlyWhenBuildChanges() throws {
        let dir = try tempDir(), out = try tempDir(), d = freshDefaults()
        let store = dir.appendingPathComponent("default.store")
        try Data("db".utf8).write(to: store)
        try Data("wal".utf8).write(to: URL(fileURLWithPath: store.path + "-wal"))
        Persistence.copyStoreIfBuildChanged(store: store, into: out, build: "0.3.0-9", defaults: d)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty, "первый запуск — без копии")
        Persistence.copyStoreIfBuildChanged(store: store, into: out, build: "0.3.0-9", defaults: d)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty, "та же сборка — без копии")
        for (i, b) in ["0.4.0-10", "0.4.0-11", "0.4.0-12", "0.4.0-13"].enumerated() {
            Persistence.copyStoreIfBuildChanged(store: store, into: out, build: b, defaults: d,
                                                now: Date(timeIntervalSince1970: 1_800_000_000 + Double(i) * 86400))
        }
        let copies = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
        XCTAssertEqual(copies.count, 3, "храним 3 последние")
        let files = try FileManager.default.contentsOfDirectory(atPath: out.appendingPathComponent(copies.last!).path)
        XCTAssertEqual(Set(files), ["default.store", "default.store-wal"])
        XCTAssertTrue(copies.last!.contains("было 0.4.0-12"))
    }

    // MARK: история

    func testChangePeriodMovesWorkoutAndUpdatesTargets() throws {
        let t = try templates()[0]
        let w = done(t, .light, daysAgo: 2, weight: 30, reps: 6, onlyFirst: true)
        let bench = try exercise("Жим гантелей лёжа")
        XCTAssertNotNil(WorkoutService.previousSets(for: bench, period: .light, excluding: nil))
        WorkoutService.changePeriod(w, to: .heavy, in: ctx)
        XCTAssertEqual(w.period, .heavy)
        XCTAssertNil(WorkoutService.previousSets(for: bench, period: .light, excluding: nil), "ушла с лёгкой")
        XCTAssertEqual(WorkoutService.previousSets(for: bench, period: .heavy, excluding: nil)?.sets.first?.weight, 30)
        XCTAssertEqual(WorkoutService.series(exercise: bench, period: .heavy, metric: .weight).map(\.value), [30])
        let item = try XCTUnwrap(w.items.first)
        XCTAssertEqual(RepRange(min: item.repMin, max: item.repMax), t.sortedItems[0].range(for: .heavy), "цели — из шаблона для тяжёлой")
    }

    func testEditingPastSetChangesHistory() throws {
        let t = try templates()[0]
        let w = done(t, .medium, daysAgo: 2, weight: 22.5, reps: 8, onlyFirst: true)
        let s = try XCTUnwrap(w.items.first?.sortedSets.first)
        s.weight = 25
        WorkoutService.save(ctx)
        let bench = try exercise("Жим гантелей лёжа")
        XCTAssertEqual(WorkoutService.series(exercise: bench, period: .medium, metric: .weight).map(\.value), [25])
        ctx.delete(w); WorkoutService.save(ctx)
        XCTAssertNil(WorkoutService.previousSets(for: bench, period: .medium, excluding: nil), "удалённая тренировка больше не учитывается")
    }

    func testInfoPlistHas120HzAndGeneratedKeys() {
        let app = Bundle(for: WorkoutTemplate.self)
        XCTAssertEqual(app.object(forInfoDictionaryKey: "CADisableMinimumFrameDurationOnPhone") as? Bool, true, "120 Гц включены")
        XCTAssertEqual(app.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String, "Трекер", "сгенерированные ключи не потерялись")
        XCTAssertEqual(app.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool, true, "папка видна в «Файлах»")
        XCTAssertEqual(app.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool, true)
    }

    func testNumberParsing() {
        XCTAssertEqual(SetRow.parse("27,5"), 27.5)
        XCTAssertEqual(SetRow.parse("30"), 30)
        XCTAssertNil(SetRow.parse("-5"))
        XCTAssertNil(SetRow.parse("abc"))
        XCTAssertEqual(Fmt.num(1250, digits: 2), "1250")
    }
}
