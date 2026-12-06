import Foundation
import SwiftData

// MARK: - Версии схемы базы

/// Версия 1 — структура базы на момент начала реального использования.
/// Правило: любое изменение моделей = новая версия (SchemaV2…) + явный шаг в MigrationPlan.
/// Старые версии при этом замораживаются копией моделей внутри своего enum.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { allModelTypes }
}

enum TrainerMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum Persistence {
    @MainActor
    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        let schema = Schema(versionedSchema: SchemaV1.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, migrationPlan: TrainerMigrationPlan.self, configurations: [config])
    }

    // MARK: папки

    static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    /// Видна в «Файлах»: На iPhone → Трекер → Бэкапы
    static var backupsDir: URL { documents.appendingPathComponent("Бэкапы", isDirectory: true) }
    static var storeCopiesDir: URL { backupsDir.appendingPathComponent("Копии базы перед обновлением", isDirectory: true) }
    static var defaultStoreURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("default.store")
    }

    static var currentBuild: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v)-\(b)"
    }

    // MARK: копия базы перед обновлением

    /// Если сборка поменялась — копируем файлы базы ДО того, как её откроет новая версия приложения.
    /// Хранятся 3 последние копии.
    static func copyStoreIfBuildChanged(store: URL = defaultStoreURL, into dir: URL = storeCopiesDir,
                                        build: String = currentBuild, defaults: UserDefaults = .standard, now: Date = .now) {
        let key = "lastLaunchedBuild"
        let last = defaults.string(forKey: key)
        defer { defaults.set(build, forKey: key) }
        guard let last, last != build else { return }           // первый запуск или та же сборка
        let fm = FileManager.default
        guard fm.fileExists(atPath: store.path) else { return }
        let stamp = ISO8601DateFormatter.string(from: now, timeZone: .current, formatOptions: [.withFullDate, .withTime])
            .replacingOccurrences(of: ":", with: "-")
        let target = dir.appendingPathComponent("\(stamp) (было \(last))", isDirectory: true)
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: store.path + suffix)
                if fm.fileExists(atPath: src.path) {
                    try fm.copyItem(at: src, to: target.appendingPathComponent(src.lastPathComponent))
                }
            }
            try prune(dir, keep: 3)
        } catch {
            print("store copy failed:", error)
        }
    }

    // MARK: автокопии JSON

    /// Раз в день кладёт JSON-бэкап в «Бэкапы», хранит 7 последних. Только если есть свои данные.
    @MainActor @discardableResult
    static func autoBackupIfNeeded(_ ctx: ModelContext, dir: URL = backupsDir, defaults: UserDefaults = .standard, now: Date = .now) -> URL? {
        let key = "lastAutoBackup"
        if let last = defaults.object(forKey: key) as? Date, now.timeIntervalSince(last) < 20 * 3600 { return nil }
        guard hasOwnData(ctx) else { return nil }
        do {
            let data = try Backup.export(ctx)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let name = "Автокопия " + now.formatted(.iso8601.year().month().day()) + ".json"
            let url = dir.appendingPathComponent(name)
            try data.write(to: url, options: .atomic)
            try prune(dir, keep: 7, prefix: "Автокопия ")
            defaults.set(now, forKey: key)
            return url
        } catch {
            print("auto backup failed:", error)
            return nil
        }
    }

    /// Есть ли что терять: свои (не демо) тренировки или замеры
    @MainActor
    static func hasOwnData(_ ctx: ModelContext) -> Bool {
        let w = FetchDescriptor<Workout>(predicate: #Predicate { $0.isDemo == false && $0.finishedAt != nil })
        let b = FetchDescriptor<BodyEntry>(predicate: #Predicate { $0.isDemo == false })
        return ((try? ctx.fetchCount(w)) ?? 0) + ((try? ctx.fetchCount(b)) ?? 0) > 0
    }

    // MARK: напоминание о ручном бэкапе

    static let manualBackupKey = "lastManualBackup"

    static func markManualBackup(_ defaults: UserDefaults = .standard, now: Date = .now) {
        defaults.set(now.timeIntervalSince1970, forKey: manualBackupKey)
    }

    static func lastManualBackup(_ defaults: UserDefaults = .standard) -> Date? {
        let t = defaults.double(forKey: manualBackupKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// Напоминать, если есть свои данные и ручного бэкапа не было 7+ дней (или не было вообще)
    static func shouldRemindBackup(hasOwnData: Bool, lastBackup: Date?, now: Date = .now) -> Bool {
        guard hasOwnData else { return false }
        guard let last = lastBackup else { return true }
        return now.timeIntervalSince(last) >= 7 * 86400
    }

    // MARK: служебное

    /// Оставить `keep` самых новых элементов папки (по имени — в начале дата)
    static func prune(_ dir: URL, keep: Int, prefix: String? = nil) throws {
        let fm = FileManager.default
        var items = try fm.contentsOfDirectory(atPath: dir.path)
        if let prefix { items = items.filter { $0.hasPrefix(prefix) } }
        let sorted = items.sorted(by: >)
        for name in sorted.dropFirst(keep) { try fm.removeItem(at: dir.appendingPathComponent(name)) }
    }
}
