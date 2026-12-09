import Testing
@testable import FitCore

/// 실제 번들 콘텐츠 검사 — 추측성 내용이 들어가지 않도록 모든 규칙을 통과해야 한다.
@Suite struct ContentTests {
    @Test func bundledContentLoadsAndPassesValidation() throws {
        let lib = try ContentLibrary.bundled()
        let issues = ContentValidator.validate(lib)
        #expect(issues.isEmpty, "\(issues.count)건:\n\(issues.joined(separator: "\n"))")
    }

    @Test func realPlansFitTheHour() throws {
        let lib = try ContentLibrary.bundled()
        let gen = RoutineGenerator(library: lib)
        for split in SplitDay.allCases {
            for k in 0..<8 {
                let plan = gen.plan(split: split, rotationIndex: k)
                let cardio = plan.cardioId.flatMap(lib.cardio(id:))
                #expect(cardio != nil, "\(split) k=\(k) 유산소 없음")
                let total = plan.estimatedStrengthSeconds + (cardio?.totalSeconds ?? 0)
                #expect(total <= 61 * 60, "\(split) k=\(k) 총 \(total / 60)분")
                #expect(plan.exercises.count == 6)
                #expect(!plan.exercises.contains { $0.isFallback }, "기본 장비로 대체 운동이 나오면 안 됨")
            }
        }
    }
}
