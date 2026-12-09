import Foundation

// MARK: - 근육별 주간 세트

/// 주간 세트를 셀 근육 묶음. 운동 데이터의 주동근 이름을 여기로 모은다.
public enum MuscleGroup: String, CaseIterable, Hashable, Sendable {
    case chest, shoulders, rearDelts, back, triceps, biceps, forearms, core, quads, glutes, hamstrings, calves

    public var nameKo: String {
        switch self {
        case .chest: "가슴"
        case .shoulders: "어깨 앞·옆"
        case .rearDelts: "어깨 뒤"
        case .back: "등"
        case .triceps: "삼두"
        case .biceps: "이두"
        case .forearms: "전완·악력"
        case .core: "복부·코어"
        case .quads: "허벅지 앞"
        case .glutes: "엉덩이"
        case .hamstrings: "허벅지 뒤"
        case .calves: "종아리"
        }
    }

    /// 주동근 이름(한국어) → 묶음. 순서가 중요하다(‘후면 삼각근’을 ‘삼각근’보다 먼저).
    public static func group(for muscleKo: String) -> MuscleGroup? {
        let rules: [(String, MuscleGroup)] = [
            ("후면 삼각근", .rearDelts), ("삼각근", .shoulders), ("대흉근", .chest),
            ("광배근", .back), ("능형근", .back), ("승모근", .back),
            ("삼두", .triceps), ("이두", .biceps), ("상완근", .biceps),
            ("전완", .forearms), ("악력", .forearms),
            ("복", .core), ("코어", .core),
            ("대퇴사두", .quads), ("둔근", .glutes), ("햄스트링", .hamstrings),
            ("비복근", .calves), ("가자미근", .calves),
            // ACE 운동 라이브러리의 표적 부위 표기 (맨몸 운동)
            ("척추기립근", .back), ("견갑", .back), ("엉덩이", .glutes), ("어깨", .shoulders), ("등", .back),
        ]
        return rules.first { muscleKo.contains($0.0) }?.1
    }

    /// 한 운동이 세트마다 올려 주는 묶음 (주동근만, 중복 없이)
    public static func groups(for primaryMuscles: [Muscle]) -> Set<MuscleGroup> {
        Set(primaryMuscles.compactMap { group(for: $0.ko) })
    }
}

/// Schoenfeld 외 2017 메타분석의 주간 세트 구간
public enum VolumeBand: Sendable {
    case under5, from5to9, tenPlus

    public init(sets: Int) {
        self = sets < 5 ? .under5 : (sets < 10 ? .from5to9 : .tenPlus)
    }

    public var nameKo: String {
        switch self {
        case .under5: "5세트 미만"
        case .from5to9: "5–9세트"
        case .tenPlus: "10세트 이상"
        }
    }
}

public enum WeeklyVolume {
    public static let noteKo =
        "주동근으로 한 세트만 셉니다. 메타분석(Schoenfeld 외 2017)에서 주간 세트가 많을수록 근비대가 커지는 용량-반응 관계가 확인됐고(세트 1개당 약 0.37%), 5세트 미만·5–9·10세트 이상으로 나눈 비교는 통계적 경향 수준(P = 0.074)이었습니다."
    public static let sourceKo =
        "Schoenfeld BJ, Ogborn D, Krieger JW. Dose-response relationship between weekly resistance training volume and increases in muscle mass. J Sports Sci 2017;35(11):1073–1082."

    /// (주동근, 완료 세트 수) 목록 → 묶음별 주간 세트
    public static func sets(_ items: [(primaryMuscles: [Muscle], doneSets: Int)]) -> [MuscleGroup: Int] {
        var out: [MuscleGroup: Int] = [:]
        for it in items where it.doneSets > 0 {
            for g in MuscleGroup.groups(for: it.primaryMuscles) { out[g, default: 0] += it.doneSets }
        }
        return out
    }
}

// MARK: - 주간 리포트

public struct ExerciseWeek: Hashable, Sendable {
    public let exerciseId: String
    public let primaryMuscles: [Muscle]
    public let doneSets: Int
    /// 완료 세트의 무게 × 반복 합
    public let volumeKg: Double
    /// 이번 주 가장 무거운 완료 세트
    public let topWeightKg: Double?
    /// 이번 주보다 앞선 마지막 기록의 가장 무거운 세트
    public let previousTopKg: Double?

    public init(exerciseId: String, primaryMuscles: [Muscle], doneSets: Int, volumeKg: Double, topWeightKg: Double?, previousTopKg: Double?) {
        self.exerciseId = exerciseId
        self.primaryMuscles = primaryMuscles
        self.doneSets = doneSets
        self.volumeKg = volumeKg
        self.topWeightKg = topWeightKg
        self.previousTopKg = previousTopKg
    }
}

public struct SessionWeek: Sendable {
    public let day: DayKey
    public let completed: Bool
    public let exercises: [ExerciseWeek]
    /// 마무리 스트레칭을 체크한 날
    public let stretched: Bool

    public init(day: DayKey, completed: Bool, exercises: [ExerciseWeek], stretched: Bool = false) {
        self.day = day
        self.completed = completed
        self.exercises = exercises
        self.stretched = stretched
    }
}

public struct StrengthChange: Hashable, Sendable {
    public let exerciseId: String
    public let fromKg: Double
    public let toKg: Double
    public var deltaKg: Double { toKg - fromKg }
}

public struct WeightChange: Hashable, Sendable {
    public let fromKg: Double
    public let toKg: Double
    public let days: Int
    /// 주당 변화율(%). 음수 = 감소
    public let percentPerWeek: Double

    public enum Pace: Sendable { case tooFast, onTarget, slow, gaining }

    /// 감량 속도: 주당 0.5–1% (Helms 외 2014)
    public var pace: Pace {
        let loss = -percentPerWeek
        if loss > 1.0 { return .tooFast }
        if loss >= 0.5 { return .onTarget }
        return percentPerWeek > 0 ? .gaining : .slow
    }
}

public struct DietWeek: Hashable, Sendable {
    public let loggedDays: Int
    public let avgKcal: Double
    public let avgProteinG: Double
}

public struct WeeklyReport: Sendable {
    public static let lossPaceNoteKo = "근육을 지키며 감량하려면 체중을 주당 0.5–1%씩 줄이는 속도가 권장됩니다(Helms 외 2014)."

    public let weekStart: DayKey
    public let completedWorkouts: Int
    public let plannedWorkouts: Int
    public let doneSets: Int
    public let volumeKg: Double
    public let muscleSets: [MuscleGroup: Int]
    /// 이번 주 운동별 최고 무게 vs 그 전 마지막 기록 (둘 다 있는 운동만)
    public let strength: [StrengthChange]
    public let weightChange: WeightChange?
    public let diet: DietWeek?
    /// 마무리 스트레칭을 한 날 수 (ACSM: 유연성 운동 주 2–3일 이상)
    public let stretchDays: Int

    public var weekEnd: DayKey { weekStart.adding(days: 6) }
    public var increased: [StrengthChange] { strength.filter { $0.deltaKg > 0 } }
    public var decreased: [StrengthChange] { strength.filter { $0.deltaKg < 0 } }

    /// - measurements: 전체 체성분 기록. 이번 주 끝에서 6주 안의 첫·마지막 기록으로 변화율을 낸다(7일 이상 떨어져야 함).
    /// - dietDays: 이번 주에 식단을 기록한 날들의 하루 합계
    public init(weekStart: DayKey, sessions: [SessionWeek], plannedWorkouts: Int,
                measurements: [BodyMeasurement], dietDays: [Nutrients], calendar: Calendar = .fitCore) {
        self.weekStart = weekStart
        let end = weekStart.adding(days: 6)
        let inWeek = sessions.filter { $0.day >= weekStart && $0.day <= end }
        self.plannedWorkouts = plannedWorkouts
        completedWorkouts = inWeek.filter(\.completed).count
        stretchDays = inWeek.filter(\.stretched).count
        let exercises = inWeek.flatMap(\.exercises)
        doneSets = exercises.reduce(0) { $0 + $1.doneSets }
        volumeKg = exercises.reduce(0) { $0 + $1.volumeKg }
        muscleSets = WeeklyVolume.sets(exercises.map { ($0.primaryMuscles, $0.doneSets) })

        // 같은 운동을 한 주에 두 번 했으면: 주 최고 무게 vs 주 시작 전 마지막 기록
        var byId: [String: (top: Double, prev: Double?)] = [:]
        var order: [String] = []
        for e in exercises {
            guard let top = e.topWeightKg else { continue }
            if let cur = byId[e.exerciseId] {
                byId[e.exerciseId] = (max(cur.top, top), cur.prev)
            } else {
                byId[e.exerciseId] = (top, e.previousTopKg)
                order.append(e.exerciseId)
            }
        }
        strength = order.compactMap { id in
            guard let v = byId[id], let prev = v.prev else { return nil }
            return StrengthChange(exerciseId: id, fromKg: prev, toKg: v.top)
        }

        let endDate = end.date(calendar: calendar).addingTimeInterval(86_400)
        let window = measurements
            .filter { $0.date < endDate && $0.date >= endDate.addingTimeInterval(-42 * 86_400) }
            .sorted { $0.date < $1.date }
        if let a = window.first, let b = window.last {
            let days = Int((b.date.timeIntervalSince(a.date) / 86_400).rounded())
            weightChange = days >= 7 && a.weightKg > 0
                ? WeightChange(fromKg: a.weightKg, toKg: b.weightKg, days: days,
                               percentPerWeek: (b.weightKg - a.weightKg) / a.weightKg * 100 / (Double(days) / 7))
                : nil
        } else {
            weightChange = nil
        }

        diet = dietDays.isEmpty ? nil : DietWeek(
            loggedDays: dietDays.count,
            avgKcal: dietDays.reduce(0) { $0 + $1.kcal } / Double(dietDays.count),
            avgProteinG: dietDays.reduce(0) { $0 + $1.proteinG } / Double(dietDays.count)
        )
    }

    /// 주의 시작(월요일)
    public static func weekStart(containing day: DayKey, calendar: Calendar = .fitCore) -> DayKey {
        let d = day.date(calendar: calendar)
        return calendar.dateInterval(of: .weekOfYear, for: d).map { DayKey($0.start, calendar: calendar) } ?? day
    }
}
