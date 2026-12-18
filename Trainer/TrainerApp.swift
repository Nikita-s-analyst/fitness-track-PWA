import SwiftUI
import SwiftData

/// Параметры запуска для автоматических скриншотов в CI:
///   -uitest        — данные только в памяти
///   -demo          — загрузить демо-историю
///   -screen X      — home | detail | history | workout | editor | summary | profile | metric | bodyfat | measure | settings
enum LaunchArgs {
    static let args = ProcessInfo.processInfo.arguments
    static var isUITest: Bool { args.contains("-uitest") }
    static var demo: Bool { args.contains("-demo") }
    static var screen: String? {
        guard let i = args.firstIndex(of: "-screen"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

@main
struct TrainerApp: App {
    let container: ModelContainer

    @MainActor
    init() {
        // копия базы ДО того, как её откроет новая сборка
        if !LaunchArgs.isUITest { Persistence.copyStoreIfBuildChanged() }
        do {
            container = try Persistence.makeContainer(inMemory: LaunchArgs.isUITest)
        } catch {
            fatalError("Не удалось открыть базу: \(error)")
        }
        let ctx = container.mainContext
        Seed.seedIfNeeded(ctx)
        Catalog.sync(ctx, force: LaunchArgs.isUITest)
        if LaunchArgs.demo && !Seed.hasDemo(ctx) { Seed.addDemo(ctx) }
        if !LaunchArgs.isUITest {
            try? FileManager.default.createDirectory(at: Persistence.backupsDir, withIntermediateDirectories: true)
            Persistence.autoBackupIfNeeded(ctx)
            Signing.scheduleReminder()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
                .tint(.accentBlue)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.scenePhase) private var scenePhase
    @Query(filter: #Predicate<Workout> { $0.finishedAt == nil }) private var active: [Workout]
    @State private var tab = 0
    @State private var showWorkout = false
    @State private var pendingEnd: (WorkoutEnd, Workout)?
    @State private var summary: Workout?
    @State private var change: TemplateChange?

    var body: some View {
        TabView(selection: $tab) {
            HomeView(openWorkout: { showWorkout = true })
                .tabItem { Label("Тренировки", systemImage: "dumbbell.fill") }
                .tag(0)
            ProfileView()
                .tabItem { Label("Профиль", systemImage: "person.crop.circle.fill") }
                .tag(1)
            SettingsView()
                .tabItem { Label("Ещё", systemImage: "gearshape.fill") }
                .tag(2)
        }
        .activeWorkoutAccessory(active.first, open: { showWorkout = true })
        .fullScreenCover(isPresented: $showWorkout, onDismiss: applyPendingEnd) {
            if let w = active.first {
                WorkoutView(workout: w) { end in
                    pendingEnd = (end, w)
                    showWorkout = false
                }
            }
        }
        .sheet(item: $summary, onDismiss: { change = nil }) { w in SummaryView(workout: w, change: change) }
        .onAppear(perform: applyLaunchScreen)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && !LaunchArgs.isUITest { Persistence.autoBackupIfNeeded(ctx) }
            if phase == .active { LiveActivityManager.shared.sync(active.first) }
        }
        // плашка Live Activity: обновляется при каждом отмеченном подходе, смене упражнений и периода
        .onChange(of: LiveActivityManager.signature(active.first), initial: true) { _, _ in
            LiveActivityManager.shared.sync(active.first)
        }
    }

    private func applyPendingEnd() {
        guard let pending = pendingEnd else { return }
        let (end, w) = pending
        pendingEnd = nil
        switch end {
        case .finish:
            change = WorkoutService.templateChange(for: w)   // до finish: он удаляет пустые упражнения
            WorkoutService.finish(w, in: ctx)
            summary = w
        case .cancel:
            WorkoutService.cancel(w, in: ctx)
        }
    }

    private func applyLaunchScreen() {
        switch LaunchArgs.screen {
        case "profile", "metric", "bodyfat", "measure": tab = 1
        case "settings", "history", "edit": tab = 2
        case "change":
            let t = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.position)])))?.first
            let w = WorkoutService.start(template: t, period: .medium, in: ctx, at: .now.addingTimeInterval(-65 * 60))
            let all = (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? []
            if let first = w.sortedItems.first, let hammer = all.first(where: { $0.name == "Жим в тренажёре (Хаммер)" }) {
                WorkoutService.replace(first, with: hammer, in: ctx)
            }
            if let last = w.sortedItems.last { WorkoutService.removeItem(last, in: ctx) }
            if let shrug = all.first(where: { $0.name == "Шраги с гантелями" }) { WorkoutService.addExercise(shrug, to: w, in: ctx) }
            for item in w.sortedItems { for s in item.sortedSets { s.weight = 20; s.reps = 10; s.done = true } }
            change = WorkoutService.templateChange(for: w)
            WorkoutService.finish(w, in: ctx)
            summary = w
        case "workout", "replace":
            let t = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.position)])))?.first
            let w = WorkoutService.start(template: t, period: .heavy, in: ctx, at: .now.addingTimeInterval(-23 * 60 - 14))
            // пара отмеченных подходов для наглядности
            if let item = w.sortedItems.first {
                let prev = WorkoutService.previousSets(for: item.exercise, period: w.period, excluding: w)
                for (i, s) in item.sortedSets.prefix(2).enumerated() {
                    s.weight = prev?.sets[safe: i]?.weight ?? 20
                    s.reps = (prev?.sets[safe: i]?.reps ?? 8) + 1
                    s.done = true
                }
            }
            WorkoutService.save(ctx)
            showWorkout = true
        case "summary":
            let t = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>(sortBy: [SortDescriptor(\.position)])))?.first
            let w = WorkoutService.start(template: t, period: .heavy, in: ctx, at: .now.addingTimeInterval(-72 * 60))
            for item in w.sortedItems {
                let prev = WorkoutService.previousSets(for: item.exercise, period: w.period, excluding: w)
                for (i, s) in item.sortedSets.enumerated() {
                    s.weight = (prev?.sets[safe: i]?.weight ?? 20) + (i == 0 ? 2.5 : 0)
                    s.reps = prev?.sets[safe: i]?.reps ?? 10
                    s.done = true
                }
            }
            WorkoutService.finish(w, in: ctx)
            summary = w
        default: break
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

/// Мини-плеер активной тренировки над таб-баром (iOS 26)
struct ActiveWorkoutBar: View {
    let workout: Workout
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "figure.strengthtraining.traditional")
                .foregroundStyle(Color.good)
                .symbolEffect(.pulse)
            Text(workout.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Spacer()
            ElapsedText(start: workout.startedAt).font(.subheadline.weight(.bold))
        }
        .padding(.horizontal, 16)
    }
}

extension View {
    @ViewBuilder
    func activeWorkoutAccessory(_ w: Workout?, open: @escaping () -> Void) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            if let w {
                self.tabViewBottomAccessory {
                    Button(action: open) { ActiveWorkoutBar(workout: w) }.buttonStyle(.plain)
                }
            } else {
                self
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
