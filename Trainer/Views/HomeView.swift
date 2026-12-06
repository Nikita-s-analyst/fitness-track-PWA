import SwiftUI
import SwiftData

struct HomeView: View {
    @Environment(\.modelContext) private var ctx
    @Query(sort: \WorkoutTemplate.position) private var templates: [WorkoutTemplate]
    @Query(filter: #Predicate<Workout> { $0.finishedAt == nil }) private var active: [Workout]
    var openWorkout: () -> Void
    @State private var editing: TemplateDraft?
    @State private var toast: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if let w = active.first {
                        Button(action: openWorkout) { ActiveBanner(workout: w) }
                            .buttonStyle(PressStyle())
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    }
                    ForEach(templates) { t in
                        TemplateCard(template: t, canStart: active.isEmpty,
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
            .sheet(item: $editing) { d in TemplateEditorView(draft: d) }
            .overlay(alignment: .top) { ToastView(text: $toast) }
            .onAppear {
                if LaunchArgs.screen == "editor", editing == nil, let t = templates.first { editing = TemplateDraft(t) }
            }
        }
    }

    private func start(_ t: WorkoutTemplate?) {
        guard active.isEmpty else { toast = "Сначала заверши текущую тренировку"; return }
        WorkoutService.start(template: t, in: ctx)
        openWorkout()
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
                }
                Text(workout.name).font(.headline).lineLimit(1)
            }
            Spacer()
            ElapsedText(start: workout.startedAt).font(.title2.weight(.bold))
        }
        .card()
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [Color.accentBlue.opacity(0.25), .purple.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .allowsHitTesting(false)
        )
    }
}

struct TemplateCard: View {
    let template: WorkoutTemplate
    let canStart: Bool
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
                    Button("Изменить", systemImage: "pencil", action: edit)
                    Button("Начать", systemImage: "play.fill", action: start).disabled(!canStart)
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 36, height: 36)
                        .background(.white.opacity(0.08), in: Circle())
                }
            }
            Text(items.compactMap { $0.exercise?.name }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(.secondary).lineLimit(3)
            Button(action: start) {
                Label("Начать", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .primaryButton()
            .disabled(!canStart)
        }
        .card()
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
