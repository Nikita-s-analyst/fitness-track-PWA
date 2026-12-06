import Foundation
import SwiftData

// Импорт программы тренировок из JSON (формат описан в docs/program-format.md).
// В отличие от бэкапа, не трогает историю: только создаёт/обновляет упражнения и шаблоны.
// Сопоставление по названию (регистр, лишние пробелы и ё/е не важны). Ничего не удаляет.

struct ProgramFile: Decodable {
    var format: String
    var version: Int
    var templates: [PTemplate]
}

struct PTemplate: Decodable {
    var name: String
    var exercises: [PExercise]
}

struct PExercise: Decodable {
    var name: String
    var group: String?
    var kind: String?
    var sets: Int
    var reps: [String: [Int]]
}

struct ProgramIssue: Identifiable, Equatable {
    let id = UUID()
    let place: String
    let message: String
    static func == (a: ProgramIssue, b: ProgramIssue) -> Bool { a.place == b.place && a.message == b.message }
}

struct ProgramPlan {
    let file: ProgramFile
    var updatedTemplates: [String] = []
    var newTemplates: [String] = []
    var newExercises: [String] = []
    var untouchedTemplates: [String] = []
}

enum ProgramCheck {
    case ok(ProgramPlan)
    case failed([ProgramIssue])
}

enum ProgramImport {
    static let format = "trainer-program"
    static let version = 1
    static let periodKeys = Period.allCases.map(\.rawValue)

    static func check(_ data: Data, in ctx: ModelContext) -> ProgramCheck {
        // 1. синтаксис
        guard (try? JSONSerialization.jsonObject(with: data)) != nil else {
            return .failed([ProgramIssue(place: "Файл", message: "Это не JSON или в нём синтаксическая ошибка (лишняя/пропущенная запятая, кавычка, скобка)")])
        }
        // 2. структура
        let file: ProgramFile
        do {
            file = try JSONDecoder().decode(ProgramFile.self, from: data)
        } catch let e as DecodingError {
            return .failed([describe(e)])
        } catch {
            return .failed([ProgramIssue(place: "Файл", message: error.localizedDescription)])
        }
        // 3. содержимое
        let existingEx = (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? []
        let existingTpl = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
        var issues = validate(file, existing: existingEx)
        if !issues.isEmpty { return .failed(issues) }

        var plan = ProgramPlan(file: file)
        let tplByName = Dictionary(existingTpl.map { (normalizedName($0.name), $0) }, uniquingKeysWith: { a, _ in a })
        let exNames = Set(existingEx.map { normalizedName($0.name) })
        var seenNew = Set<String>()
        for t in file.templates {
            if tplByName[normalizedName(t.name)] != nil { plan.updatedTemplates.append(t.name) } else { plan.newTemplates.append(t.name) }
            for e in t.exercises {
                let n = normalizedName(e.name)
                if !exNames.contains(n) && !seenNew.contains(n) { seenNew.insert(n); plan.newExercises.append(e.name.trimmed) }
            }
        }
        let inFile = Set(file.templates.map { normalizedName($0.name) })
        plan.untouchedTemplates = existingTpl.sorted { $0.position < $1.position }.map(\.name).filter { !inFile.contains(normalizedName($0)) }
        issues.removeAll()
        return .ok(plan)
    }

    static func validate(_ f: ProgramFile, existing: [Exercise]) -> [ProgramIssue] {
        var out: [ProgramIssue] = []
        func add(_ place: String, _ msg: String) { out.append(ProgramIssue(place: place, message: msg)) }

        if f.format != format { add("format", "Должно быть \"\(format)\", а сейчас \"\(f.format)\"") }
        if f.version != version { add("version", "Поддерживается версия \(version), а в файле \(f.version)") }
        if f.templates.isEmpty { add("templates", "Нет ни одного шаблона") }

        let existingKind = Dictionary(existing.map { (normalizedName($0.name), $0.kind) }, uniquingKeysWith: { a, _ in a })
        var kindInFile: [String: (ExerciseKind, String)] = [:]
        var tplNames = Set<String>()

        for (ti, t) in f.templates.enumerated() {
            let tName = t.name.trimmed
            let tp = tName.isEmpty ? "Шаблон №\(ti + 1)" : "Шаблон «\(tName)»"
            if tName.isEmpty { add(tp, "Пустое название шаблона") }
            else if !tplNames.insert(normalizedName(tName)).inserted { add(tp, "Шаблон с таким названием уже есть в файле") }
            if t.exercises.isEmpty { add(tp, "Нет ни одного упражнения") }

            var exNames = Set<String>()
            for (ei, e) in t.exercises.enumerated() {
                let eName = e.name.trimmed
                let ep = tp + " → " + (eName.isEmpty ? "упражнение №\(ei + 1)" : "«\(eName)»")
                let n = normalizedName(eName)
                if eName.isEmpty { add(ep, "Пустое название упражнения") }
                else if !exNames.insert(n).inserted { add(ep, "Упражнение повторяется в этом шаблоне") }

                if !(1...10).contains(e.sets) { add(ep, "sets = \(e.sets): подходов должно быть от 1 до 10") }

                // вид упражнения
                var kind: ExerciseKind? = nil
                if let k = e.kind {
                    if let parsed = ExerciseKind(rawValue: k) { kind = parsed }
                    else { add(ep, "kind = \"\(k)\": допустимо \"weight\" (с весом) или \"reps\" (свой вес)") }
                }
                if !eName.isEmpty, let kind {
                    if let ex = existingKind[n], ex != kind {
                        add(ep, "В приложении это упражнение \(kindTitle(ex)), а в файле — \(kindTitle(kind)). Убери kind или поставь \"\(ex.rawValue)\"")
                    }
                    if let prev = kindInFile[n], prev.0 != kind {
                        add(ep, "В другом месте файла («\(prev.1)») это упражнение указано как \(kindTitle(prev.0))")
                    } else if kindInFile[n] == nil {
                        kindInFile[n] = (kind, tName)
                    }
                }

                // диапазоны повторов по периодам
                for key in e.reps.keys where !periodKeys.contains(key) {
                    add(ep, "Неизвестный период \"\(key)\": допустимы light, medium, heavy")
                }
                for p in Period.allCases {
                    guard let r = e.reps[p.rawValue] else { add(ep, "Нет диапазона повторов для периода «\(p.title)» (\(p.rawValue))"); continue }
                    let pp = ep + " → \(p.rawValue)"
                    guard r.count == 2 else { add(pp, "Диапазон — это два числа [от, до], а сейчас \(r.count)"); continue }
                    if !(1...100).contains(r[0]) || !(1...100).contains(r[1]) { add(pp, "Повторы должны быть от 1 до 100") }
                    else if r[0] > r[1] { add(pp, "[\(r[0]), \(r[1])]: «от» больше, чем «до»") }
                }
            }
        }
        return out
    }

    static func apply(_ plan: ProgramPlan, in ctx: ModelContext) {
        var exByName: [String: Exercise] = [:]
        for e in (try? ctx.fetch(FetchDescriptor<Exercise>())) ?? [] { exByName[normalizedName(e.name)] = exByName[normalizedName(e.name)] ?? e }
        let templates = (try? ctx.fetch(FetchDescriptor<WorkoutTemplate>())) ?? []
        var tplByName: [String: WorkoutTemplate] = [:]
        for t in templates { tplByName[normalizedName(t.name)] = tplByName[normalizedName(t.name)] ?? t }
        var nextPos = (templates.map(\.position).max() ?? -1) + 1

        for pt in plan.file.templates {
            let t: WorkoutTemplate
            if let existing = tplByName[normalizedName(pt.name)] {
                t = existing
                t.name = pt.name.trimmed
                for item in t.items { ctx.delete(item) }
            } else {
                t = WorkoutTemplate(name: pt.name.trimmed, position: nextPos)
                nextPos += 1
                ctx.insert(t)
                tplByName[normalizedName(pt.name)] = t
            }
            for (i, pe) in pt.exercises.enumerated() {
                let n = normalizedName(pe.name)
                let ex: Exercise
                if let found = exByName[n] {
                    ex = found
                    if let g = pe.group?.trimmed, !g.isEmpty { ex.group = g }
                } else {
                    let kind = pe.kind.flatMap(ExerciseKind.init(rawValue:)) ?? .weight
                    let g = pe.group?.trimmed ?? ""
                    ex = Exercise(name: pe.name.trimmed, group: g.isEmpty ? "Другое" : g, kind: kind)
                    ctx.insert(ex)
                    exByName[n] = ex
                }
                var ranges: [Period: RepRange] = [:]
                for p in Period.allCases { if let r = pe.reps[p.rawValue], r.count == 2 { ranges[p] = RepRange(min: r[0], max: r[1]) } }
                let te = TemplateExercise(position: i, sets: pe.sets, ranges: ranges)
                ctx.insert(te)
                te.exercise = ex
                te.template = t
            }
        }
        WorkoutService.save(ctx)
    }

    private static func kindTitle(_ k: ExerciseKind) -> String { k == .weight ? "«с весом» (weight)" : "«свой вес» (reps)" }

    /// Человеческое описание ошибки декодирования: где и что не так
    static func describe(_ e: DecodingError) -> ProgramIssue {
        func path(_ keys: [CodingKey]) -> String {
            if keys.isEmpty { return "Файл" }
            return keys.map { k in k.intValue.map { "[\($0 + 1)]" } ?? k.stringValue }.joined(separator: " → ")
        }
        switch e {
        case .keyNotFound(let key, let ctx):
            return ProgramIssue(place: path(ctx.codingPath), message: "Нет обязательного поля \"\(key.stringValue)\"")
        case .typeMismatch(let type, let ctx):
            return ProgramIssue(place: path(ctx.codingPath), message: "Неверный тип значения (ожидалось: \(typeName(type)))")
        case .valueNotFound(let type, let ctx):
            return ProgramIssue(place: path(ctx.codingPath), message: "Пустое значение, а ожидалось: \(typeName(type))")
        case .dataCorrupted(let ctx):
            return ProgramIssue(place: path(ctx.codingPath), message: "Повреждённые данные: \(ctx.debugDescription)")
        @unknown default:
            return ProgramIssue(place: "Файл", message: "Не удалось прочитать файл")
        }
    }

    private static func typeName(_ t: Any.Type) -> String {
        let s = String(describing: t)
        if s.contains("Int") { return "целое число" }
        if s.contains("String") { return "строка в кавычках" }
        if s.contains("Array") { return "список [ ... ]" }
        if s.contains("Dictionary") { return "объект { ... }" }
        return s
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
