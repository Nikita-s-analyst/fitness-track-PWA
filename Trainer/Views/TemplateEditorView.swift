import SwiftUI
import SwiftData

struct TemplateEditorView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State var draft: TemplateDraft
    @State private var picker = false
    @State private var confirmDelete = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                Section("Название") {
                    TextField("Например: Верх А", text: $draft.name)
                }
                Section {
                    if draft.items.isEmpty {
                        Text("Добавь упражнения").foregroundStyle(.secondary)
                    }
                    ForEach($draft.items) { $it in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(it.exercise.name).font(.headline)
                            Stepper("Подходы: \(it.sets)", value: $it.sets, in: 1...10)
                            Text("ПОВТОРЫ ПО ПЕРИОДАМ").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(Period.allCases) { p in
                                RangeRow(period: p, range: Binding(
                                    get: { $it.wrappedValue.range(p) },
                                    set: { $it.wrappedValue.ranges[p] = $0 }))
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { draft.items.remove(atOffsets: $0) }
                    .onMove { draft.items.move(fromOffsets: $0, toOffset: $1) }
                    Button { picker = true } label: { Label("Добавить упражнение", systemImage: "plus") }
                } header: {
                    HStack { Text("Упражнения"); Spacer(); if draft.items.count > 1 { EditButton().font(.caption) } }
                }
                if draft.template != nil {
                    Section {
                        Button("Удалить шаблон", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("История тренировок по шаблону останется, но пропадёт из «Прогресса».")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle(draft.template == nil ? "Новый шаблон" : "Шаблон")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить", action: save).fontWeight(.semibold) }
            }
            .sheet(isPresented: $picker) {
                ExercisePickerView { ex in
                    if !draft.items.contains(where: { $0.exercise.persistentModelID == ex.persistentModelID }) {
                        draft.items.append(DraftItem(exercise: ex))
                    }
                }
            }
            .confirmationDialog("Удалить шаблон?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    if let t = draft.template { WorkoutService.deleteTemplate(t, in: ctx) }
                    dismiss()
                }
            }
            .overlay(alignment: .top) { ToastView(text: $error) }
        }
    }

    private func save() {
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        if draft.name.isEmpty { error = "Введи название"; return }
        if draft.items.isEmpty { error = "Добавь хотя бы одно упражнение"; return }
        for it in draft.items {
            for p in Period.allCases {
                let r = it.range(p)
                if r.min < 1 || r.max > 100 { error = "«\(it.exercise.name)», \(p.title.lowercased()): повторы от 1 до 100"; return }
                if r.min > r.max { error = "«\(it.exercise.name)», \(p.title.lowercased()): «от» больше, чем «до»"; return }
            }
        }
        WorkoutService.saveTemplate(draft, in: ctx)
        dismiss()
    }
}

/// Диапазон повторов одного периода: два числовых поля
struct RangeRow: View {
    let period: Period
    @Binding var range: RepRange

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(period.color).frame(width: 8, height: 8)
            Text(period.title).font(.subheadline)
            Spacer()
            NumberField(value: Binding(get: { range.min }, set: { range.min = $0 }))
            Text("–").foregroundStyle(.secondary)
            NumberField(value: Binding(get: { range.max }, set: { range.max = $0 }))
        }
    }
}

/// Поле для целого числа; значение уходит в модель сразу при вводе
struct NumberField: View {
    @Binding var value: Int
    @State private var text = ""

    var body: some View {
        TextField("0", text: $text)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold)).monospacedDigit()
            .frame(width: 54)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 8))
            .onAppear { text = "\(value)" }
            .onChange(of: text) { _, v in value = Int(v.filter(\.isNumber)) ?? 0 }
    }
}

struct ExercisePickerView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [Exercise]
    var title: String = "Упражнение"
    /// для замены: показать аналоги этого упражнения
    var analogsFor: Exercise? = nil
    var initialQuery: String = ""
    var onPick: (Exercise) -> Void
    @State private var query = ""

    private var trimmed: String { query.trimmed }
    private var used: Set<PersistentIdentifier> { ExerciseSearch.usedIDs(all) }
    private var sorted: [Exercise] { all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    private var canCreate: Bool {
        !trimmed.isEmpty && !all.contains { normalizedName($0.name) == normalizedName(trimmed) }
    }
    private static let groupOrder = ["Грудь", "Спина", "Плечи", "Бицепс", "Трицепс", "Предплечья", "Ноги", "Пресс"]

    var body: some View {
        let used = self.used   // считаем один раз за отрисовку
        NavigationStack {
            List {
                if trimmed.isEmpty {
                    if let ex = analogsFor {
                        let analogs = Catalog.analogs(for: ex, among: all, used: used)
                        Section {
                            if analogs.isEmpty { Text("Аналогов в справочнике нет — найди через поиск").foregroundStyle(.secondary) }
                            ForEach(analogs) { row($0, used) }
                        } header: {
                            Text("Аналоги: \(ex.muscle ?? ex.group)")
                        }
                    }
                    let recent = sorted.filter { used.contains($0.persistentModelID) }
                    if !recent.isEmpty {
                        Section("Уже делал") { ForEach(recent) { row($0, used) } }
                    }
                    let groups = Dictionary(grouping: sorted.filter { !used.contains($0.persistentModelID) }, by: \.group)
                    let keys = Self.groupOrder.filter { groups[$0] != nil } + groups.keys.filter { !Self.groupOrder.contains($0) }.sorted()
                    ForEach(keys, id: \.self) { g in
                        Section(g) { ForEach(groups[g] ?? []) { row($0, used) } }
                    }
                } else {
                    let found = ExerciseSearch.rank(trimmed, in: all, used: used)
                    Section(found.isEmpty ? "Ничего не нашлось" : "Найдено: \(found.count)") {
                        ForEach(found) { row($0, used) }
                    }
                    if canCreate {
                        Section("Нет нужного? Создай своё") {
                            Button { create(.weight) } label: { Label("«\(trimmed)» — с весом", systemImage: "scalemass") }
                            Button { create(.reps) } label: { Label("«\(trimmed)» — свой вес", systemImage: "figure.core.training") }
                        }
                    }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Название, слово или группа")
            .autocorrectionDisabled()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }
        .presentationDetents([.large])
        .onAppear { if query.isEmpty && !initialQuery.isEmpty { query = initialQuery } }
    }

    private func row(_ e: Exercise, _ used: Set<PersistentIdentifier>) -> some View {
        Button { pick(e) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(e.name).foregroundStyle(.primary)
                    Text([e.muscle ?? e.group, e.equipment].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if used.contains(e.persistentModelID) {
                    Image(systemName: "clock.arrow.circlepath").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(e.persistentModelID == analogsFor?.persistentModelID)
    }

    private func pick(_ e: Exercise) {
        onPick(e)
        dismiss()
    }

    private func create(_ kind: ExerciseKind) {
        let e = Exercise(name: trimmed, group: "Другое", kind: kind)
        ctx.insert(e)
        WorkoutService.save(ctx)
        pick(e)
    }
}
