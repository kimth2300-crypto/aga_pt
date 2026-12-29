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

// MARK: - 세트를 어디까지 밀어붙일지

/// 한 세트를 어디까지 하는지에 대한 안내.
/// 무게를 올릴 수 있는 운동은 여유를 남기고, 체중만 쓰는 운동은 실패 지점 가까이까지 간다.
public enum EffortGuide: Hashable, Sendable {
    /// 마지막에 이만큼 더 할 수 있는 상태에서 멈춘다 (무게로 강도를 올릴 수 있는 운동)
    case leaveReps(Int)
    /// 횟수를 세지 않고 더 못 할 때까지 (체중이 고정돼 강도를 올릴 수 없는 운동)
    case toFailure
    /// 자세가 무너지기 전까지 버틴다 (플랭크 등)
    case holdUntilForm

    public var shortKo: String {
        switch self {
        case .leaveReps(let n): "마지막에 \(n)회 여유"
        case .toFailure: "가능한 만큼 (더 못 할 때까지)"
        case .holdUntilForm: "자세가 유지되는 동안"
        }
    }

    public var detailKo: String {
        switch self {
        case .leaveReps(let n):
            "무게를 올릴 수 있는 운동입니다. 마지막 세트에 \(n)회 정도 더 할 수 있는 상태에서 멈추세요. "
                + "실패까지 가도 근비대·근력 차이는 뚜렷하지 않았고 피로만 더 쌓였습니다(메타분석 다수)."
        case .toFailure:
            "체중이 고정돼 무게를 올릴 수 없는 운동입니다. 횟수에 얽매이지 말고 더 못 할 때까지 하세요. "
                + "가벼운 부하에서는 실패에 가까이 가는 '노력 수준'이 총 세트 수보다 중요했습니다(Lasevicius 외 2022). "
                + "자세가 무너지면 거기서 멈추고, 그 횟수를 적으세요."
        case .holdUntilForm:
            "버티는 운동입니다. 자세가 무너지기 시작하면 멈추고 버틴 시간을 적으세요."
        }
    }

    public static let sourceKo =
        "Lasevicius T 외. Muscle failure promotes greater muscle hypertrophy in low-load but not in high-load resistance training. "
            + "J Strength Cond Res 2022;36(2):346–351. / "
            + "Grgic J 외. Effects of resistance training performed to repetition failure or non-failure on muscular strength and hypertrophy. "
            + "J Sport Health Sci 2022;11(2):202–211."

    /// 운동의 성격으로 안내를 고른다.
    /// - 버티기 운동 → 자세 유지 한계까지
    /// - 맨몸 전용 + 무게를 더할 수 없음 + 코어 운동이 아님 → 더 못 할 때까지
    /// - 그 밖(무게를 올릴 수 있음) → 여유를 남김
    public static func of(_ e: Exercise, targetRIR: Int) -> EffortGuide {
        if e.hold != nil { return .holdUntilForm }
        // 콘텐츠에 지정돼 있으면 그대로 따른다 (자세 품질이 우선인 안정화·코어 운동 등)
        switch e.effort {
        case .toFailure: return .toFailure
        case .leaveReps: return .leaveReps(targetRIR)
        case nil: break
        }
        // 무게를 더할 수 없는 운동(체중 고정)은 더 못 할 때까지
        return e.loadIncrementKg == nil ? .toFailure : .leaveReps(targetRIR)
    }
}
