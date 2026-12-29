import Foundation

// 번들 JSON(Resources/*.json)의 형태. 필드를 바꾸면 ContentValidator도 같이 고친다.

public enum SplitDay: String, Codable, CaseIterable, Sendable {
    case push, pull, legs

    public var nameKo: String {
        switch self {
        case .push: "밀기 (가슴·어깨·삼두)"
        case .pull: "당기기 (등·이두·후면어깨)"
        case .legs: "하체 (하체·코어)"
        }
    }

    public var shortKo: String {
        switch self {
        case .push: "밀기"
        case .pull: "당기기"
        case .legs: "하체"
        }
    }

    public var next: SplitDay {
        switch self {
        case .push: .pull
        case .pull: .legs
        case .legs: .push
        }
    }
}

public enum Equipment: String, Codable, CaseIterable, Sendable {
    case barbell
    case dumbbell
    case bench
    /// 바벨 거치대가 달린 벤치 프레스대
    case benchPressStation = "bench_press_station"
    case cable
    case legPress = "leg_press"
    case smithMachine = "smith_machine"
    case legCurlMachine = "leg_curl_machine"
    case legExtensionMachine = "leg_extension_machine"
    case pullupBar = "pullup_bar"
    case squatRack = "squat_rack"
    case dipBars = "dip_bars"
    case treadmill
    case bike
    case bodyweight

    public var nameKo: String {
        switch self {
        case .barbell: "바벨"
        case .dumbbell: "덤벨"
        case .bench: "벤치 (평평/각도 조절)"
        case .benchPressStation: "벤치 프레스대 (바벨 거치대 있는 벤치)"
        case .cable: "케이블 머신 (랫풀다운·로우 포함)"
        case .legPress: "레그 프레스"
        case .smithMachine: "스미스 머신"
        case .legCurlMachine: "레그 컬 머신"
        case .legExtensionMachine: "레그 익스텐션 머신"
        case .pullupBar: "풀업 바"
        case .squatRack: "스쿼트 랙 / 파워랙"
        case .dipBars: "딥스 바"
        case .treadmill: "러닝머신"
        case .bike: "실내 자전거"
        case .bodyweight: "맨몸"
        }
    }

    /// 사용자가 알려준 헬스장 기준. 스쿼트 랙·딥스 바는 선택하지 않아 꺼 둔다.
    /// 벤치 프레스대는 바벨·벤치가 있는 헬스장에 보통 있어 켜 두었다 — 설정에서 끌 수 있다.
    public static let defaultOwned: Set<Equipment> = [
        .barbell, .dumbbell, .bench, .benchPressStation, .cable, .legPress, .smithMachine,
        .legCurlMachine, .legExtensionMachine, .pullupBar, .treadmill, .bike, .bodyweight,
    ]
}

public struct Muscle: Codable, Hashable, Sendable {
    public let ko: String
    public let en: String
}

/// 손·손가락 가이드
public struct GripGuide: Codable, Hashable, Sendable {
    public let typeKo: String
    public let thumbKo: String
    public let widthKo: String
    public let wristKo: String
    public let fingersKo: String
}

public enum MediaKind: String, Codable, Sendable {
    case video, article, image
}

public struct MediaLink: Codable, Hashable, Sendable {
    public let kind: MediaKind
    public let title: String
    /// 검증된 주소만 넣는다. 없으면 searchQuery로 유튜브 검색을 연다.
    public let url: String?
    public let provider: String?
    public let searchQuery: String?
    public let verifiedAt: String?

    public var resolvedURL: URL? {
        if let url, let u = URL(string: url) { return u }
        guard let q = searchQuery?.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "https://www.youtube.com/results?search_query=\(q)")
    }
}

public struct SourceRef: Codable, Hashable, Sendable {
    public let name: String
    public let url: String?
    public let note: String?
}

/// 콘텐츠에서 직접 지정하는 노력 수준
public enum EffortKind: String, Codable, Sendable {
    /// 더 못 할 때까지 (체중이 고정돼 강도를 올릴 수 없는 운동)
    case toFailure
    /// 여유를 남기고 멈춤 (무게를 올릴 수 있거나, 자세 품질이 중요한 안정화·코어 운동)
    case leaveReps
}

public enum Mechanics: String, Codable, Sendable {
    case compound, isolation
}

public struct HoldRange: Codable, Hashable, Sendable {
    public let minSeconds: Int
    public let maxSeconds: Int
}

public struct Exercise: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameKo: String
    public let nameEn: String
    public let split: SplitDay
    /// 한 운동은 분할별로 한 슬롯에만 속한다 (하루 안 중복 방지를 단순하게 하려고).
    /// "fallback"은 순환에 나오지 않고 장비가 없을 때만 쓰는 맨몸 대체 운동.
    /// "home"은 헬스장 루틴에는 나오지 않고 맨몸 루틴(templates_home)에서만 쓰는 운동.
    public let slot: String
    public let mechanics: Mechanics
    /// 전부 있어야 할 수 있는 장비
    public let equipment: [Equipment]
    /// 한쪽씩 하는 운동 (시간 계산에서 2배)
    public let perSide: Bool
    /// 횟수 대신 버티는 시간으로 하는 운동
    public let hold: HoldRange?
    public let primaryMuscles: [Muscle]
    public let secondaryMuscles: [Muscle]
    public let feelItKo: String
    public let setupKo: [String]
    public let stepsKo: [String]
    public let grip: GripGuide
    public let breathingKo: String
    public let mistakesKo: [String]
    public let safetyKo: [String]
    /// 통증 부위 태그. 해당 부위가 아프면 추천에서 뺀다.
    public let painTags: [String]
    public let loadIncrementKg: Double?
    /// 세트를 어디까지 하는지 직접 지정 (없으면 운동 성격으로 자동 판단)
    public let effort: EffortKind?
    public let media: [MediaLink]
    public let sources: [SourceRef]
    public let verifiedAt: String?

    public var isBodyweightOnly: Bool { equipment.allSatisfy { $0 == .bodyweight } }
}

public enum SlotRole: String, Codable, Sendable {
    case compound, accessory, finisher
}

public struct Prescription: Codable, Hashable, Sendable {
    public var sets: Int
    /// 시간이 모자랄 때 줄일 수 있는 최소 세트
    public let minSets: Int
    public let repsMin: Int
    public let repsMax: Int
    public let restSec: Int
    /// 세트 끝에 남겨둘 반복 수 (Reps In Reserve)
    public let targetRIR: Int
    public let warmupSets: Int
}

public struct SlotTemplate: Codable, Hashable, Sendable {
    public let id: String
    public let nameKo: String
    public let role: SlotRole
    /// 클수록 나중에 줄인다
    public let priority: Int
    public let prescription: Prescription
    /// 장비·통증 때문에 후보가 없을 때 쓰는 맨몸 운동
    public let fallbackExerciseId: String?
    /// 맨몸 루틴 슬롯: 이 목록의 운동만 후보로 쓴다 (운동의 분할·슬롯 이름과 무관)
    public var candidateIds: [String]? = nil
}

public struct SplitTemplate: Codable, Hashable, Sendable {
    public let split: SplitDay
    public let slots: [SlotTemplate]
    /// 이 분할 날의 유산소 순환 (회차마다 다음 것)
    public let cardioRotation: [String]
    /// 짧은 버전일 때의 유산소 순환. 없으면 가능한 유산소 중 가장 짧은 것
    public var shortCardioRotation: [String]? = nil
}

public struct TemplateFile: Codable, Sendable {
    public let schemaVersion: Int
    public let strengthBudgetMinutes: Int
    public let workSecondsPerSet: Int
    public let transitionSeconds: Int
    public let warmupSetSeconds: Int
    public let timingNoteKo: String
    public let prescriptionNoteKo: String
    public let splits: [SplitTemplate]
    public let sources: [SourceRef]
}

public struct CardioStep: Codable, Hashable, Sendable {
    public let labelKo: String
    public let seconds: Int
    public let repeats: Int
    public let intensityKo: String
}

public struct CardioProtocol: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameKo: String
    public let equipment: Equipment
    public let isHighIntensity: Bool
    public let steps: [CardioStep]
    public let howToKo: [String]
    public let intensityGuideKo: String
    public let cautionKo: [String]
    /// 원 연구 방식에서 바꾼 점이 있으면 반드시 적는다
    public let adaptationNoteKo: String?
    public let sources: [SourceRef]
    public let verifiedAt: String?

    public var totalSeconds: Int { steps.reduce(0) { $0 + $1.seconds * $1.repeats } }
}

public enum Attribution: String, Codable, Sendable {
    /// 출처(원문·문헌)로 확인된 인용
    case verified
    /// 속담
    case proverb
    /// 작자 미상
    case anonymous
}

public struct Quote: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let textKo: String
    public let textOriginal: String?
    public let author: String?
    public let authorKo: String?
    public let attribution: Attribution
    public let sourceName: String?
    public let sourceUrl: String?
    public let verifiedAt: String?

    public var bylineKo: String {
        switch attribution {
        case .verified: authorKo ?? author ?? "작자 미상"
        case .proverb: "속담"
        case .anonymous: "작자 미상"
        }
    }
}

// JSON 파일 최상위 래퍼
struct ExerciseFile: Codable { let schemaVersion: Int; let exercises: [Exercise] }
struct CardioFile: Codable { let schemaVersion: Int; let protocols: [CardioProtocol] }
struct QuoteFile: Codable { let schemaVersion: Int; let quotes: [Quote] }
