import FitCore
import Foundation
import SwiftData

/// 공식 DB 음식 + 직접 입력한 음식을 한 곳에서 찾는다.
struct FoodCatalog {
    let custom: [CustomFood]
    private let byId: [String: FoodItem]

    init(custom: [CustomFood]) {
        self.custom = custom
        var d = Dictionary(AppContent.library.foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for c in custom { d[c.foodItem.id] = c.foodItem } // 숨긴 음식도 과거 기록 계산을 위해 찾을 수 있게
        byId = d
    }

    func food(_ id: String) -> FoodItem? { byId[id] }

    /// 고를 수 있는 음식: 직접 입력(숨기지 않은 것) 먼저, 그다음 공식 DB
    var pickable: [FoodItem] { custom.filter { !$0.isArchived }.map(\.foodItem) + AppContent.library.foods }
}

/// 식단 기록 빠른 입력 규칙 (프리셋·어제와 같게·자주 먹는 음식). 화면은 이것만 부른다.
@MainActor
enum DietStore {
    static func catalog(_ ctx: ModelContext) -> FoodCatalog {
        FoodCatalog(custom: (try? ctx.fetch(FetchDescriptor<CustomFood>())) ?? [])
    }

    static func entries(day: String, meal: MealType, _ ctx: ModelContext) -> [MealEntry] {
        let m = meal.rawValue
        let d = FetchDescriptor<MealEntry>(
            predicate: #Predicate { $0.dayKey == day && $0.mealRaw == m },
            sortBy: [SortDescriptor(\.createdAt)]
        )
        return (try? ctx.fetch(d)) ?? []
    }

    /// 다른 날 같은 끼니를 그대로 복사. 추가한 개수를 돌려준다.
    @discardableResult
    static func copy(from source: String, to target: String, meal: MealType, _ ctx: ModelContext) -> Int {
        let cat = catalog(ctx)
        let items = entries(day: source, meal: meal, ctx).filter { cat.food($0.foodId) != nil }
        for e in items { ctx.insert(MealEntry(dayKey: target, meal: meal, foodId: e.foodId, grams: e.grams)) }
        try? ctx.save()
        return items.count
    }

    /// 지금 끼니 구성을 프리셋으로 저장
    @discardableResult
    static func savePreset(name: String, day: String, meal: MealType, _ ctx: ModelContext) -> MealPreset? {
        let items = entries(day: day, meal: meal, ctx)
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard !items.isEmpty, !trimmed.isEmpty else { return nil }
        let p = MealPreset(name: trimmed, meal: meal, items: items.map { ($0.foodId, $0.grams) })
        ctx.insert(p)
        try? ctx.save()
        return p
    }

    /// 프리셋을 그 날 그 끼니에 추가. 찾을 수 없는 음식은 건너뛴다. 추가한 개수를 돌려준다.
    @discardableResult
    static func apply(_ preset: MealPreset, day: String, meal: MealType, _ ctx: ModelContext) -> Int {
        let cat = catalog(ctx)
        var n = 0
        for item in preset.items where cat.food(item.foodId) != nil {
            ctx.insert(MealEntry(dayKey: day, meal: meal, foodId: item.foodId, grams: item.grams))
            n += 1
        }
        try? ctx.save()
        return n
    }

    static func presetKcal(_ preset: MealPreset, _ cat: FoodCatalog) -> Double {
        preset.items.compactMap { i in cat.food(i.foodId).map { $0.per100g.scaled(toGrams: i.grams).kcal } }.reduce(0, +)
    }

    static func frequent(_ all: [MealEntry], meal: MealType?, catalog cat: FoodCatalog, limit: Int = 8) -> [FrequentFood] {
        FrequentFoods.rank(all.map { FoodUse(foodId: $0.foodId, grams: $0.grams, meal: $0.meal, date: $0.createdAt) },
                           meal: meal, limit: limit * 2)
            .filter { fr in
                guard cat.food(fr.foodId) != nil else { return false }
                // 숨긴 직접 입력 음식은 추천 목록에서 뺀다
                return !cat.custom.contains { $0.isArchived && $0.foodItem.id == fr.foodId }
            }
            .prefix(limit)
            .map { $0 }
    }

    /// 직접 입력 음식 삭제: 기록·프리셋에 쓰였으면 숨기고, 아니면 지운다. 숨겼으면 true.
    @discardableResult
    static func remove(_ food: CustomFood, _ ctx: ModelContext) -> Bool {
        let id = food.foodItem.id
        let used = ((try? ctx.fetchCount(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.foodId == id }))) ?? 0) > 0
            || ((try? ctx.fetch(FetchDescriptor<MealPreset>())) ?? []).contains { $0.foodIds.contains(id) }
        if used { food.isArchived = true } else { ctx.delete(food) }
        try? ctx.save()
        return used
    }
}
