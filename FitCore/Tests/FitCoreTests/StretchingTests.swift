import Foundation
import Testing
@testable import FitCore

@Suite struct StretchingTests {
    let lib = try! ContentLibrary.bundled()

    @Test func everySplitHasRoutineWithinACSMRange() {
        let st = lib.stretching
        #expect(st.weeklyTargetDays >= 2 && st.weeklyTargetDays <= 3, "ACSM 권고는 주 2–3일 이상")
        for split in SplitDay.allCases {
            let routine = lib.stretchRoutine(for: split)
            #expect(routine.count >= 3, "\(split.rawValue): 동작 \(routine.count)개")
            #expect(Set(routine.map(\.id)).count == routine.count, "\(split.rawValue): 같은 동작 중복")
            for s in routine {
                // ACE 동작 원문 범위: 15–30초 2–4회 또는 30–45초 2–5회
                #expect(s.holdSecondsMin >= 15 && s.holdSecondsMax <= 45, "\(s.id): \(s.holdSecondsMin)–\(s.holdSecondsMax)초")
                #expect(s.repsMin >= 2 && s.repsMax <= 5, "\(s.id): \(s.repsMin)–\(s.repsMax)회")
                #expect(!s.stepsKo.isEmpty && s.source.url?.hasPrefix("https://") == true, "\(s.id): 단계/출처")
            }
            // 한 세션 분량이 지나치게 길지 않아야 한다 (10분 이내)
            #expect(routine.reduce(0) { $0 + $1.estimatedSeconds } <= 600)
        }
    }

    @Test func painTagsRemoveStretches() {
        let kneeSore = lib.stretchRoutine(for: .legs, excludedPainTags: ["knee"])
        #expect(kneeSore.allSatisfy { !$0.painTags.contains("knee") })
        #expect(kneeSore.count < lib.stretchRoutine(for: .legs).count)
    }

    @Test func contentValidatorAcceptsBundledStretches() {
        #expect(ContentValidator.validate(lib).isEmpty, "\(ContentValidator.validate(lib))")
    }

    @Test func weeklyReportCountsStretchDaysAndSkippedLogs() {
        let monday = DayKey(string: "2026-09-14")!
        let sessions = [
            SessionWeek(day: monday, completed: true, exercises: [], stretched: true),
            SessionWeek(day: monday.adding(days: 1), completed: true, exercises: [], stretched: false),
            // 세트는 없지만 '운동함'으로 표시한 날도 완료로 넘어온다
            SessionWeek(day: monday.adding(days: 2), completed: true, exercises: [], stretched: true),
        ]
        let r = WeeklyReport(weekStart: monday, sessions: sessions, plannedWorkouts: 6, measurements: [], dietDays: [])
        #expect(r.completedWorkouts == 3)
        #expect(r.stretchDays == 2)
    }
}
