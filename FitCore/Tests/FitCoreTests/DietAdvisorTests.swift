import Foundation
import Testing
@testable import FitCore

@Suite struct DietAdvisorTests {
    func food(_ id: String, kcal: Double, p: Double, f: Double, c: Double, fiber: Double? = nil, na: Double? = nil) -> FoodItem {
        FoodItem(id: id, nameKo: id, nameOriginal: nil, category: "테스트", source: .usda, sourceCode: id,
                 per100g: Nutrients(kcal: kcal, proteinG: p, fatG: f, carbsG: c, fiberG: fiber, sodiumMg: na),
                 servingGrams: nil, servingLabelKo: nil)
    }

    var chicken: FoodItem { food("chicken", kcal: 112, p: 22.5, f: 1.9, c: 0, na: 66) }
    var rice: FoodItem { food("rice", kcal: 368, p: 7.3, f: 3.3, c: 76.7, fiber: 3.0, na: 0) }
    var ramen: FoodItem { food("ramen", kcal: 450, p: 9, f: 16, c: 65, na: 1800) }
    var oats: FoodItem { food("oats", kcal: 379, p: 13.5, f: 5.9, c: 68.7, fiber: 10.4, na: 0.7) }

    let targets = DietTargets(kcal: 2000, proteinRangeG: 140...190, fiberMinG: 30)

    @Test func proteinShortfallSuggestsHighProteinFoods() {
        let items = [LoggedFood(food: rice, grams: 100)]
        let s = DietAdvisor.suggestions(items: items, targets: targets, foods: [chicken, rice, ramen, oats])
        let protein = s.first { $0.id == "protein-low" }
        #expect(protein != nil)
        #expect(protein?.foods.first?.food.id == "chicken") // 칼로리 대비 단백질이 가장 많은 음식
        #expect(protein?.foods.allSatisfy { (50...250).contains($0.grams) } == true)
    }

    @Test func sodiumOverShowsWhatCausedIt() {
        let items = [LoggedFood(food: ramen, grams: 150), LoggedFood(food: chicken, grams: 100)]
        let s = DietAdvisor.suggestions(items: items, targets: targets, foods: [chicken])
        let na = s.first { $0.id == "sodium-high" }
        #expect(na != nil) // 1800×1.5 + 66 = 2766 mg > 2300
        #expect(na?.foods.first?.food.id == "ramen")
    }

    @Test func checksReportStatusAndMissingValues() {
        let items = [LoggedFood(food: chicken, grams: 200), LoggedFood(food: rice, grams: 100)]
        let checks = Dictionary(uniqueKeysWithValues: DietAdvisor.checks(items: items, targets: targets).map { ($0.id, $0) })
        #expect(checks["kcal"]?.status == .ok)
        #expect(checks["protein"]?.status == .low)   // 45+7.3 = 52.3 g < 140
        #expect(checks["fiber"]?.status == .low)     // 닭가슴살은 식이섬유 값 없음 → 3 g
        #expect(checks["fiber"]?.noteKo?.contains("2개 중 1개") == true)
        #expect(checks["sodium"]?.status == .ok)
        #expect(checks["carbs"]?.status == .info)    // 일반 성인 기준은 참고로만
    }

    @Test func noProteinTargetWithoutLeanMass() {
        let t = DietTargets(kcal: 2000, proteinRangeG: nil)
        let c = DietAdvisor.checks(items: [LoggedFood(food: chicken, grams: 100)], targets: t).first { $0.id == "protein" }
        #expect(c?.status == .unknown)
        #expect(DietAdvisor.suggestions(items: [], targets: t, foods: [chicken]).allSatisfy { $0.id != "protein-low" })
    }

    @Test func overTargetListsTopCalorieFoods() {
        let items = [LoggedFood(food: ramen, grams: 400), LoggedFood(food: rice, grams: 100)]
        let s = DietAdvisor.suggestions(items: items, targets: targets, foods: [])
        #expect(s.first { $0.id == "kcal-high" }?.foods.first?.food.id == "ramen") // 1800 + 368 > 2000
    }

    @Test func bundledUSDAFoodsLoad() throws {
        let lib = try ContentLibrary.bundled()
        #expect(lib.foods.count >= 90)
        #expect(Set(lib.foods.map(\.id)).count == lib.foods.count)
        #expect(lib.foods.allSatisfy { $0.per100g.kcal >= 0 && $0.per100g.proteinG >= 0 && $0.per100g.carbsG >= 0 })
        #expect(lib.food(id: "usda_2346396")?.per100g.fiberG == 10.42) // 귀리: AOAC 2011.25 식이섬유
    }
}
