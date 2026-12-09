import Foundation
import Testing
@testable import FitCore

@Suite struct ProgressionTests {
    func sets(_ w: Double?, _ reps: [Int?], done: Bool = true) -> [SetResult] {
        reps.map { SetResult(weightKg: w, reps: $0, done: done) }
    }

    @Test func allSetsAtTopIncreasesByIncrement() {
        let a = ProgressionAdvisor.advise(lastSets: sets(40, [10, 10, 10]), repsMax: 10, incrementKg: 2.5)
        #expect(a == .increase(fromKg: 40, toKg: 42.5, percent: 6.25))
        #expect(a.suggestedWeightKg == 42.5)
        #expect(!ProgressionAdvisor.exceedsACSM(6.25))
    }

    @Test func oneSetShortKeepsWeightAndTargetsTop() {
        let a = ProgressionAdvisor.advise(lastSets: sets(40, [10, 9, 8]), repsMax: 10, incrementKg: 2.5)
        #expect(a == .addReps(weightKg: 40, lowestReps: 8, targetReps: 10))
        #expect(a.suggestedWeightKg == 40)
    }

    @Test func unfinishedSetMeansNoIncrease() {
        // 3세트 중 2세트만 체크 → 무게를 올리지 않는다
        let last = sets(40, [10, 10]) + [SetResult(weightKg: 40, reps: nil, done: false)]
        #expect(ProgressionAdvisor.advise(lastSets: last, repsMax: 10, incrementKg: 2.5)
            == .addReps(weightKg: 40, lowestReps: 10, targetReps: 10))
    }

    @Test func firstTimeAndBodyweight() {
        #expect(ProgressionAdvisor.advise(lastSets: [], repsMax: 10, incrementKg: 2.5) == .firstTime)
        #expect(ProgressionAdvisor.advise(lastSets: sets(nil, [nil], done: false), repsMax: 10, incrementKg: 2.5) == .firstTime)
        // 맨몸: 올릴 무게가 없다
        #expect(ProgressionAdvisor.advise(lastSets: sets(nil, [20, 20]), repsMax: 20, incrementKg: nil) == .rangeCompleted(reps: 20))
    }

    @Test func lightDumbbellStepCanExceedACSMRange() {
        // 8kg → 10kg 는 25% — 앱이 권장 폭을 넘는다고 알려 줘야 한다
        guard case .increase(_, _, let p) = ProgressionAdvisor.advise(lastSets: sets(8, [15, 15]), repsMax: 15, incrementKg: 2)
        else { Issue.record("증량이어야 함"); return }
        #expect(p == 25)
        #expect(ProgressionAdvisor.exceedsACSM(p))
    }
}
