import Foundation
import SwiftData

/// Показатели тела, которые вводятся вручную
enum BodyMetric: String, CaseIterable, Identifiable, Codable {
    case height, weight, waist, neck, chest, shoulders, bicepsL, bicepsR, forearm, hips, thighL, thighR, calf
    var id: String { rawValue }

    var title: String {
        switch self {
        case .height: return "Рост"
        case .weight: return "Вес"
        case .waist: return "Талия"
        case .neck: return "Шея"
        case .chest: return "Грудь"
        case .shoulders: return "Плечи"
        case .bicepsL: return "Бицепс левый"
        case .bicepsR: return "Бицепс правый"
        case .forearm: return "Предплечье"
        case .hips: return "Ягодицы"
        case .thighL: return "Бедро левое"
        case .thighR: return "Бедро правое"
        case .calf: return "Голень"
        }
    }
    var unit: String { self == .weight ? "кг" : "см" }
    /// Допустимые значения — защита от опечаток
    var validRange: ClosedRange<Double> {
        switch self {
        case .height: return 100...250
        case .weight: return 30...300
        default: return 10...250
        }
    }
    /// Что показывается в профиле (рост — отдельно)
    static var tracked: [BodyMetric] { allCases.filter { $0 != .height } }
}

@Model
final class BodyEntry {
    var date: Date
    var metricRaw: String
    var value: Double
    var isDemo: Bool = false

    init(date: Date, metric: BodyMetric, value: Double) {
        self.date = date
        self.metricRaw = metric.rawValue
        self.value = value
    }

    var metric: BodyMetric? { BodyMetric(rawValue: metricRaw) }
}

/// Производные показатели, которые считаются из замеров
enum DerivedMetric: String, CaseIterable, Identifiable {
    case bmi, waistToHeight, bodyFat
    var id: String { rawValue }
    var title: String {
        switch self {
        case .bmi: return "ИМТ"
        case .waistToHeight: return "Талия / рост"
        case .bodyFat: return "% жира"
        }
    }
    var unit: String { self == .bodyFat ? "%" : "" }
    var digits: Int { self == .waistToHeight ? 2 : 1 }
    var note: String {
        switch self {
        case .bmi:
            return "Вес / рост² (м). Шкала ВОЗ: меньше 18,5 — недостаток, 18,5–25 — норма, 25–30 — избыточный, от 30 — ожирение. Не отличает мышцы от жира: у тренированных завышает."
        case .waistToHeight:
            return "Талия / рост. Простой индикатор жира на животе: до 0,5 — норма, 0,5–0,6 — повышенный риск, от 0,6 — высокий."
        case .bodyFat:
            return "Оценка по формуле ВМС США для мужчин (рост, талия, шея). Погрешность — несколько процентов, но динамику показывает хорошо. Талию мерь на уровне пупка, шею — под кадыком."
        }
    }
}

struct Level {
    let text: String
    let good: Bool?   // nil — нейтрально
}

enum BodyCalc {
    static func bmi(weight: Double, heightCm: Double) -> Double? {
        guard weight > 0, heightCm > 0 else { return nil }
        let m = heightCm / 100
        return weight / (m * m)
    }

    static func bmiLevel(_ v: Double) -> Level {
        switch v {
        case ..<18.5: return Level(text: "недостаток веса", good: false)
        case ..<25: return Level(text: "норма", good: true)
        case ..<30: return Level(text: "избыточный вес", good: false)
        case ..<35: return Level(text: "ожирение I ст.", good: false)
        case ..<40: return Level(text: "ожирение II ст.", good: false)
        default: return Level(text: "ожирение III ст.", good: false)
        }
    }

    static func waistToHeight(waist: Double, heightCm: Double) -> Double? {
        guard waist > 0, heightCm > 0 else { return nil }
        return waist / heightCm
    }

    static func whtrLevel(_ v: Double) -> Level {
        switch v {
        case ..<0.5: return Level(text: "норма", good: true)
        case ..<0.6: return Level(text: "повышенный риск", good: false)
        default: return Level(text: "высокий риск", good: false)
        }
    }

    /// % жира, формула ВМС США (мужчины, сантиметры)
    static func navyBodyFat(heightCm: Double, waist: Double, neck: Double) -> Double? {
        guard heightCm > 0, waist > neck, neck > 0 else { return nil }
        let v = 495 / (1.0324 - 0.19077 * log10(waist - neck) + 0.15456 * log10(heightCm)) - 450
        return v.isFinite && v > 0 ? v : nil
    }

    static func bodyFatLevel(_ v: Double) -> Level {
        switch v {
        case ..<6: return Level(text: "соревновательная форма", good: nil)
        case ..<14: return Level(text: "атлетично", good: true)
        case ..<18: return Level(text: "в форме", good: true)
        case ..<25: return Level(text: "средне", good: nil)
        default: return Level(text: "много жира", good: false)
        }
    }

    // MARK: выборки

    static func entries(_ all: [BodyEntry], _ m: BodyMetric) -> [BodyEntry] {
        all.filter { $0.metricRaw == m.rawValue }.sorted { $0.date < $1.date }
    }

    static func latest(_ all: [BodyEntry], _ m: BodyMetric) -> Double? { entries(all, m).last?.value }

    /// Последнее значение показателя на дату (включительно)
    static func value(_ all: [BodyEntry], _ m: BodyMetric, at date: Date) -> Double? {
        entries(all, m).last { $0.date <= date }?.value
    }

    static func points(_ all: [BodyEntry], _ m: BodyMetric) -> [BodyPoint] {
        entries(all, m).map { BodyPoint(date: $0.date, value: $0.value) }
    }

    /// Скользящее среднее за 7 дней — сглаживает скачки веса из-за воды
    static func rollingAverage(_ pts: [BodyPoint], days: Double = 7) -> [BodyPoint] {
        pts.map { p in
            let window = pts.filter { $0.date <= p.date && $0.date > p.date.addingTimeInterval(-days * 86400) }
            return BodyPoint(date: p.date, value: window.map(\.value).reduce(0, +) / Double(window.count))
        }
    }

    /// История производного показателя: считается на даты замеров нужных величин
    static func derived(_ all: [BodyEntry], _ d: DerivedMetric) -> [BodyPoint] {
        let base: BodyMetric = d == .bmi ? .weight : .waist
        return entries(all, base).compactMap { e -> BodyPoint? in
            guard let h = value(all, .height, at: e.date) ?? latest(all, .height) else { return nil }
            let v: Double?
            switch d {
            case .bmi: v = bmi(weight: e.value, heightCm: h)
            case .waistToHeight: v = waistToHeight(waist: e.value, heightCm: h)
            case .bodyFat:
                guard let neck = value(all, .neck, at: e.date) else { return nil }
                v = navyBodyFat(heightCm: h, waist: e.value, neck: neck)
            }
            return v.map { BodyPoint(date: e.date, value: $0) }
        }
    }

    static func level(_ d: DerivedMetric, _ v: Double) -> Level {
        switch d {
        case .bmi: return bmiLevel(v)
        case .waistToHeight: return whtrLevel(v)
        case .bodyFat: return bodyFatLevel(v)
        }
    }

    /// Сохранить замер; пустые поля пропускаются. Возвращает ошибку валидации или nil.
    @discardableResult
    static func save(_ values: [BodyMetric: Double], date: Date, in ctx: ModelContext) -> String? {
        for (m, v) in values where !m.validRange.contains(v) {
            return "\(m.title): \(Fmt.num(v)) \(m.unit) — похоже на опечатку (допустимо \(Int(m.validRange.lowerBound))–\(Int(m.validRange.upperBound)))"
        }
        guard !values.isEmpty else { return "Заполни хотя бы одно поле" }
        for (m, v) in values { ctx.insert(BodyEntry(date: date, metric: m, value: v)) }
        WorkoutService.save(ctx)
        return nil
    }
}

struct BodyPoint: Identifiable {
    let id = UUID()
    let date: Date
    let value: Double
}
