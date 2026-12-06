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
    @State private var pendingImport: BackupFile?
    @State private var confirmDemoDelete = false
    @State private var toast: String?

    private var hasDemo: Bool { finished.contains { $0.isDemo } }
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Тренировок", value: "\(finished.count)")
                    LabeledContent("Подходов", value: "\(sets.count)")
                    Button { export() } label: { Label("Экспорт в JSON", systemImage: "square.and.arrow.up") }
                    Button { showImporter = true } label: { Label("Импорт из JSON", systemImage: "square.and.arrow.down") }
                } header: { Text("Данные") } footer: { Text("Экспорт сохраняет все данные в один файл (формат совместим со старой веб-версией). Импорт полностью заменяет текущие данные.") }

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
                    LabeledContent("Версия", value: version)
                }
            }
            .scrollContentBackground(.hidden)
            .background { AppBackground() }
            .navigationTitle("Ещё")
            .fileExporter(isPresented: $showExporter, document: exportDoc, contentType: .json,
                          defaultFilename: "fitness-backup-\(Date.now.formatted(.iso8601.year().month().day()))") { result in
                if case .success = result { toast = "Бэкап сохранён" }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url): readImport(url)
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
            .overlay(alignment: .top) { ToastView(text: $toast) }
        }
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
