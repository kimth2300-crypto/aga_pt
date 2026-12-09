import Foundation
import Testing
@testable import FitCore

@Suite struct FrequentFoodsTests {
    func use(_ id: String, _ g: Double, _ meal: MealType, day: Int) -> FoodUse {
        FoodUse(foodId: id, grams: g, meal: meal, date: Fixtures.date("2026-09-01").addingTimeInterval(Double(day) * 86_400))
    }

    @Test func mostFrequentFirstWithLatestAmount() {
        let uses = [
            use("oats", 50, .breakfast, day: 0), use("oats", 60, .breakfast, day: 2), use("oats", 55, .breakfast, day: 1),
            use("egg", 100, .breakfast, day: 0), use("egg", 100, .breakfast, day: 1),
            use("chicken", 150, .lunch, day: 0),
        ]
        let r = FrequentFoods.rank(uses)
        #expect(r.map(\.foodId) == ["oats", "egg", "chicken"])
        #expect(r[0].count == 3)
        #expect(r[0].lastGrams == 60) // 가장 최근(2일차) 양
    }

    @Test func mealSpecificFoodsComeFirst() {
        let uses = [
            use("chicken", 150, .lunch, day: 0), use("chicken", 150, .lunch, day: 1), use("chicken", 150, .lunch, day: 2),
            use("oats", 50, .breakfast, day: 0),
        ]
        // 아침에 추가할 때는 아침에 먹던 귀리가 먼저, 그다음 전체 기록
        #expect(FrequentFoods.rank(uses, meal: .breakfast).map(\.foodId) == ["oats", "chicken"])
        #expect(FrequentFoods.rank(uses, meal: .lunch).map(\.foodId) == ["chicken", "oats"])
    }

    @Test func tieBrokenByRecencyAndLimit() {
        let uses = (0..<12).map { use("f\($0)", 10, .snack, day: $0) }
        let r = FrequentFoods.rank(uses, limit: 5)
        #expect(r.count == 5)
        #expect(r.first?.foodId == "f11") // 모두 1번 → 최근 순
        #expect(FrequentFoods.rank([]).isEmpty)
    }
}
