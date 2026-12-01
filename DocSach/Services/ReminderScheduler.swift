import Foundation
import UserNotifications

/// Lên lịch nhắc đọc sách trước mỗi khung giờ 10 phút (lặp lại hằng ngày).
enum ReminderScheduler {
    static let minutesBefore = 10
    private static let prefix = "reading-slot-"

    struct SlotInfo {
        let id: UUID
        let hour: Int
        let minute: Int
        let durationMinutes: Int
        let label: String
    }

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// Chạy lần lượt từng yêu cầu lên lịch để không bị chồng chéo khi gọi cùng lúc.
    private actor Serial {
        private var running: Task<Void, Never>?
        func run(_ work: @escaping @Sendable () async -> Void) async {
            let previous = running
            let task = Task {
                await previous?.value
                await work()
            }
            running = task
            await task.value
        }
    }
    private static let serial = Serial()

    static func reschedule(slots: [SlotInfo], goalMinutes: Int) async {
        let copy = slots
        await serial.run { await doReschedule(slots: copy, goalMinutes: goalMinutes) }
    }

    private static func doReschedule(slots: [SlotInfo], goalMinutes: Int) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let old = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !old.isEmpty { center.removePendingNotificationRequests(withIdentifiers: old) }

        guard !slots.isEmpty else { return }
        let status = await authorizationStatus()
        if status == .notDetermined {
            guard await requestAuthorization() else { return }
        } else if status == .denied {
            return
        }

        for slot in slots {
            let time = String(format: "%02d:%02d", slot.hour, slot.minute)
            let name = slot.label.isEmpty ? "" : " “\(slot.label)”"

            // Nhắc trước 10 phút
            var total = slot.hour * 60 + slot.minute - minutesBefore
            if total < 0 { total += 24 * 60 }
            let before = UNMutableNotificationContent()
            before.title = "📚 Còn 10 phút nữa là tới giờ đọc sách"
            before.body = "Khung giờ\(name) bắt đầu lúc \(time), đọc \(slot.durationMinutes) phút nhé. Mục tiêu hôm nay: \(goalMinutes) phút."
            before.sound = .default
            try? await center.add(UNNotificationRequest(
                identifier: prefix + slot.id.uuidString + "-before",
                content: before,
                trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: total / 60, minute: total % 60), repeats: true)))

            // Nhắc đúng giờ bắt đầu
            let start = UNMutableNotificationContent()
            start.title = "⏰ Đến giờ đọc sách rồi"
            start.body = "Khung giờ\(name) \(time): mở sách và đọc \(slot.durationMinutes) phút nào!"
            start.sound = .default
            try? await center.add(UNNotificationRequest(
                identifier: prefix + slot.id.uuidString + "-start",
                content: start,
                trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: slot.hour, minute: slot.minute), repeats: true)))
        }
    }

    /// Các lần nhắc sắp tới đã được hệ thống ghi nhận (để kiểm tra).
    static func upcoming() async -> [Date] {
        let pending = await UNUserNotificationCenter.current().pendingNotificationRequests()
        return pending.filter { $0.identifier.hasPrefix(prefix) }
            .compactMap { ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() }
            .sorted()
    }

    static func sendTest() async {
        if await authorizationStatus() == .notDetermined { _ = await requestAuthorization() }
        let content = UNMutableNotificationContent()
        content.title = "📚 Thử nhắc nhở"
        content.body = "Thông báo đang hoạt động. Bạn sẽ được nhắc trước mỗi khung giờ đọc 10 phút."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false)
        try? await UNUserNotificationCenter.current()
            .add(UNNotificationRequest(identifier: "test-\(UUID().uuidString)", content: content, trigger: trigger))
    }
}
