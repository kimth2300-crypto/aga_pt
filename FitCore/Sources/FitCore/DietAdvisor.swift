import Foundation

/// 번들 음식 파일(foods_*.json) 형태
public struct FoodFile: Codable, Sendable {
    public let schemaVersion: Int
    public let source: String
    public let sourceUrl: String?
    public let noteKo: String?
    public let foods: [FoodItem]
}

/// 기록한 음식 한 줄
public struct LoggedFood: Sendable {
    public let food: FoodItem
    public let grams: Double

    public init(food: FoodItem, grams: Double) {
        self.food = food
        self.grams = grams
    }

    public var nutrients: Nutrients { food.per100g.scaled(toGrams: grams) }
}

public struct DietCheck: Identifiable, Hashable, Sendable {
    public enum Status: String, Sendable { case ok, low, high, info, unknown }

    public let id: String
    public let nameKo: String
    public let valueText: String
    public let targetText: String
    public let status: Status
    public let noteKo: String?
}

public struct SuggestedFood: Hashable, Sendable {
    public let food: FoodItem
    public let grams: Double
    public let nutrients: Nutrients
}

public struct DietSuggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let titleKo: String
    public let bodyKo: String
    public let sourceKo: String
    public let foods: [SuggestedFood]
}

extension DietPlanner {
    /// 2020 한국인 영양소 섭취기준 — 에너지적정비율(성인): 지방 15–30%, 포화지방 7% 미만
    public static let fatAMDRPercent = 15.0...30.0
    public static let saturatedFatMaxPercent = 7.0
    /// 2020 한국인 영양소 섭취기준 — 총당류는 총 에너지의 10–20%로 제한
    public static let totalSugarsMaxPercent = 20.0
    /// 2020 한국인 영양소 섭취기준 — 식이섬유 충분섭취량, 성인 남자(19–64세) 30 g/일
    /// (12 g/1,000 kcal × 에너지섭취량 중앙값 산출 후 성인남자 30 g/일로 조정, 표 3)
    public static let fiberAdequateIntakeMale30to49G = 30.0
    public static let kdrisSourceKo = "보건복지부·한국영양학회, 2020 한국인 영양소 섭취기준"
}

/// 하루 식단 점검과 제안. 기준은 근거가 확인된 값만 쓰고, 제안 음식은 DB 값으로 계산한다.
public enum DietAdvisor {
    public static func totals(_ items: [LoggedFood]) -> Nutrients {
        items.reduce(.zero) { $0 + $1.nutrients }
    }

    private static func f1(_ v: Double) -> String { String(format: "%.1f", v) }
    private static func f0(_ v: Double) -> String { String(Int(v.rounded())) }

    /// 선택 영양소(식이섬유·당류 등)는 DB에 값이 없는 음식이 있을 수 있어 몇 개에만 값이 있는지 알려 준다.
    private static func coverage(_ items: [LoggedFood], _ key: KeyPath<Nutrients, Double?>) -> String? {
        let known = items.filter { $0.food.per100g[keyPath: key] != nil }.count
        guard !items.isEmpty, known < items.count else { return nil }
        return "기록한 음식 \(items.count)개 중 \(known)개만 DB에 값이 있어 실제보다 적게 나올 수 있어요."
    }

    public static func checks(items: [LoggedFood], targets: DietTargets) -> [DietCheck] {
        let t = totals(items)
        var out: [DietCheck] = []

        out.append(DietCheck(
            id: "kcal", nameKo: "칼로리", valueText: "\(f0(t.kcal)) kcal", targetText: "목표 \(f0(targets.kcal)) kcal",
            status: t.kcal > targets.kcal ? .high : .ok,
            noteKo: t.kcal <= targets.kcal ? "남은 칼로리 \(f0(targets.kcal - t.kcal)) kcal" : "목표보다 \(f0(t.kcal - targets.kcal)) kcal 많아요"
        ))

        if let r = targets.proteinRangeG {
            out.append(DietCheck(
                id: "protein", nameKo: "단백질", valueText: "\(f1(t.proteinG)) g",
                targetText: "\(f0(r.lowerBound))–\(f0(r.upperBound)) g", status: t.proteinG < r.lowerBound ? .low : .ok,
                noteKo: DietPlanner.proteinSourceKo
            ))
        } else {
            out.append(DietCheck(
                id: "protein", nameKo: "단백질", valueText: "\(f1(t.proteinG)) g", targetText: "제지방량이 필요해요",
                status: .unknown, noteKo: "인바디에서 체지방량(또는 체지방률)을 기록하면 제지방량 × 2.3–3.1 g 목표를 계산합니다(Helms 2014)."
            ))
        }

        if let p = t.macroEnergyPercent {
            let fat = DietPlanner.fatAMDRPercent
            out.append(DietCheck(
                id: "fat", nameKo: "지방 에너지 비율", valueText: "\(f0(p.fat))%", targetText: "\(f0(fat.lowerBound))–\(f0(fat.upperBound))%",
                status: p.fat > fat.upperBound ? .high : (p.fat < fat.lowerBound ? .low : .ok),
                noteKo: DietPlanner.kdrisSourceKo + " (에너지적정비율)"
            ))
            let carb = DietPlanner.carbAMDRPercent
            out.append(DietCheck(
                id: "carbs", nameKo: "탄수화물 에너지 비율", valueText: "\(f0(p.carbs))%",
                targetText: "\(f0(carb.lowerBound))–\(f0(carb.upperBound))% (일반 성인 기준)", status: .info,
                noteKo: "고단백 감량 식단에서는 낮게 나올 수 있어 참고로만 표시합니다. " + DietPlanner.kdrisSourceKo
            ))
        }

        if let sf = t.saturatedFatG, t.kcal > 0 {
            let pct = sf * 9 / t.kcal * 100
            out.append(DietCheck(
                id: "satfat", nameKo: "포화지방 에너지 비율", valueText: "\(f1(pct))%",
                targetText: "\(f0(DietPlanner.saturatedFatMaxPercent))% 미만", status: pct >= DietPlanner.saturatedFatMaxPercent ? .high : .ok,
                noteKo: coverage(items, \.saturatedFatG) ?? DietPlanner.kdrisSourceKo
            ))
        }

        if let s = t.sugarsG, t.kcal > 0 {
            let pct = s * 4 / t.kcal * 100
            out.append(DietCheck(
                id: "sugars", nameKo: "총당류 에너지 비율", valueText: "\(f1(pct))%",
                targetText: "\(f0(DietPlanner.totalSugarsMaxPercent))% 이하", status: pct > DietPlanner.totalSugarsMaxPercent ? .high : .ok,
                noteKo: coverage(items, \.sugarsG) ?? DietPlanner.kdrisSourceKo
            ))
        }

        if let min = targets.fiberMinG {
            if let fb = t.fiberG {
                out.append(DietCheck(
                    id: "fiber", nameKo: "식이섬유", valueText: "\(f1(fb)) g", targetText: "\(f0(min)) g 이상",
                    status: fb < min ? .low : .ok, noteKo: coverage(items, \.fiberG) ?? DietPlanner.kdrisSourceKo
                ))
            } else {
                out.append(DietCheck(id: "fiber", nameKo: "식이섬유", valueText: "-", targetText: "\(f0(min)) g 이상",
                                     status: .unknown, noteKo: "기록한 음식에 식이섬유 값이 없습니다."))
            }
        }

        if let na = t.sodiumMg {
            out.append(DietCheck(
                id: "sodium", nameKo: "나트륨", valueText: "\(f0(na)) mg", targetText: "\(f0(DietPlanner.sodiumCDRRMg)) mg 이하",
                status: na > DietPlanner.sodiumCDRRMg ? .high : .ok,
                noteKo: coverage(items, \.sodiumMg) ?? DietPlanner.kdrisSourceKo + " (만성질환위험감소섭취량)"
            ))
        }
        return out
    }

    /// 부족한 영양소는 그 영양소가 에너지 대비 많은 음식을, 넘친 영양소는 오늘 기록에서 많이 차지한 음식을 알려 준다.
    public static func suggestions(items: [LoggedFood], targets: DietTargets, foods: [FoodItem]) -> [DietSuggestion] {
        let t = totals(items)
        var out: [DietSuggestion] = []

        func round10(_ g: Double) -> Double { (g / 10).rounded() * 10 }

        func topContributors(_ key: (Nutrients) -> Double?) -> [SuggestedFood] {
            items.compactMap { i in key(i.nutrients).map { (i, $0) } }
                .sorted { $0.1 > $1.1 }
                .prefix(3)
                .map { SuggestedFood(food: $0.0.food, grams: $0.0.grams, nutrients: $0.0.nutrients) }
        }

        if let r = targets.proteinRangeG, r.lowerBound - t.proteinG > 5 {
            let gap = r.lowerBound - t.proteinG
            let picks = foods.filter { $0.per100g.proteinG >= 15 && $0.per100g.kcal > 0 }
                .sorted { $0.per100g.proteinG / $0.per100g.kcal > $1.per100g.proteinG / $1.per100g.kcal }
                .prefix(3)
                .map { f -> SuggestedFood in
                    let g = min(max(round10(gap / (f.per100g.proteinG / 100)), 50), 250)
                    return SuggestedFood(food: f, grams: g, nutrients: f.per100g.scaled(toGrams: g))
                }
            out.append(DietSuggestion(
                id: "protein-low", titleKo: "단백질이 약 \(f0(gap))g 부족해요",
                bodyKo: "칼로리 대비 단백질이 많은 음식입니다. 하나를 골라 남은 끼니에 더해 보세요.",
                sourceKo: DietPlanner.proteinSourceKo + " · 음식 값: 번들 DB(100g당)", foods: Array(picks)
            ))
        }

        if let min = targets.fiberMinG, let fb = t.fiberG ?? (items.isEmpty ? nil : 0), min - fb > 3 {
            let gap = min - fb
            let picks = foods.compactMap { f -> (FoodItem, Double)? in
                guard let fiber = f.per100g.fiberG, fiber >= 2, f.per100g.kcal > 0 else { return nil }
                return (f, fiber)
            }
            .sorted { $0.1 / $0.0.per100g.kcal > $1.1 / $1.0.per100g.kcal }
            .prefix(3)
            .map { f, fiber -> SuggestedFood in
                let g = Swift.min(Swift.max(round10(gap / (fiber / 100)), 50), 300)
                return SuggestedFood(food: f, grams: g, nutrients: f.per100g.scaled(toGrams: g))
            }
            out.append(DietSuggestion(
                id: "fiber-low", titleKo: "식이섬유가 약 \(f0(gap))g 부족해요",
                bodyKo: "칼로리 대비 식이섬유가 많은 음식입니다.",
                sourceKo: DietPlanner.kdrisSourceKo + " (식이섬유 충분섭취량)", foods: Array(picks)
            ))
        }

        if let na = t.sodiumMg, na > DietPlanner.sodiumCDRRMg {
            out.append(DietSuggestion(
                id: "sodium-high", titleKo: "나트륨이 기준보다 \(f0(na - DietPlanner.sodiumCDRRMg))mg 많아요",
                bodyKo: "오늘 기록 중 나트륨을 많이 차지한 음식입니다. 다음 끼니에는 양을 줄이거나 다른 음식으로 바꿔 보세요.",
                sourceKo: DietPlanner.kdrisSourceKo + " — 나트륨 2,300 mg/일 초과 시 줄이도록 권고",
                foods: topContributors { $0.sodiumMg }
            ))
        }

        if t.kcal > targets.kcal {
            out.append(DietSuggestion(
                id: "kcal-high", titleKo: "목표보다 \(f0(t.kcal - targets.kcal))kcal 많이 먹었어요",
                bodyKo: "오늘 칼로리를 많이 차지한 음식입니다. 하루 넘친 것보다 주간 체중 추세가 중요하니 내일 계획대로 이어가세요.",
                sourceKo: "내 목표 칼로리", foods: topContributors { $0.kcal }
            ))
        }

        if let p = t.macroEnergyPercent, p.fat > DietPlanner.fatAMDRPercent.upperBound {
            out.append(DietSuggestion(
                id: "fat-high", titleKo: "지방 비율이 \(f0(p.fat))%로 높아요",
                bodyKo: "지방을 많이 차지한 음식입니다.",
                sourceKo: DietPlanner.kdrisSourceKo + " — 지방 에너지적정비율 15–30%",
                foods: topContributors { $0.fatG }
            ))
        }
        return out
    }
}
