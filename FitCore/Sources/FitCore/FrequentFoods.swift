import Foundation

/// 식단 기록 한 번 (자주 먹는 음식 계산용)
public struct FoodUse: Sendable {
    public let foodId: String
    public let grams: Double
    public let meal: MealType
    public let date: Date

    public init(foodId: String, grams: Double, meal: MealType, date: Date) {
        self.foodId = foodId
        self.grams = grams
        self.meal = meal
        self.date = date
    }
}

public struct FrequentFood: Hashable, Sendable {
    public let foodId: String
    public let count: Int
    /// 가장 최근에 먹은 양 — 다시 추가할 때 미리 채운다
    public let lastGrams: Double
    public let lastUsed: Date
}

public enum FrequentFoods {
    /// 자주 먹은 순(같으면 최근 순). meal을 주면 그 끼니에서 먹은 음식을 먼저 채우고, 남는 자리는 전체 기록으로 채운다.
    public static func rank(_ uses: [FoodUse], meal: MealType? = nil, limit: Int = 8) -> [FrequentFood] {
        func ranked(_ list: [FoodUse]) -> [FrequentFood] {
            Dictionary(grouping: list, by: \.foodId).map { id, group in
                let last = group.max { $0.date < $1.date }!
                return FrequentFood(foodId: id, count: group.count, lastGrams: last.grams, lastUsed: last.date)
            }
            .sorted { ($0.count, $0.lastUsed) > ($1.count, $1.lastUsed) }
        }
        var out = meal.map { m in ranked(uses.filter { $0.meal == m }) } ?? []
        let seen = Set(out.map(\.foodId))
        out += ranked(uses).filter { !seen.contains($0.foodId) }
        return Array(out.prefix(limit))
    }
}
