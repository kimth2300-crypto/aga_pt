import Foundation

public enum StreakCalculator {
    /// 연속 운동 기록 (휴식 요일은 건너뛰고, 운동해야 하는 날을 빠뜨리면 끊긴다).
    /// 오늘 아직 안 했으면 어제부터 센다 — 저녁 운동 전에 0으로 보이지 않게.
    public static func currentStreak(
        completed: Set<DayKey>, restWeekdays: Set<Int>, today: DayKey, calendar: Calendar = .fitCore
    ) -> Int {
        var day = completed.contains(today) ? today : today.adding(days: -1, calendar: calendar)
        var streak = 0
        for _ in 0..<3650 {
            if completed.contains(day) {
                streak += 1
            } else if !restWeekdays.contains(day.weekday(calendar: calendar)) {
                break
            }
            day = day.adding(days: -1, calendar: calendar)
        }
        return streak
    }

    /// 쉬는 날 없이 연달아 운동한 날 수 (오늘 또는 어제까지)
    public static func consecutiveTrainingDays(completed: Set<DayKey>, today: DayKey, calendar: Calendar = .fitCore) -> Int {
        var day = completed.contains(today) ? today : today.adding(days: -1, calendar: calendar)
        var n = 0
        while completed.contains(day), n < 3650 {
            n += 1
            day = day.adding(days: -1, calendar: calendar)
        }
        return n
    }

    /// 기간 안에서 (완료한 운동일 / 예정된 운동일). 예정일이 없으면 nil.
    public static func adherence(
        completed: Set<DayKey>, restWeekdays: Set<Int>, from: DayKey, through: DayKey, calendar: Calendar = .fitCore
    ) -> Double? {
        guard from <= through else { return nil }
        var scheduled = 0
        var done = 0
        var day = from
        while day <= through {
            if !restWeekdays.contains(day.weekday(calendar: calendar)) {
                scheduled += 1
                if completed.contains(day) { done += 1 }
            }
            day = day.adding(days: 1, calendar: calendar)
        }
        return scheduled == 0 ? nil : Double(done) / Double(scheduled)
    }
}
