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
                            Stepper("Повторы от \(it.repMin)", value: $it.repMin, in: 1...it.repMax)
                            Stepper("Повторы до \(it.repMax)", value: $it.repMax, in: it.repMin...50)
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
        WorkoutService.saveTemplate(draft, in: ctx)
        dismiss()
    }
}

struct ExercisePickerView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var all: [Exercise]
    var onPick: (Exercise) -> Void
    @State private var query = ""
    @State private var group = "Все"

    private var sorted: [Exercise] { all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
    private var groups: [String] { ["Все"] + Array(Set(all.map(\.group))).sorted() }
    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var filtered: [Exercise] {
        sorted.filter { (group == "Все" || $0.group == group) && (trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed)) }
    }
    private var canCreate: Bool {
        !trimmed.isEmpty && !all.contains { $0.name.compare(trimmed, options: .caseInsensitive) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(groups, id: \.self) { g in
                                Button(g) { withAnimation(.snappy) { group = g } }
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 14).padding(.vertical, 7)
                                    .background(g == group ? Color.accentBlue : Color.white.opacity(0.08), in: Capsule())
                                    .foregroundStyle(g == group ? Color.white : Color.secondary)
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

                if canCreate {
                    Section("Новое упражнение") {
                        Button { create(.weight) } label: { Label("«\(trimmed)» — с весом", systemImage: "scalemass") }
                        Button { create(.reps) } label: { Label("«\(trimmed)» — свой вес", systemImage: "figure.core.training") }
                    }
                }
                Section {
                    ForEach(filtered) { e in
                        Button { pick(e) } label: {
                            HStack {
                                Text(e.name).foregroundStyle(.primary)
                                Spacer()
                                Text(e.group).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    if filtered.isEmpty && !canCreate { Text("Ничего не нашлось").foregroundStyle(.secondary) }
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск или новое название")
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }
        .presentationDetents([.large])
    }

    private func pick(_ e: Exercise) {
        onPick(e)
        dismiss()
    }

    private func create(_ kind: ExerciseKind) {
        let e = Exercise(name: trimmed, group: group == "Все" ? "Другое" : group, kind: kind)
        ctx.insert(e)
        WorkoutService.save(ctx)
        pick(e)
    }
}
