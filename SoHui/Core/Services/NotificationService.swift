import Foundation
import UserNotifications

/// Quản lý thông báo nhắc khui hụi cục bộ (`UNUserNotificationCenter`).
/// Tuân thủ giới hạn tối đa 64 pending notifications của iOS bằng cách lập lịch tối đa 60 kỳ sắp tới gần nhất.
@MainActor
public final class NotificationService: ObservableObject {
    private static let maxScheduledNotifications = 60

    @Published public var reminderHour: Int
    @Published public var reminderMinute: Int

    private let periodRepo: HuiPeriodRepository
    private let settingsRepo: SettingsRepository

    public init(periodRepo: HuiPeriodRepository, settingsRepo: SettingsRepository) {
        self.periodRepo = periodRepo
        self.settingsRepo = settingsRepo
        self.reminderHour = settingsRepo.getInt(forKey: AppSettingKey.reminderHour, defaultValue: 8)
        self.reminderMinute = settingsRepo.getInt(forKey: AppSettingKey.reminderMinute, defaultValue: 0)
    }

    public func setReminderTime(hour: Int, minute: Int) async {
        reminderHour = max(0, min(23, hour))
        reminderMinute = max(0, min(59, minute))
        try? settingsRepo.setInt(reminderHour, forKey: AppSettingKey.reminderHour)
        try? settingsRepo.setInt(reminderMinute, forKey: AppSettingKey.reminderMinute)
        await rescheduleUpcomingNotifications()
    }

    public func requestAuthorizationIfNeeded() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    public func rescheduleUpcomingNotifications() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        center.removeAllPendingNotificationRequests()

        let todayISO = VietnamCalendar.todayISODate()
        guard let upcoming = try? periodRepo.fetchAllUpcomingPeriodsAcrossActiveGroups(fromISODate: todayISO, limit: 120) else {
            return
        }

        let cal = VietnamCalendar.calendar
        let now = Date()
        var candidates: [(fireDate: Date, identifier: String, title: String, body: String)] = []

        for (group, period) in upcoming {
            guard group.reminderEnabled,
                  let openingDate = VietnamCalendar.date(fromISODate: period.openingDate) else {
                continue
            }

            let daysBefore = max(0, group.reminderDaysBefore)
            guard let targetDay = cal.date(byAdding: .day, value: -daysBefore, to: openingDate) else { continue }
            var comps = cal.dateComponents([.year, .month, .day], from: targetDay)
            comps.hour = reminderHour
            comps.minute = reminderMinute
            comps.second = 0

            guard let fireDate = cal.date(from: comps), fireDate > now else { continue }

            let whenLabel: String
            switch daysBefore {
            case 0: whenLabel = "Hôm nay"
            case 1: whenLabel = "Ngày mai"
            default: whenLabel = "Còn \(daysBefore) ngày nữa"
            }

            let title = "Nhắc khui hụi: \(group.name)"
            let body = "\(whenLabel) là ngày khui Kỳ \(period.periodNumber) (\(VietnamCalendar.formatFullSlash(period.openingDate)))."
            let id = "sohui_period_\(period.id)"
            candidates.append((fireDate, id, title, body))
        }

        let sortedCandidates = candidates.sorted { $0.fireDate < $1.fireDate }
        for item in sortedCandidates.prefix(Self.maxScheduledNotifications) {
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            content.sound = .default

            let triggerComps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: item.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: triggerComps, repeats: false)
            let request = UNNotificationRequest(identifier: item.identifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }
}
