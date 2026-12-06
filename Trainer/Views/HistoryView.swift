import SwiftUI
import SwiftData

/// Ещё → История тренировок: удаление (по одной и несколько) и правка
struct HistoryView: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Workout> { $0.finishedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
    @State private var selection = Set<PersistentIdentifier>()
    @State private var editMode: EditMode = .inactive
    @State private var pendingDelete: [Workout] = []
    @State private var toast: String?

    private var months: [(title: String, items: [Workout])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: workouts) { cal.dateInterval(of: .month, for: $0.startedAt)?.start ?? $0.startedAt }
        return groups.keys.sorted(by: >).map { key in
            (key.formatted(.dateTime.month(.wide).year().locale(Fmt.ru)).capitalized, groups[key] ?? [])
        }
    }

    var body: some View {
        List(selection: $selection) {
            if workouts.isEmpty {
                ContentUnavailableView("Пока пусто", systemImage: "clock", description: Text("Здесь появятся завершённые тренировки"))
                    .listRowBackground(Color.clear)
            }
            ForEach(months, id: \.title) { m in
                Section(m.title) {
                    ForEach(m.items) { w in
                        NavigationLink(value: HistoryRoute.workout(w.persistentModelID)) {
                            HistoryRow(workout: w)
                        }
                        .tag(w.persistentModelID)
                        .swipeActions(edge: .trailing) {
                            Button("Удалить", systemImage: "trash", role: .destructive) { pendingDelete = [w] }
                        }
                    }
                }
            }
        }
        .environment(\.editMode, $editMode)
        .scrollContentBackground(.hidden)
        .background { AppBackground() }
        .navigationTitle("История")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if !workouts.isEmpty {
                    Button(editMode.isEditing ? "Готово" : "Выбрать") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active; selection.removeAll() }
                    }
                }
            }
            if editMode.isEditing {
                ToolbarItem(placement: .bottomBar) {
                    Button(role: .destructive) {
                        pendingDelete = workouts.filter { selection.contains($0.persistentModelID) }
                    } label: {
                        Text(selection.isEmpty ? "Выбери тренировки" : "Удалить (\(selection.count))")
                    }
                    .disabled(selection.isEmpty)
                }
            }
        }
        .confirmationDialog(deleteTitle, isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } }),
                            titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                let n = pendingDelete.count
                withAnimation { for w in pendingDelete { ctx.delete(w) } }
                WorkoutService.save(ctx)
                pendingDelete = []
                selection.removeAll()
                editMode = .inactive
                toast = "Удалено: \(n)"
            }
        } message: {
            Text("Это нельзя отменить. «Прошлый раз» и графики пересчитаются.")
        }
        .overlay(alignment: .top) { ToastView(text: $toast) }
    }

    private var deleteTitle: String {
        if pendingDelete.count == 1, let w = pendingDelete.first {
            return "Удалить тренировку от \(Fmt.day(w.startedAt))?"
        }
        return "Удалить \(pendingDelete.count) \(Fmt.plural(pendingDelete.count, "тренировку", "тренировки", "тренировок"))?"
    }
}

enum HistoryRoute: Hashable {
    case list
    case workout(PersistentIdentifier)
}

struct HistoryRow: View {
    let workout: Workout
    var body: some View {
        let n = workout.completedSets.count
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(Fmt.longDay(workout.startedAt)).font(.subheadline.weight(.semibold))
                    Text(workout.startedAt.formatted(.dateTime.hour().minute().locale(Fmt.ru))).font(.caption).foregroundStyle(.secondary)
                }
                Text(workout.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Text("\(n) \(Fmt.plural(n, "подход", "подхода", "подходов"))" +
                     (workout.finishedAt.map { " · " + Fmt.duration($0.timeIntervalSince(workout.startedAt)) } ?? ""))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                PeriodChip(period: workout.period)
                if workout.isDemo {
                    Text("демо").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
        }
        .padding(.vertical, 2)
    }
}

/// Правка прошлой тренировки: период, вес и повторы подходов, удаление подходов
struct WorkoutEditView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let id: PersistentIdentifier
    @State private var confirmDelete = false

    var body: some View {
        if let w = ctx.model(for: id) as? Workout, !w.isDeleted {
            content(w)
        } else {
            ContentUnavailableView("Тренировка удалена", systemImage: "trash")
        }
    }

    @ViewBuilder
    private func content(_ w: Workout) -> some View {
        List {
            Section {
                LabeledContent("Дата", value: Fmt.longDay(w.startedAt) + ", " + w.startedAt.formatted(.dateTime.hour().minute().locale(Fmt.ru)))
                LabeledContent("Шаблон", value: w.template?.name ?? w.name)
                Picker("Период", selection: Binding(
                    get: { w.period ?? .light },
                    set: { WorkoutService.changePeriod(w, to: $0, in: ctx) })) {
                    ForEach(Period.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text("Сменишь период — тренировка переедет в «прошлый раз» и графики другого периода.")
            }
            ForEach(w.sortedItems) { item in
                if let ex = item.exercise, !item.isDeleted {
                    Section {
                        ForEach(Array(item.sortedSets.enumerated()), id: \.element.persistentModelID) { i, s in
                            EditSetRow(set: s, number: i + 1, kind: ex.kind)
                                .swipeActions {
                                    Button("Удалить", systemImage: "trash", role: .destructive) {
                                        withAnimation { WorkoutService.deleteSet(s, in: ctx) }
                                        if item.sets.isEmpty { WorkoutService.removeItem(item, in: ctx) }
                                    }
                                }
                        }
                    } header: {
                        Text(ex.name)
                    } footer: {
                        Text("Цель: \(item.repMin)–\(item.repMax). Свайп по подходу — удалить.")
                    }
                }
            }
            Section {
                Button("Удалить тренировку", role: .destructive) { confirmDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .background { AppBackground() }
        .navigationTitle(w.name)
        .navigationBarTitleDisplayMode(.inline)
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog("Удалить тренировку от \(Fmt.day(w.startedAt))?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                dismiss()
                ctx.delete(w)
                WorkoutService.save(ctx)
            }
        } message: { Text("Это нельзя отменить.") }
    }
}

/// Подход прошлой тренировки: вес и повторы редактируются на месте
struct EditSetRow: View {
    @Bindable var set: WorkoutSet
    let number: Int
    let kind: ExerciseKind
    @State private var wText = ""
    @State private var rText = ""

    var body: some View {
        if set.isDeleted || set.modelContext == nil { EmptyView() } else {
            HStack(spacing: 10) {
                Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(width: 22)
                if kind == .weight {
                    field($wText, "кг", .decimalPad)
                        .onChange(of: wText) { _, v in if let x = SetRow.parse(v) { set.weight = x } }
                    Text("×").foregroundStyle(.secondary)
                }
                field($rText, "повт.", .numberPad)
                    .onChange(of: rText) { _, v in if let r = Int(v.filter(\.isNumber)), r > 0 { set.reps = r } }
                Spacer()
            }
            .onAppear {
                wText = set.weight.map { Fmt.num($0, digits: 2) } ?? ""
                rText = set.reps.map(String.init) ?? ""
            }
        }
    }

    private func field(_ text: Binding<String>, _ placeholder: String, _ kb: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(kb)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold)).monospacedDigit()
            .frame(width: 80)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
    }
}
