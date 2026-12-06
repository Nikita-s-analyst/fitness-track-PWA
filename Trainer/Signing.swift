import Foundation
import UserNotifications

/// Срок действия подписи: Sideloadly кладёт в приложение embedded.mobileprovision,
/// внутри — plist с ExpirationDate. Бесплатный Apple ID даёт 7 дней.
enum Signing {
    static func expirationDate(bundle: Bundle = .main) -> Date? {
        guard let url = bundle.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return expirationDate(fromProvision: data)
    }

    /// Профиль — это подписанный CMS-контейнер; plist внутри лежит открытым текстом
    static func expirationDate(fromProvision data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else { return nil }
        return plist["ExpirationDate"] as? Date
    }

    static func daysLeft(until expiry: Date, now: Date = .now, calendar: Calendar = .current) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiry)).day ?? 0
    }

    /// Последний день (или уже истекла) — показать плашку на главной
    static func isLastDay(_ expiry: Date, now: Date = .now) -> Bool { daysLeft(until: expiry, now: now) <= 0 }

    /// Время напоминания: накануне истечения в 19:00. nil — если это время уже прошло.
    static func reminderDate(for expiry: Date, now: Date = .now, calendar: Calendar = .current) -> Date? {
        guard let dayBefore = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: expiry)),
              let at = calendar.date(bySettingHour: 19, minute: 0, second: 0, of: dayBefore) else { return nil }
        return at > now ? at : nil
    }

    static let reminderID = "resign-reminder"

    /// Запланировать уведомление «завтра переподпиши». Разрешение спрашивается один раз.
    static func scheduleReminder() {
        guard let expiry = expirationDate(), let at = reminderDate(for: expiry) else { return }
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Завтра «Трекер» перестанет открываться"
            content.body = "Переподпиши его через Sideloadly тем же Apple ID. Приложение не удаляй — иначе пропадут данные."
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: at)
            let request = UNNotificationRequest(identifier: reminderID, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            center.removePendingNotificationRequests(withIdentifiers: [reminderID])
            center.add(request)
        }
    }
}
