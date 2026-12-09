import Foundation

/// 이미 만들어진(열어본) 운동 세션 기록
public struct SessionRecord: Codable, Hashable, Sendable {
    public let day: DayKey
    public let split: SplitDay

    public init(day: DayKey, split: SplitDay) {
        self.day = day
        self.split = split
    }
}

public enum DayAssignment: Equatable, Sendable {
    case rest
    case train(split: SplitDay, rotationIndex: Int)
}

/// 순차 방식: 오늘 분할은 "마지막으로 한 분할의 다음". 하루를 빠뜨려도 순서가 밀리지 않는다.
/// 회차(rotationIndex) = 그 분할을 지금까지 몇 번 했는지 → 같은 분할이라도 매번 다른 조합.
public enum RotationService {
    public static func assignment(
        for day: DayKey,
        restWeekdays: Set<Int>,
        history: [SessionRecord],
        calendar: Calendar = .fitCore
    ) -> DayAssignment {
        if restWeekdays.contains(day.weekday(calendar: calendar)) { return .rest }
        let before = history.filter { $0.day < day }.sorted { $0.day < $1.day }
        let split = before.last?.split.next ?? .push
        return .train(split: split, rotationIndex: before.filter { $0.split == split }.count)
    }

    /// 앞으로 며칠을 모두 한다고 가정한 일정 (미리보기·알림 문구용)
    public static func projectedSchedule(
        from start: DayKey,
        days: Int,
        restWeekdays: Set<Int>,
        history: [SessionRecord],
        calendar: Calendar = .fitCore
    ) -> [(day: DayKey, assignment: DayAssignment)] {
        var h = history.filter { $0.day < start }
        var out: [(DayKey, DayAssignment)] = []
        for i in 0..<max(days, 0) {
            let d = start.adding(days: i, calendar: calendar)
            let a = assignment(for: d, restWeekdays: restWeekdays, history: h, calendar: calendar)
            if case .train(let s, _) = a { h.append(SessionRecord(day: d, split: s)) }
            out.append((d, a))
        }
        return out
    }
}
