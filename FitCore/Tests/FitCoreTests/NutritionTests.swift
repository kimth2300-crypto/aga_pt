import Foundation
import Testing
@testable import FitCore

@Suite struct NutritionTests {
    let chicken100 = Nutrients(kcal: 120, proteinG: 22.5, fatG: 2.6, carbsG: 0, fiberG: 0, sodiumMg: 45)

    @Test func scalesPer100gToPortion() {
        let n = chicken100.scaled(toGrams: 150)
        #expect(abs(n.kcal - 180) < 1e-9)
        #expect(abs(n.proteinG - 33.75) < 1e-9)
        #expect(abs(n.sodiumMg! - 67.5) < 1e-9)
        #expect(n.sugarsG == nil) // DB에 없던 값은 0으로 만들지 않는다
    }

    @Test func addingKeepsMissingValuesHonest() {
        let rice = Nutrients(kcal: 360, proteinG: 6.6, fatG: 0.6, carbsG: 79, sugarsG: 0.1)
        let sum = chicken100 + rice
        #expect(sum.kcal == 480)
        #expect(sum.sugarsG == 0.1)      // 한쪽만 있어도 더함
        #expect(sum.saturatedFatG == nil) // 둘 다 없으면 nil
        #expect(Nutrients.zero + Nutrients.zero == Nutrients.zero)
    }

    @Test func macroPercentUses4_4_9() {
        let n = Nutrients(kcal: 0, proteinG: 25, fatG: 10, carbsG: 50)
        let p = n.macroEnergyPercent!
        // 100 + 90 + 200 = 390 kcal
        #expect(abs(p.carbs - 200.0 / 390 * 100) < 1e-9)
        #expect(abs(p.fat - 90.0 / 390 * 100) < 1e-9)
        #expect(Nutrients.zero.macroEnergyPercent == nil)
    }

    @Test func proteinRangeFromLeanMass() {
        let r = DietPlanner.proteinRange(fatFreeMassKg: 61.5)
        #expect(abs(r.lowerBound - 141.45) < 1e-9)
        #expect(abs(r.upperBound - 190.65) < 1e-9)
    }

    func weights(_ values: [Double]) -> [TrendPoint] {
        values.enumerated().map { i, v in
            TrendPoint(date: Fixtures.date("2026-09-01").addingTimeInterval(Double(i * 7) * 86_400), value: v)
        }
    }

    @Test func calorieAdviceFollowsHelmsRange() {
        // 주당 1kg ≈ 1.3%/주 → 너무 빠름 → +100
        #expect(DietPlanner.calorieAdvice(currentTargetKcal: 2000, weights: weights([76, 75, 74])) ==
                .tooFast(ratePercentPerWeek: 1.0 / 74 * 100, suggestedKcal: 2100))
        // 주당 0.1kg → 너무 느림 → −100
        if case .tooSlow(_, let k) = DietPlanner.calorieAdvice(currentTargetKcal: 2000, weights: weights([75, 74.9, 74.8])) {
            #expect(k == 1900)
        } else {
            Issue.record("느린 감량이 tooSlow로 판정되지 않음")
        }
        // 주당 0.5kg ≈ 0.68%/주 → 적정
        if case .onTrack = DietPlanner.calorieAdvice(currentTargetKcal: 2000, weights: weights([75, 74.5, 74])) {} else {
            Issue.record("적정 감량이 onTrack으로 판정되지 않음")
        }
        // 기록 부족
        #expect(DietPlanner.calorieAdvice(currentTargetKcal: 2000, weights: weights([75, 74])) == .notEnoughData)
    }
}
