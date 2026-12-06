import SwiftUI
import SwiftData

struct WorkoutView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Bindable var workout: Workout
    var onEnd: (WorkoutEnd) -> Void
    @State private var picker = false
    @State private var confirmFinish = false
    @State private var confirmCancel = false
    @State private var toast: String?

    private var totalSets: Int { workout.items.reduce(0) { $0 + $1.sets.count } }
    private var doneSets: Int { workout.completedSets.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 14) {
                    ProgressView(value: Double(doneSets), total: Double(max(totalSets, 1)))
                        .tint(Color.good)
                        .animation(.spring(duration: 0.5), value: doneSets)
                    ForEach(workout.sortedItems) { item in
                        ExerciseCard(item: item, workout: workout, toast: $toast)
                            .transition(.asymmetric(insertion: .scale(scale: 0.95).combined(with: .opacity),
                                                    removal: .opacity))
                    }
                    Button { picker = true } label: {
                        Label("Добавить упражнение", systemImage: "plus").frame(maxWidth: .infinity)
                    }
                    .secondaryButton()
                    Button(role: .destructive) { confirmCancel = true } label: {
                        Text("Отменить тренировку").frame(maxWidth: .infinity)
                    }
                    .secondaryButton()
                    .tint(Color.bad)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .animation(.spring(duration: 0.4, bounce: 0.2), value: workout.items.count)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { AppBackground() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "chevron.down") }
                        .accessibilityLabel("Свернуть")
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        ElapsedText(start: workout.startedAt).font(.headline)
                        Text(workout.name + (workout.period.map { " · " + $0.title.lowercased() } ?? ""))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Завершить") { tryFinish() }.fontWeight(.semibold)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                }
            }
            .sheet(isPresented: $picker) {
                ExercisePickerView { ex in
                    withAnimation { WorkoutService.addExercise(ex, to: workout, in: ctx) }
                }
            }
            .confirmationDialog(finishText, isPresented: $confirmFinish, titleVisibility: .visible) {
                Button("Завершить") { onEnd(.finish) }
            }
            .confirmationDialog("Отменить тренировку? Все подходы будут удалены.", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Отменить тренировку", role: .destructive) { onEnd(.cancel) }
            }
            .overlay(alignment: .top) { ToastView(text: $toast) }
        }
    }

    private var finishText: String {
        let left = totalSets - doneSets
        return left > 0 ? "Завершить тренировку? Неотмеченные подходы (\(left)) не сохранятся." : "Завершить тренировку?"
    }

    private func tryFinish() {
        if doneSets == 0 { toast = "Отметь хотя бы один подход галочкой"; return }
        confirmFinish = true
    }
}

/// Что сделать после закрытия экрана тренировки. Изменения применяются уже после анимации закрытия,
/// чтобы экран не обращался к удалённым записям.
enum WorkoutEnd { case finish, cancel }

struct ExerciseCard: View {
    @Environment(\.modelContext) private var ctx
    @Bindable var item: WorkoutExercise
    let workout: Workout
    @Binding var toast: String?
    @State private var replacing = false

    var body: some View {
        if item.isDeleted || item.modelContext == nil { EmptyView() } else { content }
    }

    @ViewBuilder
    private var content: some View {
        let ex = item.exercise
        let kind = ex?.kind ?? .weight
        let prev = WorkoutService.previousSets(for: ex, period: workout.period, excluding: workout)
        let sets = item.sortedSets
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex?.name ?? "?").font(.headline).foregroundStyle(Color.accentBlue)
                    Text("\(sets.count) × \(item.repMin)–\(item.repMax)" + (prev.map { " · прошлый раз \(Fmt.day($0.date))" } ?? " · на этом периоде впервые"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Menu {
                    Button("Заменить", systemImage: "arrow.triangle.2.circlepath") { replacing = true }
                    Button("Выше", systemImage: "arrow.up") { withAnimation { WorkoutService.move(item, by: -1, in: ctx) } }
                    Button("Ниже", systemImage: "arrow.down") { withAnimation { WorkoutService.move(item, by: 1, in: ctx) } }
                    Button("Убрать из тренировки", systemImage: "trash", role: .destructive) {
                        withAnimation { WorkoutService.removeItem(item, in: ctx) }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.headline).frame(width: 34, height: 34)
                        .background(.white.opacity(0.08), in: Circle())
                }
            }
            HStack(spacing: 8) {
                Text("#").frame(width: 22)
                Text("Прошлый").frame(maxWidth: .infinity)
                if kind == .weight { Text("кг").frame(maxWidth: .infinity) }
                Text("Повт.").frame(maxWidth: .infinity)
                Color.clear.frame(width: 46, height: 1)
            }
            .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).textCase(.uppercase)
            ForEach(Array(sets.enumerated()), id: \.element.persistentModelID) { i, s in
                SetRow(set: s, number: i + 1, prev: prev?.sets[safe: i], kind: kind, repMax: item.repMax, toast: $toast)
                    .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
            HStack {
                Button { withAnimation(.spring(duration: 0.35)) { WorkoutService.addSet(to: item, in: ctx) } } label: {
                    Label("Подход", systemImage: "plus").font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                if let last = sets.last {
                    Button("Убрать последний") { withAnimation(.spring(duration: 0.35)) { WorkoutService.deleteSet(last, in: ctx) } }
                        .font(.subheadline).foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                        .padding(.leading, 8)
                }
            }
            .padding(.top, 4)
        }
        .card(padding: 14)
        .animation(.spring(duration: 0.35, bounce: 0.2), value: sets.count)
        .onAppear { if LaunchArgs.screen == "replace" && item.position == 0 { replacing = true } }
        .sheet(isPresented: $replacing) {
            ExercisePickerView(title: "Заменить", analogsFor: ex) { new in
                if workout.items.contains(where: { $0.exercise?.persistentModelID == new.persistentModelID }) {
                    toast = "«\(new.name)» уже есть в тренировке"
                } else {
                    withAnimation(.spring(duration: 0.4)) { WorkoutService.replace(item, with: new, in: ctx) }
                }
            }
        }
    }
}

struct SetRow: View {
    @Bindable var set: WorkoutSet
    let number: Int
    let prev: WorkoutSet?
    let kind: ExerciseKind
    let repMax: Int
    @Binding var toast: String?
    @State private var wText = ""
    @State private var rText = ""

    private var prevText: String { prev.map { Fmt.set($0, kind: kind) } ?? "—" }
    private var weightPlaceholder: String { prev?.weight.map { Fmt.num($0, digits: 2) } ?? "кг" }
    private var repsPlaceholder: String { prev?.reps.map(String.init) ?? "\(repMax)" }

    var body: some View {
        if set.isDeleted || set.modelContext == nil { EmptyView() } else { row }
    }

    private var row: some View {
        HStack(spacing: 8) {
            Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(width: 22)
            Button(action: usePrev) {
                Text(prevText).font(.footnote).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(.white.opacity(prev == nil ? 0 : 0.05), in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .disabled(prev == nil)
            if kind == .weight {
                field(text: $wText, placeholder: weightPlaceholder, keyboard: .decimalPad)
                    .onChange(of: wText) { _, v in set.weight = Self.parse(v) }
            }
            field(text: $rText, placeholder: repsPlaceholder, keyboard: .numberPad)
                .onChange(of: rText) { _, v in set.reps = Int(v.filter(\.isNumber)) }
            Button(action: toggle) {
                Image(systemName: "checkmark")
                    .font(.headline.weight(.bold))
                    .frame(width: 46, height: 40)
                    .background(set.done ? Color.good : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 11))
                    .foregroundStyle(set.done ? Color.black : Color.secondary)
                    .scaleEffect(set.done ? 1 : 0.94)
            }
            .buttonStyle(PressStyle())
            .sensoryFeedback(trigger: set.done) { _, new in new ? .success : .impact(weight: .light) }
        }
        .padding(4)
        .background(set.done ? Color.good.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 14))
        .animation(.spring(duration: 0.4, bounce: 0.45), value: set.done)
        .onAppear(perform: syncFromModel)
    }

    private func field(text: Binding<String>, placeholder: String, keyboard: UIKeyboardType) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(keyboard)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(Color.black.opacity(set.done ? 0 : 0.25), in: RoundedRectangle(cornerRadius: 10))
    }

    static func parse(_ s: String) -> Double? {
        let v = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
        guard let v, v >= 0 else { return nil }
        return v
    }

    private func syncFromModel() {
        wText = set.weight.map { Fmt.num($0, digits: 2) } ?? ""
        rText = set.reps.map(String.init) ?? ""
    }

    private func usePrev() {
        guard let p = prev else { return }
        if kind == .weight, let w = p.weight { set.weight = w }
        set.reps = p.reps
        syncFromModel()
    }

    /// ✓: пустые поля заполняются из прошлого раза (или верхом диапазона)
    private func toggle() {
        if set.done { set.done = false; return }
        let reps = set.reps ?? prev?.reps ?? repMax
        guard reps > 0 else { toast = "Введи количество повторов"; return }
        if kind == .weight {
            guard let w = set.weight ?? prev?.weight else { toast = "Введи вес (для работы без веса — 0)"; return }
            set.weight = w
        }
        set.reps = reps
        set.done = true
        syncFromModel()
    }
}
