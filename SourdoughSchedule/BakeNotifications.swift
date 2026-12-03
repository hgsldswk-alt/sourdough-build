import UserNotifications
import UIKit

struct ScheduledAction: Codable {
    let bake: UUID
    let step: String
    let revision: Int
}

enum BakeNotifications {
    static let category = "sourdough.step"
    static let complete = "sourdough.complete"
    static let snooze = "sourdough.snooze"
    static let prefix = "sourdough."

    static func register() {
        let finish = UNNotificationAction(identifier: complete, title: L.t("step.complete-shift"), options: [])
        let later = UNNotificationAction(identifier: snooze, title: L.t("step.snooze"), options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [finish, later], intentIdentifiers: [])
        ])
    }

    static func request() async throws {
        _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
    }

    static func sync(_ state: KitchenData, pro: Bool, now: Date = .now) async -> String? {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral else {
            return state.requestedPermission && !state.bakes.isEmpty ? L.t("notification.off") : nil
        }
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return nil }
        let unrelated = pending.filter { !$0.identifier.hasPrefix(prefix) }.count
        let capacity = Swift.max(0, 64 - unrelated)
        var byMinute: [Date: [(ScheduledAction, String)]] = [:]
        for bake in state.bakes {
            for step in bake.steps where step.doneAt == nil && step.template.reminder {
                let due = step.snoozedUntil ?? step.due
                guard due > now else { continue }
                if step.template.kind.isCheck, let quiet = state.preferences.quiet,
                   quiet.contains(due, calendar: bake.calendar) { continue }
                byMinute[due, default: []].append((.init(bake: bake.id, step: step.id, revision: bake.revision),
                                                  "\(bake.recipe.title) · \(step.title)"))
            }
        }
        var desired: [UNNotificationRequest] = []
        if pro, let starter = state.starter {
            let content = UNMutableNotificationContent()
            content.title = L.t("starter.title")
            content.body = L.t("hint.feed")
            content.sound = .default
            var time = DateComponents()
            time.timeZone = TimeZone(identifier: starter.zone)
            time.hour = starter.minute / 60
            time.minute = starter.minute % 60
            time.weekday = starter.weekday
            if state.preferences.quiet?.contains(KitchenClock.matching(starter.minute, on: now,
                in: KitchenClock.calendar(starter.zone)) ?? now, calendar: KitchenClock.calendar(starter.zone)) != true {
                let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
                desired.append(.init(identifier: prefix + "starter", content: content, trigger: trigger))
            }
        }
        let utc = KitchenClock.calendar("GMT")
        for due in byMinute.keys.sorted() {
            guard let items = byMinute[due], let payload = try? JSONEncoder().encode(items.map({ $0.0 })) else { continue }
            let content = UNMutableNotificationContent()
            content.title = L.t("app.title")
            content.body = items.map { $0.1 }.joined(separator: "\n")
            content.sound = .default
            content.userInfo = ["actions": payload, "stamp": due.timeIntervalSince1970]
            if items.count == 1 { content.categoryIdentifier = category }
            var components = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: due)
            components.timeZone = utc.timeZone
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            desired.append(.init(identifier: prefix + "minute.\(Int(due.timeIntervalSince1970 / 60))",
                                 content: content, trigger: trigger))
        }
        let scheduled = Array(desired.prefix(capacity))
        let existing = Dictionary(uniqueKeysWithValues: pending.map { ($0.identifier, $0) })
        let keep = Set(scheduled.map(\.identifier))
        let removed = pending.map(\.identifier).filter { $0.hasPrefix(prefix) && !keep.contains($0) }
        center.removePendingNotificationRequests(withIdentifiers: removed)
        let delivered = await center.deliveredNotifications()
        guard !Task.isCancelled else { return nil }
        let liveRevisions = Dictionary(uniqueKeysWithValues: state.bakes.map { ($0.id, $0.revision) })
        let stale = delivered.compactMap { notification -> String? in
            let request = notification.request
            guard let payload = request.content.userInfo["actions"] as? Data,
                  let actions = try? JSONDecoder().decode([ScheduledAction].self, from: payload),
                  actions.contains(where: { liveRevisions[$0.bake] != $0.revision }) else { return nil }
            return request.identifier
        }
        center.removeDeliveredNotifications(withIdentifiers: stale)
        var failed = false
        for request in scheduled {
            guard !Task.isCancelled else { return nil }
            if let old = existing[request.identifier],
               old.content.body == request.content.body,
               (old.content.userInfo["actions"] as? Data) == (request.content.userInfo["actions"] as? Data),
               let oldTime = old.trigger as? UNCalendarNotificationTrigger,
               let newTime = request.trigger as? UNCalendarNotificationTrigger,
               oldTime.dateComponents == newTime.dateComponents { continue }
            do { try await center.add(request) }
            catch { failed = true }
        }
        if failed { return L.t("notification.failed") }
        if desired.count > capacity { return L.f("notification.capacity", desired.count - capacity) }
        return nil
    }
}

final class NotificationDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let received = Notification.Name("sourdough.notification.response")
    static var pending: (String, [ScheduledAction])?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions:
                     [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BakeNotifications.register()
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let action = response.actionIdentifier
        let payload = response.notification.request.content.userInfo["actions"] as? Data
        let items = payload.flatMap { try? JSONDecoder().decode([ScheduledAction].self, from: $0) } ?? []
        DispatchQueue.main.async {
            Self.pending = (action, items)
            NotificationCenter.default.post(name: Self.received, object: nil)
            completionHandler()
        }
    }
}
