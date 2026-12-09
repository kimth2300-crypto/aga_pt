import Foundation

// 식단 계산. 음식 영양값은 공식 DB(식약처 식품영양성분DB, USDA FoodData Central)의 100g당 값만 쓴다.

/// 영양소 묶음. 값이 없는 항목(DB에 없음)은 nil — 0으로 채우지 않는다.
public struct Nutrients: Codable, Hashable, Sendable {
    public var kcal: Double
    public var proteinG: Double
    public var fatG: Double
    public var carbsG: Double
    public var fiberG: Double?
    public var sugarsG: Double?
    public var sodiumMg: Double?
    public var saturatedFatG: Double?

    public init(
        kcal: Double, proteinG: Double, fatG: Double, carbsG: Double,
        fiberG: Double? = nil, sugarsG: Double? = nil, sodiumMg: Double? = nil, saturatedFatG: Double? = nil
    ) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.fatG = fatG
        self.carbsG = carbsG
        self.fiberG = fiberG
        self.sugarsG = sugarsG
        self.sodiumMg = sodiumMg
        self.saturatedFatG = saturatedFatG
    }

    public static let zero = Nutrients(kcal: 0, proteinG: 0, fatG: 0, carbsG: 0)

    /// 100g당 값 → grams 만큼의 값
    public func scaled(toGrams grams: Double) -> Nutrients {
        let f = grams / 100
        return Nutrients(
            kcal: kcal * f, proteinG: proteinG * f, fatG: fatG * f, carbsG: carbsG * f,
            fiberG: fiberG.map { $0 * f }, sugarsG: sugarsG.map { $0 * f },
            sodiumMg: sodiumMg.map { $0 * f }, saturatedFatG: saturatedFatG.map { $0 * f }
        )
    }

    /// 합계. 선택 항목은 한쪽이라도 값이 있으면 더하고, 둘 다 없으면 nil.
    public static func + (a: Nutrients, b: Nutrients) -> Nutrients {
        func add(_ x: Double?, _ y: Double?) -> Double? {
            switch (x, y) {
            case (nil, nil): nil
            default: (x ?? 0) + (y ?? 0)
            }
        }
        return Nutrients(
            kcal: a.kcal + b.kcal, proteinG: a.proteinG + b.proteinG, fatG: a.fatG + b.fatG, carbsG: a.carbsG + b.carbsG,
            fiberG: add(a.fiberG, b.fiberG), sugarsG: add(a.sugarsG, b.sugarsG),
            sodiumMg: add(a.sodiumMg, b.sodiumMg), saturatedFatG: add(a.saturatedFatG, b.saturatedFatG)
        )
    }

    /// 에너지 중 탄수화물·단백질·지방 비율(%) — 4/4/9 kcal/g 환산
    public var macroEnergyPercent: (carbs: Double, protein: Double, fat: Double)? {
        let total = carbsG * 4 + proteinG * 4 + fatG * 9
        guard total > 0 else { return nil }
        return (carbsG * 4 / total * 100, proteinG * 4 / total * 100, fatG * 9 / total * 100)
    }
}

public enum NutritionSource: String, Codable, Sendable {
    /// 식품의약품안전처 식품영양성분 데이터베이스
    case mfds
    /// USDA FoodData Central (CC0)
    case usda
    /// 사용자가 영양성분표·레시피를 보고 직접 입력 (밀프랩·영양제 등) — 코치 제안에는 쓰지 않는다
    case custom

    public var nameKo: String {
        switch self {
        case .mfds: "식약처 식품영양성분DB"
        case .usda: "USDA FoodData Central"
        case .custom: "내가 입력"
        }
    }
}

public struct FoodItem: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameKo: String
    public let nameOriginal: String?
    public let category: String
    public let source: NutritionSource
    /// DB 안의 식품 코드 (USDA fdc_id, 식약처 식품코드)
    public let sourceCode: String
    public let per100g: Nutrients
    /// 1인분(1회 제공량) g — DB에 있을 때만
    public let servingGrams: Double?
    public let servingLabelKo: String?
    /// 무게를 모르는 항목(영양제 1정·1스쿱 등)은 개수로만 기록한다. 이때 기록의 grams는 '개수'이고
    /// per100g은 1개를 계산용 1g으로 둔 값이다.
    public let countUnitKo: String?

    public init(
        id: String, nameKo: String, nameOriginal: String?, category: String, source: NutritionSource,
        sourceCode: String, per100g: Nutrients, servingGrams: Double?, servingLabelKo: String?, countUnitKo: String? = nil
    ) {
        self.countUnitKo = countUnitKo
        self.id = id
        self.nameKo = nameKo
        self.nameOriginal = nameOriginal
        self.category = category
        self.source = source
        self.sourceCode = sourceCode
        self.per100g = per100g
        self.servingGrams = servingGrams
        self.servingLabelKo = servingLabelKo
    }
}

public enum MealType: String, Codable, CaseIterable, Sendable, Identifiable {
    case breakfast, lunch, dinner, snack

    public var id: String { rawValue }

    public var nameKo: String {
        switch self {
        case .breakfast: "아침"
        case .lunch: "점심"
        case .dinner: "저녁"
        case .snack: "간식"
        }
    }
}

/// 하루 목표. 근거가 확인된 값만 채운다 (확인 전이면 nil → 앱은 '기준 없음'으로 표시).
public struct DietTargets: Hashable, Sendable {
    public var kcal: Double
    /// Helms et al., 2014: 제지방량 1kg당 2.3–3.1 g
    public var proteinRangeG: ClosedRange<Double>?
    /// 2020 한국인 영양소 섭취기준: 나트륨 만성질환위험감소섭취량 2,300 mg/일
    public var sodiumMaxMg: Double
    public var fiberMinG: Double?

    public init(kcal: Double, proteinRangeG: ClosedRange<Double>?, sodiumMaxMg: Double = 2300, fiberMinG: Double? = nil) {
        self.kcal = kcal
        self.proteinRangeG = proteinRangeG
        self.sodiumMaxMg = sodiumMaxMg
        self.fiberMinG = fiberMinG
    }
}

public enum DietPlanner {
    /// 2020 한국인 영양소 섭취기준 — 성인 남자 30–49세 에너지 필요추정량 (참고값)
    public static let referenceEnergyMale30to49 = 2500.0
    /// 2020 한국인 영양소 섭취기준 — 나트륨 만성질환위험감소섭취량
    public static let sodiumCDRRMg = 2300.0
    /// 2020 한국인 영양소 섭취기준 — 탄수화물 에너지적정비율
    public static let carbAMDRPercent = 55.0...65.0

    public static let proteinSourceKo = "Helms et al., 2014 (JISSN, PMID 24864135) — 감량 중 근육 유지: 제지방량 1kg당 2.3–3.1 g"

    /// 제지방량(kg) × 2.3–3.1 g (Helms 2014)
    public static func proteinRange(fatFreeMassKg: Double) -> ClosedRange<Double> {
        (fatFreeMassKg * 2.3)...(fatFreeMassKg * 3.1)
    }

    public enum CalorieAdvice: Equatable, Sendable {
        /// 주당 체중 0.5–1% 감량 범위 안
        case onTrack(ratePercentPerWeek: Double)
        /// 1%/주보다 빠름 → 섭취를 늘리라고 제안
        case tooFast(ratePercentPerWeek: Double, suggestedKcal: Double)
        /// 0.5%/주보다 느림(또는 증가) → 줄이라고 제안
        case tooSlow(ratePercentPerWeek: Double, suggestedKcal: Double)
        /// 기록 부족 (3회 이상·14일 이상 필요)
        case notEnoughData
    }

    /// 앱 규칙: 한 번에 바꾸는 폭. 감량 속도 목표(0.5–1%/주)는 Helms 2014, 조정 폭 100 kcal는 앱이 정한 보수적 단계.
    public static let adjustmentStepKcal = 100.0

    /// 최근 체중 추세로 목표 칼로리 조정 제안
    public static func calorieAdvice(currentTargetKcal: Double, weights: [TrendPoint]) -> CalorieAdvice {
        guard let slope = TrendAnalyzer.slopePerWeek(weights),
              let latest = weights.max(by: { $0.date < $1.date })?.value, latest > 0 else { return .notEnoughData }
        let rate = -slope / latest * 100 // 양수 = 감량
        if rate > 1.0 { return .tooFast(ratePercentPerWeek: rate, suggestedKcal: currentTargetKcal + adjustmentStepKcal) }
        if rate < 0.5 { return .tooSlow(ratePercentPerWeek: rate, suggestedKcal: currentTargetKcal - adjustmentStepKcal) }
        return .onTrack(ratePercentPerWeek: rate)
    }
}
