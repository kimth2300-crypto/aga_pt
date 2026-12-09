import Foundation

public struct ReminderSettings: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var workoutHour: Int
    public var workoutMinute: Int
    /// 0이면 준비 알림 끔
    public var prepMinutesBefore: Int
    public var nagIntervalMinutes: Int
    public var nagMaxCount: Int
    /// 이 시각(시) 이후로는 재알림을 보내지 않는다
    public var quietHour: Int
    /// Calendar 규칙: 1 = 일요일
    public var restWeekdays: Set<Int>

    public init(
        enabled: Bool = true, workoutHour: Int = 19, workoutMinute: Int = 0, prepMinutesBefore: Int = 30,
        nagIntervalMinutes: Int = 60, nagMaxCount: Int = 3, quietHour: Int = 23, restWeekdays: Set<Int> = [1]
    ) {
        self.enabled = enabled
        self.workoutHour = workoutHour
        self.workoutMinute = workoutMinute
        self.prepMinutesBefore = prepMinutesBefore
        self.nagIntervalMinutes = nagIntervalMinutes
        self.nagMaxCount = nagMaxCount
        self.quietHour = quietHour
        self.restWeekdays = restWeekdays
    }
}

public struct PlannedNotification: Hashable, Sendable {
    public enum Kind: String, Sendable { case prep, start, nag, comeback }

    public let id: String
    public let kind: Kind
    public let day: DayKey
    public let fireDate: Date
    public let title: String
    public let body: String
}

/// 앞으로 보낼 로컬 알림 목록을 계산한다 (예약은 앱의 NotificationScheduler가 한다).
///
/// iOS는 대기 중인 로컬 알림을 앱당 64개까지만 유지하므로 60개 안에서 가까운 것부터 채우고,
/// 마지막에 "앱을 열어 달라"는 알림을 하나 둔다. 앱을 열 때마다 다시 계산해 갈아끼운다.
public enum NotificationPlanner {
    public static let budget = 60
    public static let reminderWindowDays = 14
    public static let nagWindowDays = 7
    public static let idPrefix = "workout."

    public static func plan(
        now: Date,
        settings: ReminderSettings,
        completedDays: Set<DayKey>,
        calendar: Calendar = .fitCore
    ) -> [PlannedNotification] {
        guard settings.enabled else { return [] }
        let today = DayKey(now, calendar: calendar)
        var items: [PlannedNotification] = []

        for offset in 0..<reminderWindowDays {
            let day = today.adding(days: offset, calendar: calendar)
            if settings.restWeekdays.contains(day.weekday(calendar: calendar)) || completedDays.contains(day) { continue }
            let start = day.date(hour: settings.workoutHour, minute: settings.workoutMinute, calendar: calendar)

            if settings.prepMinutesBefore > 0 {
                let t = start.addingTimeInterval(TimeInterval(-settings.prepMinutesBefore * 60))
                if t > now {
                    items.append(.init(id: "\(idPrefix)prep.\(day)", kind: .prep, day: day, fireDate: t,
                                       title: "\(settings.prepMinutesBefore)분 뒤 운동 시작",
                                       body: "물 챙기고 운동복으로 갈아입을 시간이에요. 오늘 루틴은 이미 준비돼 있어요."))
                }
            }
            if start > now {
                items.append(.init(id: "\(idPrefix)start.\(day)", kind: .start, day: day, fireDate: start,
                                   title: "운동 시간입니다",
                                   body: "첫 세트만 시작하면 절반은 한 거예요. 앱에서 오늘 루틴을 열어 보세요."))
            }
            guard offset < nagWindowDays, settings.nagIntervalMinutes > 0 else { continue }
            for n in 1...max(settings.nagMaxCount, 1) where settings.nagMaxCount > 0 {
                let t = start.addingTimeInterval(TimeInterval(n * settings.nagIntervalMinutes * 60))
                if DayKey(t, calendar: calendar) != day || calendar.component(.hour, from: t) >= settings.quietHour { break }
                if t > now {
                    let copy = nagCopy(n)
                    items.append(.init(id: "\(idPrefix)nag.\(day).\(n)", kind: .nag, day: day, fireDate: t,
                                       title: copy.title, body: copy.body))
                }
            }
        }

        items.sort { $0.fireDate < $1.fireDate }
        if items.count > budget - 1 { items = Array(items.prefix(budget - 1)) }

        // 창이 끝나기 전에 앱을 열게 해서 알림이 끊기지 않게 한다
        let lastDay = items.last?.day ?? today
        let comebackDay = lastDay.adding(days: 1, calendar: calendar)
        let comebackAt = comebackDay.date(hour: settings.workoutHour, minute: settings.workoutMinute, calendar: calendar)
        items.append(.init(id: "\(idPrefix)comeback", kind: .comeback, day: comebackDay, fireDate: comebackAt,
                           title: "알림 일정이 끝났어요",
                           body: "앱을 한 번 열어 주세요. 다음 2주 운동 알림을 다시 준비합니다."))
        return items
    }

    /// 반복될수록 단호하게. 마지막은 "최소 루틴"으로 문턱을 낮춘다.
    static func nagCopy(_ n: Int) -> (title: String, body: String) {
        switch n {
        case 1: ("아직 체크리스트가 비어 있어요", "지금 시작해도 늦지 않았어요. 준비운동부터 가볍게!")
        case 2: ("오늘 운동, 기다리고 있어요", "몸은 한 번의 운동을 기억하지 않지만, 꾸준함은 기억합니다.")
        default: ("딱 20분만 해볼까요?", "시간이 없다면 복합 운동 2개 + 유산소 5분만이라도. 0보다는 훨씬 낫습니다.")
        }
    }
}
