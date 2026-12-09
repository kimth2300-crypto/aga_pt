import Foundation

public enum SuggestionAction: Hashable, Sendable {
    /// 첫 복합 운동 두 개에 세트 추가
    case addCompoundSets(Int)
    case addSteadyCardioMinutes(Int)
    case minimumRoutine
    case restDay
    case info
}

public struct Suggestion: Identifiable, Hashable, Sendable {
    public let id: String
    public let titleKo: String
    public let bodyKo: String
    public let sourceKo: String
    public let action: SuggestionAction
}

public struct SuggestionInput: Sendable {
    public var measurements: [BodyMeasurement]
    public var adherence14d: Double?
    public var adherence28d: Double?
    public var consecutiveTrainingDays: Int
    public var now: Date

    public init(
        measurements: [BodyMeasurement], adherence14d: Double?, adherence28d: Double?,
        consecutiveTrainingDays: Int, now: Date
    ) {
        self.measurements = measurements
        self.adherence14d = adherence14d
        self.adherence28d = adherence28d
        self.consecutiveTrainingDays = consecutiveTrainingDays
        self.now = now
    }
}

/// 보수적인 규칙만 쓴다. 제안은 루틴을 자동으로 바꾸지 않고, 사용자가 눌렀을 때만 반영한다.
public enum SuggestionEngine {
    public static func suggestions(_ input: SuggestionInput) -> [Suggestion] {
        let ms = input.measurements.sorted { $0.date < $1.date }
        var out: [Suggestion] = []

        // R1 골격근량이 측정 오차 이상으로 줄어듦
        let smm = ms.filter { $0.skeletalMuscleMassKg != nil }.suffix(3)
        if smm.count == 3, let a = smm.first, let b = smm.last,
           b.date.timeIntervalSince(a.date) >= 21 * 86_400,
           a.skeletalMuscleMassKg! - b.skeletalMuscleMassKg! > 1.0 {
            out.append(Suggestion(
                id: "R1", titleKo: "골격근량이 줄고 있어요",
                bodyKo: "최근 3번 측정에서 골격근량이 1kg 넘게 줄었습니다. 첫 복합 운동 두 개에 1세트씩 더하고, 무게는 낮추지 말고 유지하세요. 체중이 너무 빨리 빠지고 있지 않은지도 함께 확인하세요.",
                sourceKo: "Schoenfeld et al., 2017 (J Sports Sci, PMID 27433992) — 주간 운동량과 근비대의 용량-반응 관계 · Helms et al., 2014 (JISSN, PMID 24864135)",
                action: .addCompoundSets(2)))
        }

        // R2 감량 속도가 주당 체중의 1%를 넘음
        let recentWeights = ms.filter { input.now.timeIntervalSince($0.date) <= 28 * 86_400 }
            .map { TrendPoint(date: $0.date, value: $0.weightKg) }
        if let slope = TrendAnalyzer.slopePerWeek(recentWeights), let latest = ms.last, -slope / latest.weightKg > 0.01 {
            out.append(Suggestion(
                id: "R2", titleKo: "감량 속도가 빨라요",
                bodyKo: String(format: "최근 주당 약 %.1fkg씩 빠지고 있습니다. 근육을 지키려면 주당 체중의 0.5~1%% 감량이 권장됩니다. 식사량이 너무 적지 않은지 점검하세요.", -slope),
                sourceKo: "Helms et al., 2014 (JISSN, PMID 24864135) — 근육 유지를 위해 주당 체중의 약 0.5–1% 감량", action: .info))
        }

        // R3 운동은 꾸준한데 체지방률이 4주 이상 정체
        let bf = ms.filter { $0.bodyFatPercent != nil && input.now.timeIntervalSince($0.date) <= 42 * 86_400 }
            .map { TrendPoint(date: $0.date, value: $0.bodyFatPercent!) }
        if let slope = TrendAnalyzer.slopePerWeek(bf, minSpanDays: 28), abs(slope) < 0.1,
           let adh = input.adherence28d, adh >= 0.8 {
            out.append(Suggestion(
                id: "R3", titleKo: "체지방률이 정체돼 있어요",
                bodyKo: "운동은 꾸준한데 4주 넘게 체지방률 변화가 거의 없습니다. 원하면 가벼운 유산소를 10분 더할 수 있어요. 신체활동량이 많을수록(주 250분 초과) 의미 있는 감량과 연관됐다는 권고가 있습니다. 식단도 함께 점검하세요.",
                sourceKo: "ACSM Position Stand, Donnelly et al., 2009 (Med Sci Sports Exerc, PMID 19127177)",
                action: .addSteadyCardioMinutes(10)))
        }

        // R4 2주 달성률 60% 미만
        if let adh = input.adherence14d, adh < 0.6 {
            out.append(Suggestion(
                id: "R4", titleKo: "짧게라도 이어가요",
                bodyKo: "최근 2주 달성률이 60% 미만입니다. 시간이 없는 날은 복합 운동 2개와 유산소 5분으로 된 30분 최소 루틴을 해 보세요. 쉬는 것보다 짧게라도 하는 편이 습관 유지에 유리합니다.",
                sourceKo: "앱 규칙 (습관 유지용)", action: .minimumRoutine))
        }

        // R5 내장지방 레벨 높음
        if let v = ms.last?.visceralFatLevel, v >= 10 {
            out.append(Suggestion(
                id: "R5", titleKo: "내장지방 레벨이 높아요",
                bodyKo: "인바디 내장지방 레벨이 10 이상입니다. 운동을 계속하면서 식습관을 함께 관리하고, 필요하면 의사나 영양 전문가와 상담해 보세요.",
                sourceKo: "InBody 결과지 해석 — 내장지방 레벨 10 미만 유지 권장 (au.inbody.com/result-sheet-interpretation)", action: .info))
        }

        // R6 7일 이상 쉬지 않음
        if input.consecutiveTrainingDays >= 7 {
            out.append(Suggestion(
                id: "R6", titleKo: "하루 쉬어 가세요",
                bodyKo: "7일 넘게 쉬지 않고 운동했습니다. 이 앱의 계획은 주 6일 운동 + 하루 휴식입니다. 오늘은 휴식하거나 가벼운 걷기만 하세요.",
                sourceKo: "앱 규칙 (주 1일 휴식 계획 유지)",
                action: .restDay))
        }
        return out
    }
}
