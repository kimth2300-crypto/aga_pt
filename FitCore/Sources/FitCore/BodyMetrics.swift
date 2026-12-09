import Foundation

/// 인바디 한 번 측정값. 인바디가 없는 항목은 nil.
public struct BodyMeasurement: Codable, Hashable, Sendable {
    public var date: Date
    public var weightKg: Double
    public var skeletalMuscleMassKg: Double?
    public var bodyFatMassKg: Double?
    public var bodyFatPercent: Double?
    public var bmrKcal: Double?
    public var visceralFatLevel: Int?

    public init(
        date: Date, weightKg: Double, skeletalMuscleMassKg: Double? = nil, bodyFatMassKg: Double? = nil,
        bodyFatPercent: Double? = nil, bmrKcal: Double? = nil, visceralFatLevel: Int? = nil
    ) {
        self.date = date
        self.weightKg = weightKg
        self.skeletalMuscleMassKg = skeletalMuscleMassKg
        self.bodyFatMassKg = bodyFatMassKg
        self.bodyFatPercent = bodyFatPercent
        self.bmrKcal = bmrKcal
        self.visceralFatLevel = visceralFatLevel
    }

    /// 체지방량이 없으면 체지방률로 계산
    public var resolvedBodyFatMassKg: Double? {
        bodyFatMassKg ?? bodyFatPercent.map { weightKg * $0 / 100 }
    }
}

/// 대한비만학회 기준 BMI 구간
public enum BMIClassKorea: String, Sendable {
    case underweight, normal, preobese, obese1, obese2, obese3

    public var nameKo: String {
        switch self {
        case .underweight: "저체중"
        case .normal: "정상"
        case .preobese: "비만 전단계"
        case .obese1: "1단계 비만"
        case .obese2: "2단계 비만"
        case .obese3: "3단계 비만"
        }
    }
}

public enum BodyMetrics {
    public static func bmi(weightKg: Double, heightCm: Double) -> Double {
        let m = heightCm / 100
        return weightKg / (m * m)
    }

    public static func bmiClassKorea(_ bmi: Double) -> BMIClassKorea {
        switch bmi {
        case ..<18.5: .underweight
        case ..<23: .normal
        case ..<25: .preobese
        case ..<30: .obese1
        case ..<35: .obese2
        default: .obese3
        }
    }

    public static let bmiCaveatKo =
        "BMI는 키와 몸무게만으로 계산해 근육과 지방을 구분하지 못합니다. 근육량이 많으면 실제보다 높게 나오므로 체지방률과 골격근량을 우선해서 보세요."

    /// 제지방량 = 체중 − 체지방량
    public static func fatFreeMass(weightKg: Double, bodyFatMassKg: Double) -> Double {
        weightKg - bodyFatMassKg
    }

    /// 제지방량 지수 (Kouri et al., 1995)
    public static func ffmi(fatFreeMassKg: Double, heightCm: Double) -> Double {
        let m = heightCm / 100
        return fatFreeMassKg / (m * m)
    }

    /// Kouri et al. (1995, PMID 7496846)의 키 보정 FFMI: FFMI + 6.3 × (1.80 − 키[m]).
    /// 같은 논문에서 약물을 쓰지 않은 운동선수의 상한은 약 25.0.
    public static func normalizedFFMI(fatFreeMassKg: Double, heightCm: Double) -> Double {
        ffmi(fatFreeMassKg: fatFreeMassKg, heightCm: heightCm) + 6.3 * (1.8 - heightCm / 100)
    }

    /// Katch-McArdle 기초대사량 추정식 (370 + 21.6 × 제지방량). 인바디가 준 값이 있으면 그것을 우선한다.
    public static func katchMcArdleBMR(fatFreeMassKg: Double) -> Double {
        370 + 21.6 * fatFreeMassKg
    }

    public static func skeletalMusclePercent(smmKg: Double, weightKg: Double) -> Double {
        smmKg / weightKg * 100
    }
}

/// 홈 화면 "신체 상태" 카드에 쓰는 요약
public struct BodyStatus: Sendable {
    public let latest: BodyMeasurement
    public let previous: BodyMeasurement?
    public let heightCm: Double

    public init?(measurements: [BodyMeasurement], heightCm: Double) {
        let sorted = measurements.sorted { $0.date < $1.date }
        guard let last = sorted.last else { return nil }
        latest = last
        previous = sorted.dropLast().last
        self.heightCm = heightCm
    }

    public var bmi: Double { BodyMetrics.bmi(weightKg: latest.weightKg, heightCm: heightCm) }
    public var bmiClass: BMIClassKorea { BodyMetrics.bmiClassKorea(bmi) }

    public var fatFreeMassKg: Double? {
        latest.resolvedBodyFatMassKg.map { BodyMetrics.fatFreeMass(weightKg: latest.weightKg, bodyFatMassKg: $0) }
    }

    public var ffmi: Double? { fatFreeMassKg.map { BodyMetrics.ffmi(fatFreeMassKg: $0, heightCm: heightCm) } }

    /// 인바디 값 우선, 없으면 Katch-McArdle 추정
    public var bmr: (kcal: Double, isEstimate: Bool)? {
        if let v = latest.bmrKcal { return (v, false) }
        return fatFreeMassKg.map { (BodyMetrics.katchMcArdleBMR(fatFreeMassKg: $0), true) }
    }

    public func delta(_ key: KeyPath<BodyMeasurement, Double?>) -> Double? {
        guard let p = previous, let a = p[keyPath: key], let b = latest[keyPath: key] else { return nil }
        return b - a
    }

    public var weightDelta: Double? { previous.map { latest.weightKg - $0.weightKg } }
}
