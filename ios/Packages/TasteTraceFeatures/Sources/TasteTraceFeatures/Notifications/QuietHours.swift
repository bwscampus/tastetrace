import Foundation

/// A daily window in which no TasteTrace reminder is delivered, e.g. 22:00 to
/// 07:00. Reminders are scheduled on this device, so the window is stored here
/// too rather than on the account.
public struct QuietHours: Codable, Equatable, Sendable {
    public var enabled: Bool
    /// "HH:mm", inclusive.
    public var start: String
    /// "HH:mm", exclusive. Earlier than `start` means the window runs past midnight.
    public var end: String

    public init(enabled: Bool = false, start: String = "22:00", end: String = "07:00") {
        self.enabled = enabled; self.start = start; self.end = end
    }

    public static let off = QuietHours()

    /// True when a reminder at this time of day falls inside the window.
    public func contains(hour: Int, minute: Int) -> Bool {
        guard enabled,
              let (startHour, startMinute) = ReminderScheduler.parse(start),
              let (endHour, endMinute) = ReminderScheduler.parse(end) else { return false }
        let t = hour * 60 + minute
        let from = startHour * 60 + startMinute
        let to = endHour * 60 + endMinute
        if from == to { return false }
        return from < to ? (t >= from && t < to) : (t >= from || t < to)
    }

    // MARK: Storage

    static let defaultsKey = "tastetrace.quietHours"

    public static func load(from defaults: UserDefaults = .standard) -> QuietHours {
        guard let data = defaults.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode(QuietHours.self, from: data) else { return .off }
        return saved
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
