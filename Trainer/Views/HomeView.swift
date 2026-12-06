import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \WorkoutTemplate.position) private var templates: [WorkoutTemplate]
    @Query(filter: #Predicate<Workout> { $0.finishedAt == nil }) private var active: [Workout]
    @AppStorage("period") private var period: Period = .light
    var openWorkout: () -> Void
    @State private var path = NavigationPath()
    @State private var editing: TemplateDraft?
    @State private var toast: String?
    @State private var searchDemo = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 14) {
                    PeriodPicker(period: $period)
                    if let w = active.first {
                        Button(action: openWorkout) { ActiveBanner(workout: w) }
                            .buttonStyle(PressStyle())
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                    ForEach(templates) { t in
                        TemplateCard(template: t, period: period, canStart: active.isEmpty,
                                     open: { path.append(t) },
                                     start: { start(t) },
                                     edit: { editing = TemplateDraft(t) })
                    }
                    HStack(spacing: 10) {
                        Button { editing = TemplateDraft() } label: {
                            Label("Новый шаблон", systemImage: "plus").frame(maxWidth: .infinity)
                        }
                        .secondaryButton()
                        Button { start(nil) } label: {
                            Text("Пустая тренировка").frame(maxWidth: .infinity)
                        }
                        .secondaryButton()
                        .disabled(!active.isEmpty)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
                .animation(.spring(duration: 0.45, bounce: 0.25), value: active.isEmpty)
            }
            .background { AppBackground() }
            .navigationTitle("Тренировки")
            .navigationDestination(for: WorkoutTemplate.self) { t in
                TemplateDetailView(template: t, openWorkout: openWorkout)
            }
            .navigationDestination(for: Exercise.self) { e in
                ExerciseHistoryView(exercise: e)
            }
            .sheet(item: $editing) { d in TemplateEditorView(draft: d) }
            .sheet(isPresented: $searchDemo) { ExercisePickerView(initialQuery: "пресс") { _ in } }
            .overlay(alignment: .top) { ToastView(text: $toast) }
            .onAppear(perform: applyLaunchScreen)
        }
    }

    private func start(_ t: WorkoutTemplate?) {
        guard active.isEmpty else { toast = "Сначала заверши текущую тренировку"; return }
        WorkoutService.start(template: t, period: period, in: ctx)
        openWorkout()
    }

    private func applyLaunchScreen() {
        guard path.isEmpty, let first = templates.first else { return }
        switch LaunchArgs.screen {
        case "editor": if editing == nil { editing = TemplateDraft(first) }
        case "search": searchDemo = true
        case "detail": period = .heavy; path.append(first)
        case "history":
            period = .heavy
            path.append(first)
            if let ex = first.sortedItems.first?.exercise { path.append(ex) }
        default: break
        }
    }
}

struct ActiveBanner: View {
    let workout: Workout
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle().fill(Color.good).frame(width: 7, height: 7)
                    Text("ИДЁТ ТРЕНИРОВКА").font(.caption.weight(.semibold)).foregroundStyle(Color.accentBlue)
                    PeriodChip(period: workout.period)
                }
                Text(workout.name).font(.headline).lineLimit(1)
            }
            Spacer()
            ElapsedText(start: workout.startedAt).font(.title2.weight(.bold))
        }
        .padding(16)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous), tint: Color.accentBlue)
    }
}

struct TemplateCard: View {
    let template: WorkoutTemplate
    let period: Period
    let canStart: Bool
    let open: () -> Void
    let start: () -> Void
    let edit: () -> Void

    var body: some View {
        let items = template.sortedItems
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(template.name).font(.title3.weight(.bold))
                    Text(subtitle(items.count)).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("Открыть", systemImage: "list.bullet", action: open)
                    Button("Изменить", systemImage: "pencil", action: edit)
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 36, height: 36)
                        .background(.white.opacity(0.08), in: Circle())
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                ForEach(items.prefix(4)) { x in
                    HStack {
                        Text(x.exercise?.name ?? "?").lineLimit(1)
                        Spacer()
                        Text("\(x.sets) × \(x.range(for: period).text)").monospacedDigit().foregroundStyle(period.color)
                    }
                    .font(.footnote)
                }
                if items.count > 4 {
                    Text("и ещё \(items.count - 4)…").font(.footnote).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button(action: start) {
                    Label("Начать", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .primaryButton()
                .disabled(!canStart)
                Button(action: open) {
                    Image(systemName: "chevron.right").frame(width: 24)
                }
                .secondaryButton()
                .accessibilityLabel("Открыть")
            }
        }
        .card()
        .contentShape(Rectangle())
        .onTapGesture(perform: open)
    }

    private func subtitle(_ n: Int) -> String {
        var s = "\(n) \(Fmt.plural(n, "упражнение", "упражнения", "упражнений"))"
        if let d = template.lastDoneAt { s += " · последняя \(Fmt.day(d))" }
        return s
    }
}

/// Пружинящее нажатие для своих кнопок-карточек
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.3, bounce: 0.4), value: configuration.isPressed)
    }
}
