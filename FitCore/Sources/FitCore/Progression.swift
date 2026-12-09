import Foundation

/// 지난 운동의 세트 한 개 (점진적 과부하 판단용)
public struct SetResult: Hashable, Sendable {
    public let weightKg: Double?
    public let reps: Int?
    public let done: Bool

    public init(weightKg: Double?, reps: Int?, done: Bool) {
        self.weightKg = weightKg
        self.reps = reps
        self.done = done
    }
}

/// 다음 운동 목표
public enum ProgressionAdvice: Hashable, Sendable {
    /// 처음 하는 운동
    case firstTime
    /// 지난번 모든 세트를 반복 범위 위쪽까지 채움 → 무게를 한 단계 올린다
    case increase(fromKg: Double, toKg: Double, percent: Double)
    /// 같은 무게로 반복 수를 늘린다 (가장 적게 한 세트 → 범위 위쪽 목표)
    case addReps(weightKg: Double?, lowestReps: Int, targetReps: Int)
    /// 맨몸 운동처럼 올릴 무게가 없는데 범위 위쪽을 모두 채움
    case rangeCompleted(reps: Int)

    /// 오늘 세트에 미리 채울 무게
    public var suggestedWeightKg: Double? {
        switch self {
        case .increase(_, let to, _): to
        case .addReps(let w, _, _): w
        case .firstTime, .rangeCompleted: nil
        }
    }
}

/// 더블 프로그레션: 반복 범위(예: 6–10회) 안에서 반복 수를 먼저 늘리고,
/// 모든 세트가 범위 위쪽에 닿으면 무게를 운동별 최소 단위만큼 올린다.
/// 근거: ACSM 2009 진행 모델 — 현재 무게로 목표 반복 수보다 1–2회 더 할 수 있으면 2–10% 증량.
public enum ProgressionAdvisor {
    public static let acsmIncreasePercent = 2.0...10.0
    public static let sourceKo =
        "ACSM Position Stand 2009 (Med Sci Sports Exerc 41:687–708): 현재 무게로 목표 반복 수보다 1–2회 더 할 수 있으면 무게를 2–10% 올린다."

    public static func advise(lastSets: [SetResult], repsMax: Int, incrementKg: Double?) -> ProgressionAdvice {
        let done = lastSets.filter { $0.done && $0.reps != nil }
        guard !done.isEmpty else { return .firstTime }
        let top = done.compactMap(\.weightKg).max()
        let lowest = done.compactMap(\.reps).min() ?? 0
        let reachedTop = done.count == lastSets.count && lowest >= repsMax
        if reachedTop {
            if let top, top > 0, let inc = incrementKg, inc > 0 {
                return .increase(fromKg: top, toKg: top + inc, percent: inc / top * 100)
            }
            return .rangeCompleted(reps: lowest)
        }
        return .addReps(weightKg: top, lowestReps: lowest, targetReps: repsMax)
    }

    /// 최소 증량 단위가 ACSM 권장 폭(2–10%)을 넘는지 — 가벼운 덤벨처럼 한 단계가 큰 경우 알려 주기 위함
    public static func exceedsACSM(_ percent: Double) -> Bool { percent > acsmIncreasePercent.upperBound }
}
