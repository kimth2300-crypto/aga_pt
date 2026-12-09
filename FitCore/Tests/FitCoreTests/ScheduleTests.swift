import Foundation
import Testing
@testable import FitCore

// 2026-09-13 = 일요일, 2026-09-14 = 월요일
let monday = DayKey(string: "2026-09-14")!

@Suite struct DayKeyTests {
    @Test func weekdayAndArithmetic() {
        #expect(DayKey(string: "2026-09-13")!.weekday() == 1)
        #expect(monday.weekdayNameKo() == "월")
        #expect(monday.adding(days: 20).string == "2026-10-04")
        #expect(monday.days(to: DayKey(string: "2026-10-04")!) == 20)
        #expect(DayKey(string: "2026-13-01") == nil)
    }

    @Test func dayBoundaryIsSeoul() {
        // 2026-09-14 23:30 KST == 14:30 UTC
        let d = Fixtures.date("2026-09-14", 23, 30)
        #expect(DayKey(d) == monday)
    }
}

@Suite struct RotationTests {
    @Test func weekStartsWithPushAndSundayRests() {
        let s = RotationService.projectedSchedule(from: monday, days: 7, restWeekdays: [1], history: [])
        let expected: [DayAssignment] = [
            .train(split: .push, rotationIndex: 0), .train(split: .pull, rotationIndex: 0), .train(split: .legs, rotationIndex: 0),
            .train(split: .push, rotationIndex: 1), .train(split: .pull, rotationIndex: 1), .train(split: .legs, rotationIndex: 1),
            .rest,
        ]
        #expect(s.map(\.assignment) == expected)
    }

    @Test func missedDayDoesNotSkipSplit() {
        let history = [SessionRecord(day: monday, split: .push)]
        // 화요일을 빠뜨리고 수요일에 오면 당기기
        let wed = monday.adding(days: 2)
        #expect(RotationService.assignment(for: wed, restWeekdays: [1], history: history) == .train(split: .pull, rotationIndex: 0))
    }

    @Test func futureHistoryIsIgnored() {
        let history = [SessionRecord(day: monday.adding(days: 3), split: .legs)]
        #expect(RotationService.assignment(for: monday, restWeekdays: [1], history: history) == .train(split: .push, rotationIndex: 0))
    }
}

@Suite struct NotificationPlannerTests {
    let now = Fixtures.date("2026-09-14", 10)

    @Test func defaultPlanIsWithinLimitsAndSane() {
        let plan = NotificationPlanner.plan(now: now, settings: ReminderSettings(), completedDays: [])
        #expect(plan.count <= NotificationPlanner.budget)
        #expect(Set(plan.map(\.id)).count == plan.count)
        #expect(plan.allSatisfy { $0.fireDate > now })
        #expect(plan.allSatisfy { $0.id.hasPrefix(NotificationPlanner.idPrefix) })
        #expect(plan.last?.kind == .comeback)
        let sunday = DayKey(string: "2026-09-20")!
        #expect(!plan.contains { $0.day == sunday && $0.kind != .comeback })
        // 준비 18:30, 시작 19:00, 재알림 20·21·22시 (23시부터 조용히)
        let today = plan.filter { $0.day == monday }
        #expect(today.map(\.kind) == [.prep, .start, .nag, .nag, .nag])
        #expect(today.filter { $0.kind == .nag }.allSatisfy { Fixtures.cal.component(.hour, from: $0.fireDate) < 23 })
    }

    @Test func nagsOnlyInFirstWeek() {
        let plan = NotificationPlanner.plan(now: now, settings: ReminderSettings(), completedDays: [])
        let lastNagDay = plan.filter { $0.kind == .nag }.map(\.day).max()!
        #expect(monday.days(to: lastNagDay) < NotificationPlanner.nagWindowDays)
        // 13일째(9/27)는 일요일이라 12일째(토) 시작 알림이 마지막
        #expect(plan.contains { $0.kind == .start && monday.days(to: $0.day) == 12 })
        #expect(!plan.contains { $0.kind == .start && monday.days(to: $0.day) >= 13 })
    }

    @Test func completedDayGetsNothing() {
        let plan = NotificationPlanner.plan(now: now, settings: ReminderSettings(), completedDays: [monday])
        #expect(!plan.contains { $0.day == monday })
    }

    @Test func afterStartOnlyRemainingNags() {
        let plan = NotificationPlanner.plan(now: Fixtures.date("2026-09-14", 19, 30), settings: ReminderSettings(), completedDays: [])
        #expect(plan.filter { $0.day == monday }.map(\.kind) == [.nag, .nag, .nag])
    }

    @Test func aggressiveSettingsAreCapped() {
        let s = ReminderSettings(workoutHour: 17, nagIntervalMinutes: 10, nagMaxCount: 30)
        let plan = NotificationPlanner.plan(now: now, settings: s, completedDays: [])
        #expect(plan.count == NotificationPlanner.budget)
        #expect(plan.last?.kind == .comeback)
        #expect(plan.dropLast().allSatisfy { $0.fireDate < plan.last!.fireDate })
    }

    @Test func disabledMeansEmpty() {
        #expect(NotificationPlanner.plan(now: now, settings: ReminderSettings(enabled: false), completedDays: []).isEmpty)
    }
}

@Suite struct StreakTests {
    @Test func restDaysDoNotBreakStreak() {
        // 월~토 완료, 일요일 휴식, 다음 월요일 오늘(아직 안 함)
        let done = Set((0..<6).map { monday.adding(days: $0) })
        let nextMon = monday.adding(days: 7)
        #expect(StreakCalculator.currentStreak(completed: done, restWeekdays: [1], today: nextMon) == 6)
        #expect(StreakCalculator.currentStreak(completed: done.union([nextMon]), restWeekdays: [1], today: nextMon) == 7)
    }

    @Test func missedTrainingDayBreaks() {
        let done: Set = [monday, monday.adding(days: 2)]
        #expect(StreakCalculator.currentStreak(completed: done, restWeekdays: [1], today: monday.adding(days: 2)) == 1)
    }

    @Test func consecutiveAndAdherence() {
        let done = Set((0..<8).map { monday.adding(days: $0) })
        #expect(StreakCalculator.consecutiveTrainingDays(completed: done, today: monday.adding(days: 7)) == 8)
        let half = Set([0, 2, 4].map { monday.adding(days: $0) })
        #expect(StreakCalculator.adherence(completed: half, restWeekdays: [1], from: monday, through: monday.adding(days: 6)) == 0.5)
    }
}
