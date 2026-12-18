import SwiftUI
import SwiftData

/// Экран шаблона: упражнения с целью и прошлым результатом выбранного периода, последние тренировки
struct TemplateDetailView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let template: WorkoutTemplate
    var openWorkout: () -> Void
    @AppStorage("period") private var period: Period = .light
    @Query(filter: #Predicate<Workout> { $0.finishedAt == nil }) private var active: [Workout]
    @State private var editing: TemplateDraft?
    @State private var toast: String?

    var body: some View {
        if template.isDeleted || template.modelContext == nil {
            ContentUnavailableView("Шаблон удалён", systemImage: "trash")
        } else {
            content
        }
    }

    private var content: some View {
        let items = template.sortedItems
        let recent = Array(template.finishedWorkouts.reversed().prefix(6))
        return ScrollView {
            VStack(spacing: 14) {
                PeriodPicker(period: $period)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { i, x in
                        if let ex = x.exercise {
                            NavigationLink(value: ex) {
                                ExerciseTargetRow(item: x, exercise: ex, period: period)
                            }
                            .buttonStyle(.plain)
                            if i < items.count - 1 { Divider().opacity(0.35) }
                        }
                    }
                }
                .card(padding: 14)
                .animation(.snappy, value: period)

                Button { start() } label: {
                    Label("Начать · \(period.title.lowercased())", systemImage: "play.fill").frame(maxWidth: .infinity)
                }
                .primaryButton()
                .disabled(!active.isEmpty)

                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("ПОСЛЕДНИЕ ТРЕНИРОВКИ").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 8)
                        ForEach(recent) { w in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Fmt.longDay(w.startedAt)).font(.subheadline.weight(.semibold))
                                    Text(Self.recentLine(w))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                PeriodChip(period: w.period)
                            }
                            .padding(.vertical, 9)
                        }
                    }
                    .card(padding: 14)
                }

                TonnageCard(template: template)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background { AppBackground() }
        .navigationTitle(template.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Изменить") { editing = TemplateDraft(template) }
            }
        }
        .sheet(item: $editing) { d in TemplateEditorView(draft: d) }
        .overlay(alignment: .top) { ToastView(text: $toast) }
    }

    /// «18 подходов · 6,2 т · 1:08:40»
    static func recentLine(_ w: Workout) -> String {
        let n = w.completedSets.count
        var parts = ["\(n) \(Fmt.plural(n, "подход", "подхода", "подходов"))"]
        let t = WorkoutService.tonnage(w)
        if t > 0 { parts.append(Fmt.num(t / 1000) + " т") }
        if let f = w.finishedAt { parts.append(Fmt.duration(f.timeIntervalSince(w.startedAt))) }
        return parts.joined(separator: " · ")
    }

    private func start() {
        guard active.isEmpty else { toast = "Сначала заверши текущую тренировку"; return }
        WorkoutService.start(template: template, period: period, in: ctx)
        openWorkout()
    }
}

/// Строка упражнения: цель периода + прошлый результат на этом периоде
struct ExerciseTargetRow: View {
    let item: TemplateExercise
    let exercise: Exercise
    let period: Period

    var body: some View {
        let prev = WorkoutService.previousSets(for: exercise, period: period, excluding: nil)
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(exercise.name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text("\(item.sets) × \(item.range(for: period).text)")
                        .font(.caption.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(period.color)
                        .contentTransition(.numericText())
                    if let prev {
                        Text("· прошлый: " + prev.sets.map { Fmt.set($0, kind: exercise.kind) }.joined(separator: ", "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("· прошлого нет").font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
            Spacer(minLength: 6)
            Image(systemName: "chart.xyaxis.line").font(.caption).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
