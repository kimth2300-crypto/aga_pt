import Foundation

extension Calendar {
    /// 앱 전체에서 쓰는 달력. 날짜 경계는 한국 시간 기준, 주 시작은 월요일.
    public static let fitCore: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Seoul")!
        c.locale = Locale(identifier: "ko_KR")
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        return c
    }()
}

/// 하루를 가리키는 키 ("yyyy-MM-dd"). 시각과 무관하게 날짜만 비교한다.
public struct DayKey: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .fitCore) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public init?(string: String) {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public var string: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { string }

    /// 그날 00:00
    public func date(calendar: Calendar = .fitCore) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// 그날 hour:minute
    public func date(hour: Int, minute: Int, calendar: Calendar = .fitCore) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    public func adding(days: Int, calendar: Calendar = .fitCore) -> DayKey {
        DayKey(calendar.date(byAdding: .day, value: days, to: date(calendar: calendar))!, calendar: calendar)
    }

    public func days(to other: DayKey, calendar: Calendar = .fitCore) -> Int {
        calendar.dateComponents([.day], from: date(calendar: calendar), to: other.date(calendar: calendar)).day!
    }

    /// Calendar 규칙 그대로: 1 = 일요일 … 7 = 토요일
    public func weekday(calendar: Calendar = .fitCore) -> Int {
        calendar.component(.weekday, from: date(calendar: calendar))
    }

    public func weekdayNameKo(calendar: Calendar = .fitCore) -> String {
        DayKey.weekdayNamesKo[weekday(calendar: calendar) - 1]
    }

    public static let weekdayNamesKo = ["일", "월", "화", "수", "목", "금", "토"]

    public static func < (a: DayKey, b: DayKey) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

extension DayKey: Codable {
    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let k = DayKey(string: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "잘못된 날짜: \(s)"))
        }
        self = k
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(string)
    }
}
