import Foundation
import SwiftData

/// Справочник упражнений из free-exercise-db (общественное достояние), переведён на русский.
/// Лежит в приложении (Resources/exercises.json), подтягивается в базу при запуске.
struct CatalogEntry: Decodable {
    let name: String
    let group: String
    let muscle: String
    let mechanic: String?
    let equipment: String?
    let kind: String
}

enum Catalog {
    /// Поднять, если меняется exercises.json — тогда справочник синхронизируется заново
    static let version = 1
    private static let versionKey = "catalogVersion"

    static func load() -> [CatalogEntry] {
        guard let url = Bundle.main.url(forResource: "exercises", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([CatalogEntry].self, from: data)) ?? []
    }

    /// Добавляет недостающие упражнения справочника и дополняет данными существующие (по названию).
    /// Ничего не удаляет и не переименовывает.
    static func sync(_ ctx: ModelContext, entries: [CatalogEntry] = load(), force: Bool = false) {
        let defaults = UserDefaults.standard
        guard force || defaults.integer(forKey: versionKey) < version else { return }
        guard !entries.isEmpty else { return }
        let existing = (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? []
        var byName: [String: Exercise] = [:]
        for e in existing { byName[normalizedName(e.name)] = byName[normalizedName(e.name)] ?? e }
        for c in entries {
            let n = normalizedName(c.name)
            if let e = byName[n] {
                if e.muscle == nil { e.muscle = c.muscle }
                if e.mechanic == nil { e.mechanic = c.mechanic }
                if e.equipment == nil { e.equipment = c.equipment }
            } else {
                let e = Exercise(name: c.name, group: c.group, kind: ExerciseKind(rawValue: c.kind) ?? .weight)
                e.muscle = c.muscle
                e.mechanic = c.mechanic
                e.equipment = c.equipment
                ctx.insert(e)
                byName[n] = e
            }
        }
        WorkoutService.save(ctx)
        defaults.set(version, forKey: versionKey)
    }

    /// Аналоги для замены: та же основная мышца (или группа), выше — тот же тип и оборудование, уже знакомые
    static func analogs(for ex: Exercise, among all: [Exercise], used: Set<PersistentIdentifier>, limit: Int = 12) -> [Exercise] {
        let candidates = all.filter { e in
            guard e.persistentModelID != ex.persistentModelID else { return false }
            if let m = ex.muscle, let em = e.muscle { return m == em }
            return e.group == ex.group
        }
        func score(_ e: Exercise) -> Int {
            var s = 0
            if let m = ex.mechanic, e.mechanic == m { s += 4 }
            if let q = ex.equipment, e.equipment == q { s += 2 }
            if used.contains(e.persistentModelID) { s += 3 }
            if e.kind == ex.kind { s += 1 }
            return s
        }
        let scored: [(ex: Exercise, score: Int)] = candidates.map { ($0, score($0)) }
        let sorted = scored.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.ex.name.localizedStandardCompare(b.ex.name) == .orderedAscending
        }
        return Array(sorted.prefix(limit).map { $0.ex })
    }
}

/// Поиск упражнений: регистр и ё/е не важны; слова запроса совпадают по началу слова в названии,
/// подходит упражнение хотя бы с одним совпадением; совпадение с группой или мышцей («пресс», «ягодицы»)
/// выдаёт все упражнения группы. Выше — где совпало больше слов, потом — уже делал.
enum ExerciseSearch {
    static func words(_ s: String) -> [String] {
        normalizedName(s)
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    static func rank(_ query: String, in all: [Exercise], used: Set<PersistentIdentifier> = []) -> [Exercise] {
        let q = words(query)
        guard !q.isEmpty else { return [] }
        var scored: [(Exercise, Int)] = []
        for e in all {
            let nameWords = words(e.name)
            let tagWords = words(e.group) + words(e.muscle ?? "")
            var hits = 0
            var nameHits = 0
            for w in q {
                if nameWords.contains(where: { $0.hasPrefix(w) }) { hits += 1; nameHits += 1 }
                else if tagWords.contains(where: { $0.hasPrefix(w) }) { hits += 1 }
            }
            guard hits > 0 else { continue }
            var score = hits * 10 + nameHits   // при равенстве выше совпадение в названии, а не в группе
            if hits == q.count { score += 100 }
            if used.contains(e.persistentModelID) { score += 3 }
            scored.append((e, score))
        }
        let sorted = scored.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending
        }
        return sorted.map { $0.0 }
    }

    /// Упражнения, которые уже делал (есть в любой тренировке или шаблоне)
    static func usedIDs(_ all: [Exercise]) -> Set<PersistentIdentifier> {
        Set(all.filter { !$0.workoutItems.isEmpty || !$0.templateItems.isEmpty }.map(\.persistentModelID))
    }
}
