import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var ctx
    @Query(filter: #Predicate<Workout> { $0.finishedAt != nil }) private var finished: [Workout]
    @Query private var sets: [WorkoutSet]
    @State private var exportDoc: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var importMode: ImportMode = .backup
    @State private var programCheck: ProgramCheckBox?

    enum ImportMode { case backup, program }
    @State private var pendingImport: BackupFile?
    @State private var confirmDemoDelete = false
    @State private var toast: String?
    @State private var path: [HistoryRoute] = []
    @AppStorage(Persistence.manualBackupKey) private var lastBackupTS: Double = 0
    private let expiry = Signing.expirationDate()

    private var hasDemo: Bool { finished.contains { $0.isDemo } }
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    NavigationLink(value: HistoryRoute.list) {
                        Label("История тренировок", systemImage: "clock.arrow.circlepath")
                    }
                } footer: { Text("Удалить или поправить прошлые тренировки, сменить у них период.") }

                Section {
                    Button { importMode = .program; showImporter = true } label: {
                        Label("Импорт программы (JSON)", systemImage: "doc.badge.plus")
                    }
                    Link(destination: URL(string: "https://github.com/Nikita-s-analyst/fitness-track-PWA/blob/main/docs/program-format.md")!) {
                        Label("Формат файла программы", systemImage: "questionmark.circle")
                    }
                } header: { Text("Программа") } footer: { Text("Обновляет и добавляет шаблоны и упражнения по названию. История тренировок не трогается, ничего не удаляется.") }

                Section {
                    LabeledContent("Последний бэкап", value: lastBackupTS > 0
                                   ? Fmt.longDay(Date(timeIntervalSince1970: lastBackupTS)) : "ни разу")
                    LabeledContent("Тренировок", value: "\(finished.count)")
                    LabeledContent("Подходов", value: "\(sets.count)")
                    Button { export() } label: { Label("Сделать бэкап (JSON)", systemImage: "square.and.arrow.up") }
                    Button { importMode = .backup; showImporter = true } label: { Label("Восстановить из бэкапа", systemImage: "square.and.arrow.down") }
                } header: { Text("Бэкап") } footer: { Text("Сохраняй бэкап в iCloud Drive или на комп — данные хранятся только на телефоне. Восстановление полностью заменяет текущие данные.\n\nАвтокопии: раз в день приложение само сохраняет бэкап в «Файлы» → На iPhone → Трекер → Бэкапы (7 последних). Там же копии базы перед каждым обновлением. От потери телефона они не спасают.") }

                Section {
                    if hasDemo {
                        Button("Удалить демо-тренировки", role: .destructive) { confirmDemoDelete = true }
                    } else {
                        Button("Загрузить демо-тренировки") {
                            Seed.addDemo(ctx)
                            toast = "Демо-тренировки загружены"
                        }
                    }
                } header: { Text("Демо-данные") } footer: { Text("Демо-история нужна, чтобы посмотреть графики. Твои тренировки она не затрагивает.") }

                Section {
                    if let e = expiry {
                        let d = Signing.daysLeft(until: e)
                        LabeledContent("Подпись действует до", value: Fmt.longDay(e))
                        LabeledContent("Осталось", value: d > 0 ? "\(d) \(Fmt.plural(d, "день", "дня", "дней"))" : "сегодня последний день")
                            .foregroundStyle(d <= 1 ? Color.orange : Color.primary)
                    } else {
                        LabeledContent("Подпись", value: "срок неизвестен")
                    }
                    LabeledContent("Версия", value: version)
                    LabeledContent("Live Activity", value: LiveActivityManager.shared.statusText)
                } footer: {
                    Text("Накануне истечения подписи в 19:00 придёт напоминание переподписать приложение через Sideloadly.")
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Ещё")
            .navigationDestination(for: HistoryRoute.self) { r in
                switch r {
                case .list: HistoryView()
                case .workout(let id): WorkoutEditView(id: id)
                }
            }
            .onAppear(perform: applyLaunchScreen)
            .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json,
                          defaultFilename: "fitness-backup-\(Date.now.formatted(.iso8601.year().month().day()))") { result in
                if case .success = result { Persistence.markManualBackup(); toast = "Бэкап сохранён" }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): importMode == .program ? readProgram(url) : readImport(url)
                case .failure(let e): toast = e.localizedDescription
                }
            }
            .alert("Заменить все данные?", isPresented: Binding(get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } })) {
                Button("Заменить", role: .destructive) { applyImport() }
                Button("Отмена", role: .cancel) { pendingImport = nil }
            } message: {
                Text("В файле тренировок: \(pendingImport?.workouts.filter { $0.finishedAt != nil }.count ?? 0). Текущие данные будут удалены.")
            }
            .confirmationDialog("Удалить все демо-тренировки?", isPresented: $confirmDemoDelete, titleVisibility: .visible) {
                Button("Удалить", role: .destructive) {
                    let n = Seed.deleteDemo(ctx)
                    toast = "Удалено: \(n)"
                }
            }
            .sheet(item: $programCheck) { box in
                ProgramImportSheet(check: box.check) { toast = "Программа загружена" }
            }
            .overlay(alignment: .top) { ToastView(text: $toast) }
        }
    }

    private func applyLaunchScreen() {
        guard path.isEmpty else { return }
        switch LaunchArgs.screen {
        case "history": path = [.list]
        case "edit":
            if let w = finished.max(by: { $0.startedAt < $1.startedAt }) { path = [.list, .workout(w.persistentModelID)] }
        default: break
        }
    }

    private func readProgram(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { toast = "Не удалось прочитать файл"; return }
        programCheck = ProgramCheckBox(check: ProgramImport.check(data, in: ctx))
    }

    private func export() {
        do {
            exportDoc = BackupDocument(data: try Backup.export(ctx))
            showExporter = true
        } catch {
            toast = "Не удалось сделать экспорт: \(error.localizedDescription)"
        }
    }

    private func readImport(_ url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            pendingImport = try Backup.decode(try Data(contentsOf: url))
        } catch {
            toast = (error as? LocalizedError)?.errorDescription ?? "Не удалось прочитать файл"
        }
    }

    private func applyImport() {
        guard let f = pendingImport else { return }
        pendingImport = nil
        do {
            try Backup.restore(f, into: ctx)
            toast = "Данные восстановлены"
        } catch {
            toast = "Ошибка импорта: \(error.localizedDescription)"
        }
    }
}

struct ProgramCheckBox: Identifiable {
    let id = UUID()
    let check: ProgramCheck
}

/// Результат проверки файла программы: ошибки или предпросмотр изменений
struct ProgramImportSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    let check: ProgramCheck
    var onApplied: () -> Void

    var body: some View {
        NavigationStack {
            List {
                switch check {
                case .failed(let issues):
                    Section {
                        Label("Файл не загружен: \(issues.count) \(Fmt.plural(issues.count, "ошибка", "ошибки", "ошибок"))", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(Color.bad)
                    } footer: { Text("Исправь файл и загрузи снова. Ничего не изменено.") }
                    Section("Ошибки") {
                        ForEach(issues) { i in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(i.place).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                                Text(i.message).font(.subheadline)
                            }
                            .padding(.vertical, 2)
                        }
                    }
                case .ok(let plan):
                    Section {
                        Label("Файл в порядке", systemImage: "checkmark.seal.fill").foregroundStyle(Color.good)
                    } footer: { Text("История тренировок не изменится. Прошлые веса подтянутся по названиям упражнений.") }
                    group("Обновятся шаблоны", plan.updatedTemplates, "arrow.triangle.2.circlepath")
                    group("Новые шаблоны", plan.newTemplates, "plus.circle")
                    group("Новые упражнения", plan.newExercises, "plus")
                    group("Не тронуты (нет в файле)", plan.untouchedTemplates, "minus.circle")
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Импорт программы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                if case .ok(let plan) = check {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Применить") {
                            ProgramImport.apply(plan, in: ctx)
                            onApplied()
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func group(_ title: String, _ names: [String], _ icon: String) -> some View {
        if !names.isEmpty {
            Section("\(title): \(names.count)") {
                ForEach(names, id: \.self) { Label($0, systemImage: icon) }
            }
        }
    }
}
