import Foundation

// 운동 동작 도식. 사진 대신 관절 각도로 그리는 단순한 옆모습(또는 앞·뒷모습) 그림이다.
// 자세는 각 운동의 설명(ACE Exercise Library 대조)에 맞춘 개략도이며, 정확한 자세는 설명·영상을 따른다.
// 좌표: 가로 0–100, 세로 0–125, y는 위쪽이 +. 각도는 도(°), 0 = 오른쪽, 90 = 위.

public struct V2: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public static func + (a: V2, b: V2) -> V2 { V2(a.x + b.x, a.y + b.y) }
    public static func - (a: V2, b: V2) -> V2 { V2(a.x - b.x, a.y - b.y) }
    public static func * (a: V2, k: Double) -> V2 { V2(a.x * k, a.y * k) }
    public static func dir(_ deg: Double) -> V2 { let r = deg * .pi / 180; return V2(cos(r), sin(r)) }
}

public enum FigureAnchor: Hashable, Sendable {
    case ankle(V2), hip(V2), wrist(V2), shoulder(V2)
}

public enum SegmentLength {
    public static let torso = 30.0, neck = 4.0, headRadius = 5.5
    public static let upperArm = 16.0, forearm = 15.0, thigh = 23.0, shin = 22.0, foot = 7.0
}

/// 옆모습 자세 (오른쪽을 보고 선 사람 기준). 몸통은 엉덩이→어깨, 팔은 어깨→팔꿈치→손목, 다리는 엉덩이→무릎→발목 방향 각도.
public struct SidePose: Hashable, Sendable {
    public var anchor: FigureAnchor
    public var torso: Double
    public var upperArm: Double
    public var forearm: Double
    public var thigh: Double
    public var shin: Double
    public var foot: Double
    /// 반대쪽(뒤쪽) 다리 — 런지·걷기 등
    public var thigh2: Double?
    public var shin2: Double?
    public var foot2: Double?
    /// 팔이 화면 안쪽·바깥쪽으로 향할 때 짧아 보이는 정도 (1 = 원래 길이)
    public var armScale: Double
    /// 발을 고정할 위치 — 주어지면 무릎을 역산한다(무릎이 위쪽). 힙 스러스트·브리지처럼 발이 바닥에 붙은 동작.
    public var ankleTarget: V2?
    /// 뒷발 고정 위치 — 주어지면 뒷무릎을 역산한다(무릎이 아래쪽). 불가리안 스플릿 스쿼트.
    public var rearAnkle: V2?
    /// 엎드린 자세(가슴·얼굴이 바닥 쪽) — 푸시업·플랭크·레그 컬 등. 몸의 앞뒤 방향을 그릴 때만 쓴다.
    public var prone = false

    public init(anchor: FigureAnchor, torso: Double = 90, upperArm: Double = -90, forearm: Double = -90,
                thigh: Double = -90, shin: Double = -90, foot: Double = 0,
                thigh2: Double? = nil, shin2: Double? = nil, foot2: Double? = nil,
                armScale: Double = 1, ankleTarget: V2? = nil, rearAnkle: V2? = nil) {
        self.armScale = armScale
        self.ankleTarget = ankleTarget
        self.rearAnkle = rearAnkle
        self.anchor = anchor
        self.torso = torso
        self.upperArm = upperArm
        self.forearm = forearm
        self.thigh = thigh
        self.shin = shin
        self.foot = foot
        self.thigh2 = thigh2
        self.shin2 = shin2
        self.foot2 = foot2
    }

    public struct Joints: Sendable {
        public let head, neck, shoulder, elbow, wrist, hip, knee, ankle, toe: V2
        public let knee2, ankle2, toe2: V2?

        public var all: [V2] { [head, neck, shoulder, elbow, wrist, hip, knee, ankle, toe] + [knee2, ankle2, toe2].compactMap { $0 } }
    }

    public func joints() -> Joints {
        typealias L = SegmentLength
        let hip: V2
        switch anchor {
        case .hip(let p):
            hip = p
        case .ankle(let a):
            hip = a - V2.dir(shin) * L.shin - V2.dir(thigh) * L.thigh
        case .wrist(let w):
            hip = w - V2.dir(forearm) * L.forearm - V2.dir(upperArm) * L.upperArm - V2.dir(torso) * L.torso
        case .shoulder(let s):
            hip = s - V2.dir(torso) * L.torso
        }
        let shoulder = hip + V2.dir(torso) * L.torso
        let neck = shoulder + V2.dir(torso) * L.neck
        let head = neck + V2.dir(torso) * L.headRadius
        let elbow = shoulder + V2.dir(upperArm) * (L.upperArm * armScale)
        let wrist = elbow + V2.dir(forearm) * (L.forearm * armScale)
        let knee: V2, ankle: V2
        if let t = ankleTarget {
            knee = Self.solveKnee(hip: hip, ankle: t, upper: true)
            ankle = t
        } else {
            knee = hip + V2.dir(thigh) * L.thigh
            ankle = knee + V2.dir(shin) * L.shin
        }
        let toe = ankle + V2.dir(foot) * L.foot
        var knee2: V2?, ankle2: V2?, toe2: V2?
        if let r = rearAnkle {
            knee2 = Self.solveKnee(hip: hip, ankle: r, upper: false)
            ankle2 = r
            toe2 = r + V2.dir(foot2 ?? 0) * L.foot
        } else if let t2 = thigh2, let s2 = shin2 {
            let k = hip + V2.dir(t2) * L.thigh
            let a = k + V2.dir(s2) * L.shin
            knee2 = k
            ankle2 = a
            toe2 = a + V2.dir(foot2 ?? 0) * L.foot
        }
        return Joints(head: head, neck: neck, shoulder: shoulder, elbow: elbow, wrist: wrist,
                      hip: hip, knee: knee, ankle: ankle, toe: toe, knee2: knee2, ankle2: ankle2, toe2: toe2)
    }

    /// 엉덩이·발목 위치에서 무릎 위치를 구한다 (두 원의 교점). 닿지 않으면 가장 가까운 자세로 맞춘다.
    static func solveKnee(hip: V2, ankle: V2, upper: Bool) -> V2 {
        let l1 = SegmentLength.thigh, l2 = SegmentLength.shin
        let v = ankle - hip
        let len = max((v.x * v.x + v.y * v.y).squareRoot(), 1e-6)
        let u = v * (1 / len)
        let d = min(max(len, abs(l1 - l2) + 0.01), l1 + l2 - 0.01)
        let along = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
        let h = max(0, l1 * l1 - along * along).squareRoot()
        let perp = V2(-u.y, u.x)
        let k1 = hip + u * along + perp * h
        let k2 = hip + u * along - perp * h
        return upper ? (k1.y >= k2.y ? k1 : k2) : (k1.y < k2.y ? k1 : k2)
    }
}

/// 앞(또는 뒤)에서 본 자세 — 팔을 옆으로 드는 운동용. armAngle: 0 = 팔을 내림, 90 = 어깨 높이.
public struct FrontPose: Hashable, Sendable {
    public var armAngle: Double
    public var elbowBend: Double
    public var rear: Bool

    public init(armAngle: Double, elbowBend: Double = 10, rear: Bool = false) {
        self.armAngle = armAngle
        self.elbowBend = elbowBend
        self.rear = rear
    }

    public struct Joints: Sendable {
        public let head, neck, hipCenter: V2
        public let shoulders, elbows, wrists, hips, knees, ankles: [V2] // [왼쪽, 오른쪽]
        public var all: [V2] { [head, neck, hipCenter] + shoulders + elbows + wrists + hips + knees + ankles }
    }

    public func joints() -> Joints {
        typealias L = SegmentLength
        let hipC = V2(50, 51)
        let neckBase = hipC + V2(0, L.torso)
        let neck = neckBase + V2(0, L.neck)
        let head = neck + V2(0, L.headRadius)
        let shoulders = [V2(41, neckBase.y), V2(59, neckBase.y)]
        let armDir = [-90 - armAngle, -90 + armAngle]           // 왼팔은 왼쪽으로, 오른팔은 오른쪽으로
        let foreDir = [armDir[0] - elbowBend, armDir[1] + elbowBend]
        let elbows = (0..<2).map { shoulders[$0] + V2.dir(armDir[$0]) * L.upperArm }
        let wrists = (0..<2).map { elbows[$0] + V2.dir(foreDir[$0]) * L.forearm }
        let hips = [V2(45, 51), V2(55, 51)]
        let legDir = [-94.0, -86.0]
        let knees = (0..<2).map { hips[$0] + V2.dir(legDir[$0]) * L.thigh }
        let ankles = (0..<2).map { knees[$0] + V2.dir(legDir[$0]) * L.shin }
        return Joints(head: head, neck: neck, hipCenter: hipC, shoulders: shoulders, elbows: elbows,
                      wrists: wrists, hips: hips, knees: knees, ankles: ankles)
    }
}

public enum FigurePose: Hashable, Sendable {
    case side(SidePose)
    case front(FrontPose)

    public var points: [V2] {
        switch self {
        case .side(let p): p.joints().all
        case .front(let p): p.joints().all
        }
    }
}

public enum FigureEmphasis: String, Sendable {
    /// 근육이 늘어나는 구간(이완) — 파랑
    case stretch
    /// 근육이 수축하는 구간 — 빨강
    case contract
    case neutral
    /// 버티기
    case hold
    /// 잘못된 자세 예시
    case wrong
}

public struct FigureFrame: Hashable, Sendable {
    public let pose: FigurePose
    public let label: String
    public let emphasis: FigureEmphasis
}

public enum FigureProp: Hashable, Sendable {
    case floor
    /// 평평한 벤치 (윗면 높이 29)
    case benchFlat
    /// 등받이를 기울인 벤치 (각도 °)
    case benchIncline(Double)
    /// 등받이를 세운 의자
    case benchUpright
    /// 매달리는 바 (높이)
    case bar(Double)
    /// 케이블 도르래 위치 — 손까지 줄을 그린다
    case cable(V2)
    /// 발판·박스 (x0, x1, 높이)
    case box(Double, Double, Double)
    /// 레그 프레스 발판 (발목에 붙여 그림)
    case legPressPlate
    /// 임의의 패드·지지대 선
    case line(V2, V2)
}

public enum FigureLoad: String, Sendable {
    case none, dumbbell, barbell, cable, machine
}

public enum LoadPlacement: String, Sendable {
    case hands, back, hip, knee
}

/// 강조할 근육 위치
public enum MuscleRegion: String, CaseIterable, Sendable {
    case chest, shoulderFront, shoulderSide, shoulderRear, lats, upperBack, lowerBack
    case biceps, triceps, forearms, abs, obliques, glutes, quads, hamstrings, calves

    public var nameKo: String {
        switch self {
        case .chest: "가슴"
        case .shoulderFront: "어깨 앞"
        case .shoulderSide: "어깨 옆"
        case .shoulderRear: "어깨 뒤"
        case .lats: "광배"
        case .upperBack: "등 가운데"
        case .lowerBack: "허리"
        case .biceps: "이두"
        case .triceps: "삼두"
        case .forearms: "전완·악력"
        case .abs: "복근"
        case .obliques: "옆구리"
        case .glutes: "둔근"
        case .quads: "허벅지 앞"
        case .hamstrings: "허벅지 뒤"
        case .calves: "종아리"
        }
    }
}

public struct ExerciseFigure: Sendable {
    public let frames: [FigureFrame]
    public let props: [FigureProp]
    public let load: FigureLoad
    public let loadAt: LoadPlacement
    public let muscle: MuscleRegion
    public let noteKo: String
}

// MARK: - 동작 패턴

public enum FigurePattern: String, CaseIterable, Sendable {
    case benchPress, inclinePress, fly, inclineFly, cableFlyLowHigh, cablePress
    case overheadPressSeated, overheadPressStanding, lateralRaise, pushdown, overheadExtension, skullCrusher
    case pushUp, declinePushUp, pikePushUp
    case pullUp, latPulldown, bentOverRow, oneArmRow, seatedCableRow, standingCableRow, chestSupportedRow
    case straightArmPulldown, pullover, invertedRow, facePull, reverseFly, proneYRaise
    case curl, inclineCurl, hangingKneeRaise, hangingLegRaise, deadBug, pallofPress, farmerCarry, cableCrunch
    case gobletSquat, backSquat, bodyweightSquat, legPress, romanianDeadlift, deadlift, cablePullThrough
    case singleLegRDL, reverseLunge, forwardLunge, bulgarianSplitSquat, stepUp, legCurl
    case hipThrust, gluteBridge, gluteKickback, calfRaise, calfRaiseSeated, legPressCalf
    case plank, sidePlank, reverseCrunch
    case chairDip, superman, birdDog
}

public enum ExerciseFigures {
    public static let disclaimerKo = "단순화한 도식입니다. 정확한 자세는 운동 설명과 영상을 기준으로 하세요."

    // 운동 → (패턴, 도구, 강조 근육)
    static let map: [String: (FigurePattern, FigureLoad, MuscleRegion)] = [
        // 밀기
        "bb_bench_press": (.benchPress, .barbell, .chest),
        "db_bench_press": (.benchPress, .dumbbell, .chest),
        "smith_bench_press": (.benchPress, .barbell, .chest),
        "cable_single_arm_chest_press": (.cablePress, .cable, .chest),
        "db_seated_shoulder_press": (.overheadPressSeated, .dumbbell, .shoulderFront),
        "arnold_press": (.overheadPressSeated, .dumbbell, .shoulderFront),
        "single_arm_db_overhead_press": (.overheadPressStanding, .dumbbell, .shoulderFront),
        "bb_standing_overhead_press": (.overheadPressStanding, .barbell, .shoulderFront),
        "incline_db_press": (.inclinePress, .dumbbell, .chest),
        "smith_incline_press": (.inclinePress, .barbell, .chest),
        "cable_low_to_high_fly": (.cableFlyLowHigh, .cable, .chest),
        "incline_db_fly": (.inclineFly, .dumbbell, .chest),
        "db_lateral_raise": (.lateralRaise, .dumbbell, .shoulderSide),
        "seated_db_lateral_raise": (.lateralRaise, .dumbbell, .shoulderSide),
        "cable_lateral_raise": (.lateralRaise, .cable, .shoulderSide),
        "db_v_raise": (.lateralRaise, .dumbbell, .shoulderSide),
        "rope_pushdown": (.pushdown, .cable, .triceps),
        "bar_pushdown": (.pushdown, .cable, .triceps),
        "db_overhead_triceps_extension": (.overheadExtension, .dumbbell, .triceps),
        "close_grip_bench_press": (.benchPress, .barbell, .triceps),
        "bb_lying_triceps_extension": (.skullCrusher, .barbell, .triceps),
        "push_up": (.pushUp, .none, .chest),
        "diamond_push_up": (.pushUp, .none, .triceps),
        "decline_push_up": (.declinePushUp, .none, .chest),
        "pike_push_up": (.pikePushUp, .none, .shoulderFront),
        // 당기기
        "pull_up": (.pullUp, .none, .lats),
        "chin_up": (.pullUp, .none, .lats),
        "lat_pulldown": (.latPulldown, .cable, .lats),
        "close_grip_lat_pulldown": (.latPulldown, .cable, .lats),
        "bb_bent_over_row": (.bentOverRow, .barbell, .upperBack),
        "one_arm_db_row": (.oneArmRow, .dumbbell, .lats),
        "seated_cable_row": (.seatedCableRow, .cable, .upperBack),
        "chest_supported_db_row": (.chestSupportedRow, .dumbbell, .upperBack),
        "straight_arm_pulldown": (.straightArmPulldown, .cable, .lats),
        "db_pullover": (.pullover, .dumbbell, .lats),
        "smith_inverted_row": (.invertedRow, .none, .upperBack),
        "single_arm_cable_row": (.standingCableRow, .cable, .lats),
        "face_pull": (.facePull, .cable, .shoulderRear),
        "incline_db_reverse_fly": (.reverseFly, .dumbbell, .shoulderRear),
        "cable_reverse_fly": (.reverseFly, .cable, .shoulderRear),
        "bent_over_db_reverse_fly": (.reverseFly, .dumbbell, .shoulderRear),
        "prone_y_raise": (.proneYRaise, .none, .upperBack),
        "bb_curl": (.curl, .barbell, .biceps),
        "db_alternating_curl": (.curl, .dumbbell, .biceps),
        "hammer_curl": (.curl, .dumbbell, .biceps),
        "cable_curl": (.curl, .cable, .biceps),
        "incline_db_curl": (.inclineCurl, .dumbbell, .biceps),
        "hanging_knee_raise": (.hangingKneeRaise, .none, .abs),
        "dead_bug": (.deadBug, .none, .abs),
        "pallof_press": (.pallofPress, .cable, .obliques),
        "farmer_carry": (.farmerCarry, .dumbbell, .forearms),
        "kneeling_cable_crunch": (.cableCrunch, .cable, .abs),
        // 하체
        "goblet_squat": (.gobletSquat, .dumbbell, .quads),
        "leg_press": (.legPress, .machine, .quads),
        "smith_squat": (.backSquat, .barbell, .quads),
        "bb_back_squat": (.backSquat, .barbell, .quads),
        "bb_romanian_deadlift": (.romanianDeadlift, .barbell, .hamstrings),
        "db_romanian_deadlift": (.romanianDeadlift, .dumbbell, .hamstrings),
        "bb_deadlift": (.deadlift, .barbell, .glutes),
        "cable_pull_through": (.cablePullThrough, .cable, .glutes),
        "bulgarian_split_squat": (.bulgarianSplitSquat, .dumbbell, .quads),
        "db_reverse_lunge": (.reverseLunge, .dumbbell, .glutes),
        "db_forward_lunge": (.forwardLunge, .dumbbell, .quads),
        "db_step_up": (.stepUp, .dumbbell, .glutes),
        "lying_leg_curl": (.legCurl, .machine, .hamstrings),
        "bb_hip_thrust": (.hipThrust, .barbell, .glutes),
        "db_single_leg_rdl": (.singleLegRDL, .dumbbell, .hamstrings),
        "cable_glute_kickback": (.gluteKickback, .cable, .glutes),
        "standing_db_calf_raise": (.calfRaise, .dumbbell, .calves),
        "smith_calf_raise": (.calfRaise, .barbell, .calves),
        "bw_calf_raise": (.calfRaise, .none, .calves),
        // 맨몸 루틴 전용 (exercises_home.json)
        "chair_dip": (.chairDip, .none, .triceps),
        "supermans": (.superman, .none, .lowerBack),
        "bird_dog": (.birdDog, .none, .lowerBack),
        "prone_scapular_series": (.proneYRaise, .none, .upperBack),
        "bw_bulgarian_split_squat": (.bulgarianSplitSquat, .none, .glutes),
        "bw_step_up": (.stepUp, .none, .glutes),
        "leg_press_calf_raise": (.legPressCalf, .machine, .calves),
        "seated_db_calf_raise": (.calfRaiseSeated, .dumbbell, .calves),
        "front_plank": (.plank, .none, .abs),
        "side_plank": (.sidePlank, .none, .obliques),
        "reverse_crunch": (.reverseCrunch, .none, .abs),
        "hanging_leg_raise": (.hangingLegRaise, .none, .abs),
        "bodyweight_squat": (.bodyweightSquat, .none, .quads),
        "glute_bridge": (.gluteBridge, .none, .glutes),
        "reverse_lunge_bw": (.reverseLunge, .none, .glutes),
    ]

    /// 엎드려서 하는 동작
    static let pronePatterns: Set<FigurePattern> = [
        .pushUp, .declinePushUp, .pikePushUp, .chestSupportedRow, .proneYRaise, .legCurl, .plank, .sidePlank, .superman,
    ]

    public static func figure(for exerciseId: String) -> ExerciseFigure? {
        guard let (pattern, load, muscle) = map[exerciseId] else { return nil }
        let d = definition(pattern)
        // 케이블 위치는 각 운동 설명의 풀리 높이에 맞춘다
        let pulley: V2 = switch pattern {
        case .curl: V2(76, 6)            // 가장 낮은 위치, 기계를 마주 봄
        case .lateralRaise: V2(22, 50)   // 허리 높이, 반대쪽 손으로 잡아 몸 앞을 지나감
        case .reverseFly: V2(6, 81)      // 어깨 높이, X자로 교차
        default: V2(88, 100)
        }
        let props = d.props + (load == .cable && !d.props.contains(where: { if case .cable = $0 { true } else { false } })
            ? [.cable(pulley)] : [])
        let frames = pronePatterns.contains(pattern) ? d.frames.map { fr in
            guard case .side(var p) = fr.pose else { return fr }
            p.prone = true
            return FigureFrame(pose: .side(p), label: fr.label, emphasis: fr.emphasis)
        } : d.frames
        return ExerciseFigure(frames: frames, props: props, load: load, loadAt: d.loadAt, muscle: muscle, noteKo: d.note)
    }

    // MARK: 자세 도우미

    typealias F = FigureFrame

    static func f(_ p: FigurePose, _ label: String, _ e: FigureEmphasis = .neutral) -> F { F(pose: p, label: label, emphasis: e) }

    /// 서 있기 (발목 고정)
    static func stand(_ ua: Double, _ fa: Double, torso: Double = 90, x: Double = 50, thigh: Double = -90, shin: Double = -90,
                      foot: Double = 0, thigh2: Double? = nil, shin2: Double? = nil, foot2: Double? = nil,
                      scale: Double = 1, rearAnkle: V2? = nil) -> FigurePose {
        .side(SidePose(anchor: .ankle(V2(x, 6)), torso: torso, upperArm: ua, forearm: fa, thigh: thigh, shin: shin, foot: foot,
                       thigh2: thigh2, shin2: shin2, foot2: foot2, armScale: scale, rearAnkle: rearAnkle))
    }

    /// 벤치에 누움 (엉덩이 고정, 머리는 왼쪽). scale < 1: 팔을 옆으로 벌려 짧아 보이는 모습
    static func supine(_ ua: Double, _ fa: Double, incline: Double = 0, scale: Double = 1) -> FigurePose {
        .side(SidePose(anchor: .hip(V2(60, 34)), torso: 180 - incline, upperArm: ua, forearm: fa, thigh: -12, shin: -95, foot: 0,
                       armScale: scale))
    }

    /// 등받이 세운 의자에 앉음
    static func seated(_ ua: Double, _ fa: Double, torso: Double = 90) -> FigurePose {
        .side(SidePose(anchor: .hip(V2(40, 32)), torso: torso, upperArm: ua, forearm: fa, thigh: -3, shin: -92, foot: 0))
    }

    /// 푸시업 몸 기울기 θ (발끝 고정, 머리는 왼쪽)
    static func plankBody(_ theta: Double, _ ua: Double, _ fa: Double, ankle: V2 = V2(90, 7)) -> FigurePose {
        .side(SidePose(anchor: .ankle(ankle), torso: 180 - theta, upperArm: ua, forearm: fa, thigh: -theta, shin: -theta, foot: -95))
    }

    /// 매달리기 (손목 고정)
    static func hang(_ ua: Double, _ fa: Double, torso: Double = 90, thigh: Double = -95, shin: Double = -120, y: Double = 112) -> FigurePose {
        .side(SidePose(anchor: .wrist(V2(52, y)), torso: torso, upperArm: ua, forearm: fa, thigh: thigh, shin: shin, foot: -60))
    }

    /// 숙인 자세 (힙 힌지)
    static func hinge(_ torso: Double, thigh: Double, shin: Double = -95, ua: Double = -90, fa: Double = -90) -> FigurePose {
        .side(SidePose(anchor: .ankle(V2(55, 6)), torso: torso, upperArm: ua, forearm: fa, thigh: thigh, shin: shin, foot: 0))
    }

    /// 바닥에 누움 (어깨 고정, 머리는 왼쪽)
    static func floorSupine(torso: Double = 180, ua: Double, fa: Double, thigh: Double = 0, shin: Double = 0, foot: Double = 0,
                            feetAt: V2? = nil) -> FigurePose {
        .side(SidePose(anchor: .shoulder(V2(26, 11)), torso: torso, upperArm: ua, forearm: fa, thigh: thigh, shin: shin, foot: foot,
                       ankleTarget: feetAt))
    }

    struct Definition {
        let frames: [F]
        let props: [FigureProp]
        let loadAt: LoadPlacement
        let note: String
    }

    /// 레그 프레스 좌석: 등받이 패드, 엉덩이 받침, 발판
    static let legPressProps: [FigureProp] = [
        .floor, .line(V2(37, 33), V2(12, 55)), .line(V2(28, 31), V2(46, 31)), .line(V2(38, 31), V2(38, 4)), .legPressPlate,
    ]

    static func def(_ frames: [F], _ props: [FigureProp] = [.floor], at: LoadPlacement = .hands, _ note: String) -> Definition {
        Definition(frames: frames, props: props, loadAt: at, note: note)
    }

    // MARK: 패턴별 키프레임

    static func definition(_ p: FigurePattern) -> Definition {
        switch p {
        // ── 밀기
        case .benchPress:
            return def([f(supine(90, 90), "① 팔을 편 채 시작", .contract),
                        f(supine(40, 95), "② 천천히 내리기"),
                        f(supine(-25, 88), "③ 가슴까지 · 가슴 늘어남", .stretch)],
                       [.floor, .benchFlat], "③ → ① 밀어 올리며 가슴을 조입니다")
        case .inclinePress:
            return def([f(supine(90, 90, incline: 35), "① 윗가슴 위로 편 채 시작", .contract),
                        f(supine(40, 95, incline: 35), "② 천천히 내리기"),
                        f(supine(-25, 88, incline: 35), "③ 윗가슴까지 · 늘어남", .stretch)],
                       [.floor, .benchIncline(35)], "③ → ① 밀어 올리며 윗가슴을 조입니다")
        case .fly:
            return def([f(supine(90, 90), "① 팔을 가슴 위로", .contract),
                        f(supine(60, 55, scale: 0.75), "② 넓은 원을 그리며 벌리기"),
                        f(supine(-95, -100, scale: 0.35), "③ 어깨 높이까지 · 가슴 늘어남", .stretch)],
                       [.floor, .benchFlat], "③ → ① 같은 원을 그리며 모아 수축")
        case .inclineFly:
            return def([f(supine(90, 90, incline: 35), "① 팔을 윗가슴 위로", .contract),
                        f(supine(60, 55, incline: 35, scale: 0.75), "② 넓은 원을 그리며 벌리기"),
                        f(supine(-95, -100, incline: 35, scale: 0.35), "③ 어깨 높이까지 · 늘어남", .stretch)],
                       [.floor, .benchIncline(35)], "옆모습이라 ③의 팔은 몸 옆으로 벌어져 짧게 보입니다")
        case .cableFlyLowHigh:
            return def([f(stand(-100, -85), "① 아래·뒤에서 시작 · 늘어남", .stretch),
                        f(stand(-35, -15), "② 앞·위로 모으기"),
                        f(stand(25, 35), "③ 얼굴 높이에서 수축", .contract)],
                       [.floor, .cable(V2(10, 18))], "③ → ① 천천히 되돌리기")
        case .cablePress:
            return def([f(stand(-160, 0), "① 손을 가슴 옆에 · 늘어남", .stretch),
                        f(stand(-120, 8), "② 앞으로 밀기"),
                        f(stand(-5, 0), "③ 팔을 펴며 수축", .contract)],
                       [.floor, .cable(V2(8, 80))], "몸통이 돌아가지 않게 버팁니다")
        case .overheadPressSeated:
            return def([f(seated(-80, 90), "① 어깨 높이에서 시작", .stretch),
                        f(seated(10, 85), "② 밀어 올리기"),
                        f(seated(85, 88), "③ 머리 위에서 수축", .contract)],
                       [.floor, .benchUpright], "③ → ① 등(광배)으로 끌어내리듯 천천히")
        case .overheadPressStanding:
            return def([f(stand(-80, 90), "① 어깨 앞에서 시작", .stretch),
                        f(stand(10, 85), "② 머리 위로 밀기"),
                        f(stand(85, 88), "③ 팔을 펴며 수축", .contract)],
                       [.floor], "허리를 젖히지 말고 배에 힘을 줍니다")
        case .lateralRaise:
            return def([f(.front(FrontPose(armAngle: 12)), "① 팔을 몸 옆에", .stretch),
                        f(.front(FrontPose(armAngle: 50)), "② 팔꿈치부터 옆으로"),
                        f(.front(FrontPose(armAngle: 88)), "③ 어깨 높이에서 수축", .contract)],
                       [.floor], "앞에서 본 모습 · 어깨가 귀로 올라가지 않게")
        case .pushdown:
            return def([f(stand(-95, 45), "① 팔꿈치를 굽혀 시작 · 늘어남", .stretch),
                        f(stand(-95, -15), "② 팔꿈치 고정한 채 누르기"),
                        f(stand(-95, -88), "③ 끝까지 펴며 삼두 수축", .contract)],
                       [.floor, .cable(V2(72, 118))], "팔꿈치는 옆구리에 붙인 채")
        case .overheadExtension:
            return def([f(stand(100, -100), "① 머리 뒤로 내려 삼두 늘어남", .stretch),
                        f(stand(98, 170), "② 팔꿈치만 펴기"),
                        f(stand(95, 92), "③ 머리 위로 펴며 수축", .contract)],
                       [.floor], "위팔은 움직이지 않습니다")
        case .skullCrusher:
            return def([f(supine(90, 90), "① 팔을 편 채 시작", .contract),
                        f(supine(92, 145), "② 팔꿈치만 굽히기"),
                        f(supine(95, 195), "③ 이마 쪽으로 · 삼두 늘어남", .stretch)],
                       [.floor, .benchFlat], "③ → ① 팔꿈치를 펴며 삼두 수축")
        case .pushUp:
            return def([f(plankBody(24, -90, -90), "① 팔을 편 자세", .contract),
                        f(plankBody(16, -21, -90), "② 몸통 일자로 내려가기"),
                        f(plankBody(8, 20, -90), "③ 가슴을 바닥 가까이 · 늘어남", .stretch)],
                       [.floor], "③ → ① 바닥을 밀며 가슴·삼두 수축")
        case .declinePushUp:
            return def([f(plankBody(8, -90, -90, ankle: V2(90, 28)), "① 발을 벤치에 · 팔 편 자세", .contract),
                        f(plankBody(0, -35, -90, ankle: V2(90, 28)), "② 내려가기"),
                        f(plankBody(-8, 16, -90, ankle: V2(90, 28)), "③ 가슴을 바닥 가까이 · 늘어남", .stretch)],
                       [.floor, .box(80, 100, 26)], "③ → ① 밀어 올리며 윗가슴 수축")
        case .pikePushUp:
            return def([f(.side(SidePose(anchor: .ankle(V2(84, 7)), torso: 225, upperArm: 215, forearm: 215, thigh: -60, shin: -60, foot: -95)),
                          "① 엉덩이를 높이 든 자세", .contract),
                        f(.side(SidePose(anchor: .ankle(V2(84, 7)), torso: 240, upperArm: 200, forearm: -80, thigh: -60, shin: -60, foot: -95)),
                          "② 머리를 손 사이로 내리기", .stretch)],
                       [.floor], "② → ① 밀어 올리며 어깨 수축")

        // ── 당기기
        case .pullUp:
            return def([f(hang(90, 90), "① 팔을 편 채 매달리기 · 광배 늘어남", .stretch),
                        f(hang(30, 95), "② 팔꿈치를 아래로 당기기"),
                        f(hang(-30, 90), "③ 턱을 바 가까이 · 광배 수축", .contract)],
                       [.bar(112)], "③ → ① 팔이 다 펴질 때까지 천천히")
        case .latPulldown:
            return def([f(seated(80, 85, torso: 100), "① 팔을 위로 뻗어 시작 · 늘어남", .stretch),
                        f(seated(20, 85, torso: 100), "② 팔꿈치를 옆구리로"),
                        f(seated(-100, 70, torso: 100), "③ 바를 윗가슴으로 · 광배 수축", .contract)],
                       [.floor, .benchUpright, .cable(V2(46, 122))], "몸을 크게 젖히지 않습니다")
        case .bentOverRow:
            return def([f(hinge(25, thigh: -65, ua: -90, fa: -90), "① 등을 편 채 숙이고 팔을 내림", .stretch),
                        f(hinge(25, thigh: -65, ua: -135, fa: -90), "② 배꼽 쪽으로 당기기"),
                        f(hinge(25, thigh: -65, ua: 160, fa: -95), "③ 팔꿈치를 뒤로 · 등 수축", .contract)],
                       [.floor], "③ → ① 천천히 내리기 · 등이 둥글면 안 됩니다")
        case .oneArmRow:
            // 한 무릎은 벤치 위(정강이를 벤치에), 다른 발은 바닥. 덤벨은 벤치 옆으로 늘어뜨림
            func row(_ ua: Double, _ fa: Double) -> FigurePose {
                .side(SidePose(anchor: .hip(V2(34, 52)), torso: 5, upperArm: ua, forearm: fa, thigh: -90, shin: 180, foot: 200,
                               thigh2: -80, shin2: -95, foot2: 0))
            }
            return def([f(row(-90, -90), "① 벤치에 한 손·무릎 · 팔을 내림", .stretch),
                        f(row(-130, -90), "② 팔꿈치를 뒤로 당기기"),
                        f(row(165, -95), "③ 끝까지 당겨 광배 수축", .contract)],
                       [.floor, .line(V2(6, 29), V2(58, 29)), .line(V2(12, 29), V2(12, 4)), .line(V2(52, 29), V2(52, 4))],
                       "몸통이 돌아가지 않게")
        case .seatedCableRow:
            return def([f(.side(SidePose(anchor: .hip(V2(34, 20)), torso: 92, upperArm: 0, forearm: 0, thigh: 12, shin: -12)),
                          "① 팔을 앞으로 뻗어 시작 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(34, 20)), torso: 92, upperArm: -60, forearm: 0, thigh: 12, shin: -12)),
                          "② 가슴을 들고 당기기"),
                        f(.side(SidePose(anchor: .hip(V2(34, 20)), torso: 92, upperArm: -120, forearm: 0, thigh: 12, shin: -12)),
                          "③ 배 앞까지 · 등 수축", .contract)],
                       [.floor, .cable(V2(96, 28))], "상체를 앞뒤로 흔들지 않습니다")
        case .standingCableRow:
            return def([f(stand(-5, 0), "① 팔을 앞으로 뻗어 시작 · 늘어남", .stretch),
                        f(stand(-60, 0), "② 팔꿈치를 뒤로"),
                        f(stand(-140, 5), "③ 몸 옆까지 당겨 수축", .contract)],
                       [.floor, .cable(V2(94, 80))], "몸통이 돌아가지 않게")
        case .chestSupportedRow:
            // 머리는 왼쪽, 가슴을 경사 벤치 패드에 대고 발은 바닥에
            return def([f(.side(SidePose(anchor: .hip(V2(58, 47)), torso: 150, upperArm: -90, forearm: -90, thigh: -95, shin: -85)),
                          "① 가슴을 벤치에 대고 팔을 내림", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(58, 47)), torso: 150, upperArm: -45, forearm: -90, thigh: -95, shin: -85)),
                          "② 팔꿈치를 뒤로 당기기"),
                        f(.side(SidePose(anchor: .hip(V2(58, 47)), torso: 150, upperArm: 15, forearm: -85, thigh: -95, shin: -85)),
                          "③ 견갑골을 모으며 수축", .contract)],
                       [.floor, .line(V2(61, 43.5), V2(27, 63)), .line(V2(48, 50.5), V2(48, 4))], "가슴이 벤치에서 떨어지지 않게")
        case .straightArmPulldown:
            return def([f(stand(65, 65, torso: 82), "① 팔을 편 채 위에서 시작 · 늘어남", .stretch),
                        f(stand(-5, -5, torso: 82), "② 팔을 편 채 내리기"),
                        f(stand(-80, -80, torso: 82), "③ 허리 앞까지 · 광배 수축", .contract)],
                       [.floor, .cable(V2(78, 118))], "팔꿈치를 굽히지 않습니다")
        case .pullover:
            return def([f(supine(90, 90), "① 가슴 위에서 시작", .contract),
                        f(supine(140, 140), "② 팔을 편 채 머리 뒤로"),
                        f(supine(185, 185), "③ 옆구리(광배) 늘어남", .stretch)],
                       [.floor, .benchFlat], "③ → ① 당겨 오며 광배 수축")
        case .invertedRow:
            return def([f(.side(SidePose(anchor: .ankle(V2(100, 7)), torso: 174, upperArm: 90, forearm: 90, thigh: -6, shin: -6, foot: 80)),
                          "① 몸을 일자로 매달리기 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .ankle(V2(100, 7)), torso: 152, upperArm: -60, forearm: 75, thigh: -28, shin: -28, foot: 80)),
                          "② 가슴을 바로 끌어올려 수축", .contract)],
                       [.floor, .bar(44)], "엉덩이가 처지지 않게")
        case .facePull:
            return def([f(stand(5, 5), "① 팔을 앞으로 뻗어 시작 · 늘어남", .stretch),
                        f(stand(170, 80, scale: 0.6), "② 팔꿈치를 높게 벌려 얼굴 쪽으로 · 수축", .contract)],
                       [.floor, .cable(V2(94, 88))], "② 에서 팔꿈치는 몸 옆으로 벌어져 짧게 보입니다")
        case .reverseFly:
            return def([f(.front(FrontPose(armAngle: 10, elbowBend: 5, rear: true)), "① 팔을 모아 시작", .stretch),
                        f(.front(FrontPose(armAngle: 50, elbowBend: 5, rear: true)), "② 옆으로 벌리기"),
                        f(.front(FrontPose(armAngle: 88, elbowBend: 5, rear: true)), "③ 어깨 높이 · 후면 어깨 수축", .contract)],
                       [.floor], "뒤에서 본 모습 · 숙인 자세도 팔의 궤적은 같습니다")
        case .proneYRaise:
            return def([f(.side(SidePose(anchor: .hip(V2(52, 9)), torso: 180, upperArm: 180, forearm: 180, thigh: 0, shin: 0, foot: -90)),
                          "① 엎드려 팔을 Y자로"),
                        f(.side(SidePose(anchor: .hip(V2(52, 9)), torso: 180, upperArm: 168, forearm: 166, thigh: 0, shin: 0, foot: -90)),
                          "② 팔을 들며 하부 승모근 수축", .contract)],
                       [.floor], "허리를 젖히지 말고 팔만 듭니다")
        case .curl:
            return def([f(stand(-90, -90), "① 팔을 편 채 시작 · 늘어남", .stretch),
                        f(stand(-92, 0), "② 팔꿈치 고정한 채 들기"),
                        f(stand(-95, 80), "③ 끝까지 들어 이두 수축", .contract)],
                       [.floor], "③ → ① 천천히 내리기 · 반동 금지")
        case .inclineCurl:
            return def([f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 118, upperArm: -95, forearm: -95, thigh: -3, shin: -92)),
                          "① 팔을 늘어뜨려 시작 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 118, upperArm: -100, forearm: 0, thigh: -3, shin: -92)),
                          "② 팔꿈치 고정한 채 들기"),
                        f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 118, upperArm: -102, forearm: 70, thigh: -3, shin: -92)),
                          "③ 이두 수축", .contract)],
                       [.floor, .benchIncline(60)], "위팔이 앞으로 나오지 않게")
        case .hangingKneeRaise:
            return def([f(hang(90, 90, thigh: -90, shin: -90), "① 매달리기"),
                        f(hang(90, 90, thigh: -30, shin: -100), "② 무릎 들기"),
                        f(hang(90, 90, torso: 97, thigh: 30, shin: -60), "③ 골반을 말아 아랫배 수축", .contract)],
                       [.bar(112)], "다리를 휘두르지 않습니다")
        case .hangingLegRaise:
            return def([f(hang(90, 90, thigh: -90, shin: -90), "① 매달리기"),
                        f(hang(90, 90, torso: 97, thigh: 0, shin: 0), "② 다리를 들며 복근 수축", .contract)],
                       [.bar(112)], "반동 없이 천천히 내립니다")
        case .deadBug:
            return def([f(floorSupine(ua: 90, fa: 90, thigh: 90, shin: 0), "① 팔은 위로, 무릎 90°"),
                        f(floorSupine(ua: 168, fa: 172, thigh: 8, shin: 3), "② 반대 팔·다리 뻗기 · 복근 버티기", .contract)],
                       [.floor], "허리는 바닥에 붙인 채 좌우 번갈아")
        case .pallofPress:
            return def([f(stand(-150, 5), "① 손을 가슴 앞에"),
                        f(stand(-5, 0), "② 앞으로 밀고 버티기 · 옆구리 수축", .hold)],
                       [.floor, .cable(V2(8, 80))], "몸통이 케이블 쪽으로 돌아가지 않게")
        case .farmerCarry:
            return def([f(stand(-90, -90, thigh: -80, shin: -95, thigh2: -100, shin2: -100), "① 곧게 서서 들고 걷기", .hold),
                        f(stand(-90, -90, thigh: -100, shin: -100, thigh2: -80, shin2: -95), "② 몸이 기울지 않게", .hold)],
                       [.floor], "악력·몸통 버티기")
        case .cableCrunch:
            return def([f(.side(SidePose(anchor: .hip(V2(52, 29)), torso: 95, upperArm: 105, forearm: -55, thigh: -90, shin: 180, foot: -90)),
                          "① 무릎 꿇고 로프를 머리 옆에", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(52, 29)), torso: 35, upperArm: 60, forearm: -110, thigh: -90, shin: 180, foot: -90)),
                          "② 갈비뼈를 골반 쪽으로 말기 · 복근 수축", .contract)],
                       [.floor, .cable(V2(70, 122))], "엉덩이는 제자리에 둡니다")

        // ── 하체
        case .gobletSquat:
            return def([f(stand(-70, 100), "① 덤벨을 가슴 앞에 두고 서기"),
                        f(stand(-60, 105, torso: 75, thigh: -45, shin: -110), "② 엉덩이를 뒤·아래로"),
                        f(stand(-55, 110, torso: 65, thigh: 3, shin: -118), "③ 무릎보다 낮게 · 둔근·허벅지 늘어남", .stretch)],
                       [.floor], "③ → ① 발로 바닥을 밀어 일어서며 수축")
        case .backSquat:
            return def([f(stand(-130, 70), "① 바를 등 위에 얹고 서기"),
                        f(stand(-120, 70, torso: 72, thigh: -45, shin: -110), "② 엉덩이를 뒤·아래로"),
                        f(stand(-110, 75, torso: 60, thigh: 3, shin: -118), "③ 무릎보다 낮게 · 늘어남", .stretch)],
                       [.floor], at: .back, "③ → ① 발로 밀어 일어서며 수축")
        case .bodyweightSquat:
            return def([f(stand(0, 0), "① 팔을 앞으로 뻗고 서기"),
                        f(stand(-5, 0, torso: 75, thigh: -45, shin: -110), "② 엉덩이를 뒤·아래로"),
                        f(stand(-10, 0, torso: 65, thigh: 3, shin: -118), "③ 가능한 깊이까지 · 늘어남", .stretch)],
                       [.floor], "③ → ① 일어서며 수축")
        case .legPress:
            return def([f(.side(SidePose(anchor: .hip(V2(34, 36)), torso: 128, upperArm: -60, forearm: -20, thigh: 72, shin: -20, foot: 70)),
                          "① 무릎 90°에서 시작 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(34, 36)), torso: 128, upperArm: -60, forearm: -20, thigh: 50, shin: 10, foot: 100)),
                          "② 발판 밀기"),
                        f(.side(SidePose(anchor: .hip(V2(34, 36)), torso: 128, upperArm: -60, forearm: -20, thigh: 32, shin: 28, foot: 118)),
                          "③ 무릎을 잠그지 않고 펴기 · 수축", .contract)],
                       legPressProps, "엉덩이가 좌석에서 뜨지 않게")
        case .romanianDeadlift:
            return def([f(stand(-90, -90), "① 바를 허벅지 앞에"),
                        f(hinge(50, thigh: -75), "② 엉덩이를 뒤로 밀며 숙이기"),
                        f(hinge(18, thigh: -64, shin: -97), "③ 허벅지 뒤가 당길 때까지 · 늘어남", .stretch)],
                       [.floor], "③ → ① 엉덩이를 앞으로 밀며 둔근 수축")
        case .deadlift:
            return def([f(hinge(40, thigh: -28, shin: -112), "① 바 앞에서 등을 편 채 잡기", .stretch),
                        f(hinge(60, thigh: -62, shin: -100), "② 발로 밀며 들어 올리기"),
                        f(stand(-90, -90), "③ 엉덩이를 밀어 곧게 서며 수축", .contract)],
                       [.floor], "바를 몸에 붙이고 등을 둥글게 말지 않습니다")
        case .cablePullThrough:
            return def([f(hinge(20, thigh: -64, shin: -97, ua: -100, fa: -105), "① 엉덩이를 뒤로 · 늘어남", .stretch),
                        f(stand(-95, -95), "② 엉덩이를 앞으로 밀며 둔근 수축", .contract)],
                       [.floor, .cable(V2(8, 10))], "팔로 당기지 않습니다")
        case .singleLegRDL:
            return def([f(stand(-90, -90, thigh2: -92, shin2: -92), "① 한 발로 서기"),
                        f(hinge(8, thigh: -80, shin: -95), "② 뒷다리를 뒤로 뻗으며 숙이기 · 늘어남", .stretch)],
                       [.floor], "② → ① 골반이 열리지 않게 일어서며 수축")
        case .reverseLunge:
            return def([f(stand(-90, -90, x: 58), "① 곧게 서기"),
                        f(stand(-90, -90, x: 62, thigh: -40, shin: -92, thigh2: -110, shin2: -140, foot2: -100), "② 한 발을 뒤로"),
                        f(stand(-90, -90, x: 64, thigh: -5, shin: -95, thigh2: -112, shin2: 185, foot2: -100), "③ 뒷무릎을 내리기 · 둔근 늘어남", .stretch)],
                       [.floor], "③ → ① 앞발로 밀어 일어서며 수축")
        case .forwardLunge:
            return def([f(stand(-90, -90, x: 46), "① 곧게 서기"),
                        f(stand(-90, -90, x: 64, thigh: -5, shin: -95, thigh2: -112, shin2: 185, foot2: -100), "② 앞으로 딛고 내리기 · 늘어남", .stretch)],
                       [.floor], "② → ① 앞발로 밀어 돌아오며 수축")
        case .bulgarianSplitSquat:
            // 뒷발등을 벤치에 올려 고정
            let rear = V2(22, 31)
            return def([f(stand(-70, 100, x: 60, thigh: -80, shin: -92, foot2: 180, rearAnkle: rear), "① 뒷발을 벤치에"),
                        f(stand(-70, 100, x: 60, thigh: -8, shin: -96, foot2: 180, rearAnkle: rear), "② 뒷무릎을 내리기 · 늘어남", .stretch)],
                       [.floor, .box(0, 26, 29)], "② → ① 앞발로 밀어 올라오며 수축")
        case .stepUp:
            return def([f(.side(SidePose(anchor: .ankle(V2(70, 28)), torso: 88, upperArm: -90, forearm: -90, thigh: -5, shin: -95,
                                         thigh2: -100, shin2: -95)), "① 한 발을 박스에 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .ankle(V2(70, 28)), torso: 90, upperArm: -90, forearm: -90, thigh: -90, shin: -90,
                                         thigh2: -95, shin2: -100)), "② 올린 다리로 올라서며 둔근 수축", .contract)],
                       [.floor, .box(56, 92, 26)], "뒷발로 바닥을 차지 않습니다")
        case .legCurl:
            return def([f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 180, upperArm: -120, forearm: 180, thigh: 0, shin: 0, foot: -80)),
                          "① 다리를 편 채 시작 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 180, upperArm: -120, forearm: 180, thigh: 0, shin: 50, foot: -40)),
                          "② 무릎 굽히기"),
                        f(.side(SidePose(anchor: .hip(V2(46, 32)), torso: 180, upperArm: -120, forearm: 180, thigh: 0, shin: 110, foot: 20)),
                          "③ 90° 이상 굽혀 허벅지 뒤 수축", .contract)],
                       [.floor, .benchFlat], "엉덩이가 들리지 않게")
        case .hipThrust:
            // 발은 바닥에 고정
            let feet = V2(77, 8)
            return def([f(.side(SidePose(anchor: .shoulder(V2(24, 32)), torso: 150, upperArm: -40, forearm: -10, ankleTarget: feet)),
                          "① 등 윗부분을 벤치에 · 엉덩이 내림", .stretch),
                        f(.side(SidePose(anchor: .shoulder(V2(24, 32)), torso: 180, upperArm: -40, forearm: -10, ankleTarget: feet)),
                          "② 무릎~어깨 일직선 · 둔근 수축", .contract)],
                       [.floor, .box(0, 26, 28)], at: .hip, "허리를 과하게 젖히지 않습니다")
        case .gluteBridge:
            return def([f(floorSupine(ua: -5, fa: 0, feetAt: V2(76, 6)), "① 무릎 굽혀 눕기"),
                        f(floorSupine(torso: 200, ua: -5, fa: 0, feetAt: V2(76, 6)), "② 엉덩이를 들어 둔근 수축", .contract)],
                       [.floor], "허리를 젖히지 않을 만큼만 올립니다")
        case .gluteKickback:
            return def([f(stand(-60, -30, torso: 72, thigh2: -95, shin2: -95), "① 기계를 잡고 서기"),
                        f(stand(-60, -30, torso: 72, thigh2: 200, shin2: 195), "② 다리를 뒤로 차며 둔근 수축", .contract)],
                       [.floor, .cable(V2(90, 8))], "허리를 젖히지 않습니다")
        case .calfRaise:
            return def([f(.side(SidePose(anchor: .ankle(V2(50, 8)), upperArm: -90, forearm: -90, foot: 18)), "① 뒤꿈치를 내려 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .ankle(V2(50, 14)), upperArm: -90, forearm: -90, foot: -45)), "② 뒤꿈치를 최대한 들어 수축", .contract)],
                       [.floor, .box(52, 66, 7)], "위·아래에서 잠깐 멈춥니다")
        case .calfRaiseSeated:
            return def([f(.side(SidePose(anchor: .ankle(V2(62, 9)), torso: 90, upperArm: -60, forearm: -60, thigh: -3, shin: -90, foot: 18)),
                          "① 뒤꿈치를 내려 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .ankle(V2(62, 15)), torso: 90, upperArm: -60, forearm: -60, thigh: -3, shin: -90, foot: -40)),
                          "② 뒤꿈치를 들어 수축", .contract)],
                       [.floor, .benchFlat, .box(64, 76, 7)], at: .knee, "무릎 위의 덤벨로 누릅니다")
        case .legPressCalf:
            return def([f(.side(SidePose(anchor: .hip(V2(34, 36)), torso: 128, upperArm: -60, forearm: -20, thigh: 32, shin: 28, foot: 130)),
                          "① 발끝만 발판에 · 늘어남", .stretch),
                        f(.side(SidePose(anchor: .hip(V2(34, 36)), torso: 128, upperArm: -60, forearm: -20, thigh: 32, shin: 28, foot: 70)),
                          "② 발목만 밀어 종아리 수축", .contract)],
                       legPressProps, "무릎 각도는 그대로")
        case .plank:
            return def([f(.side(SidePose(anchor: .ankle(V2(90, 7)), torso: 168, upperArm: -90, forearm: 180, thigh: -12, shin: -12, foot: -95)),
                          "✔ 머리~발끝 일직선으로 버티기", .hold),
                        f(.side(SidePose(anchor: .ankle(V2(90, 7)), torso: 160, upperArm: -90, forearm: 180, thigh: 5, shin: -20, foot: -95)),
                          "✘ 허리가 처진 자세", .wrong)],
                       [.floor], "숨을 참지 말고 배·엉덩이에 힘")
        case .sidePlank:
            return def([f(.side(SidePose(anchor: .ankle(V2(90, 7)), torso: 164, upperArm: -90, forearm: 180, thigh: -16, shin: -16, foot: -90)),
                          "✔ 몸을 일직선으로 버티기", .hold),
                        f(.side(SidePose(anchor: .ankle(V2(90, 7)), torso: 150, upperArm: -90, forearm: 180, thigh: 2, shin: -25, foot: -90)),
                          "✘ 엉덩이가 처진 자세", .wrong)],
                       [.floor], "앞에서 본 모습 · 좌우 모두")
        case .chairDip:
            // 뒤쪽 의자 모서리에 손을 짚고(손목 고정) 발은 바닥에 고정 (ACE: 위팔이 바닥과 평행할 때까지)
            let hands = V2(34, 30), feet = V2(66, 6)
            func dip(_ ua: Double, _ fa: Double) -> FigurePose {
                .side(SidePose(anchor: .wrist(hands), torso: 90, upperArm: ua, forearm: fa, ankleTarget: feet))
            }
            return def([f(dip(-100, -100), "① 팔을 편 채 엉덩이를 의자 앞으로", .contract),
                        f(dip(-145, -95), "② 팔꿈치를 굽혀 내리기"),
                        f(dip(180, -90), "③ 위팔이 바닥과 평행 · 삼두 늘어남", .stretch)],
                       [.floor, .box(8, 36, 30)], "③ → ① 다리가 아니라 팔로 밀어 올라옵니다 (ACE)")
        case .superman:
            return def([f(.side(SidePose(anchor: .hip(V2(56, 9)), torso: 180, upperArm: 180, forearm: 180, thigh: 0, shin: 0, foot: -80)),
                          "① 엎드려 팔은 머리 위로, 다리는 쭉"),
                        f(.side(SidePose(anchor: .hip(V2(56, 9)), torso: 180, upperArm: 172, forearm: 172, thigh: 7, shin: 7, foot: -75)),
                          "② 팔·다리를 몇 cm만 함께 들고 잠깐 버티기", .contract)],
                       [.floor], "허리를 꺾거나 머리를 들지 않습니다 (ACE)")
        case .birdDog:
            // 네 발 자세: 무릎은 엉덩이 아래, 손은 어깨 아래 (ACE). 옆모습이라 한쪽 팔만 보여 받치는 팔로 그림
            return def([f(.side(SidePose(anchor: .hip(V2(42, 28)), torso: 13.5, upperArm: -90, forearm: -90, thigh: -90, shin: 180, foot: 200)),
                          "① 네 발 자세 · 허리 중립"),
                        f(.side(SidePose(anchor: .hip(V2(42, 28)), torso: 13.5, upperArm: 4, forearm: 4, thigh: 176, shin: 176, foot: 180,
                                         thigh2: -90, shin2: 180, foot2: 200)),
                          "② 다리는 뒤로, 반대쪽 팔은 앞으로 — 바닥과 거의 평행", .contract)],
                       [.floor], "골반·몸통이 돌아가지 않게, 반대쪽도 (ACE)")
        case .reverseCrunch:
            return def([f(floorSupine(ua: -5, fa: 0, thigh: 90, shin: 0), "① 무릎을 엉덩이 위로"),
                        f(floorSupine(torso: 195, ua: -5, fa: 0, thigh: 125, shin: 35), "② 골반을 말아 올리며 아랫배 수축", .contract)],
                       [.floor], "다리를 휘두르지 않습니다")
        }
    }
}
