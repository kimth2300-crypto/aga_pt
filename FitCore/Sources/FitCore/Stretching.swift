import Foundation

/// 운동 뒤 마무리 스트레칭 (정적 스트레칭).
/// 모든 자세·유지 시간은 ACE Exercise Library 원문을, 주당 빈도는 ACSM 권고(Page 2012 인용)를 따른다.
public struct Stretch: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let nameKo: String
    public let nameEn: String
    public let targetKo: String
    public let equipmentKo: String
    /// 한쪽씩 하는 동작
    public let perSide: Bool
    public let holdSecondsMin: Int
    public let holdSecondsMax: Int
    public let repsMin: Int
    public let repsMax: Int
    public let stepsKo: [String]
    public let cautionKo: [String]
    /// 아픈 부위 태그 — 해당 부위가 아프면 추천에서 뺀다
    public let painTags: [String]
    public let source: SourceRef
    public let verifiedAt: String

    /// "15–30초 × 2–4회 (한쪽씩)"
    public var prescriptionKo: String {
        "\(holdSecondsMin)–\(holdSecondsMax)초 × \(repsMin)–\(repsMax)회" + (perSide ? " (한쪽씩)" : "")
    }

    /// 권고 중 가장 적게 했을 때의 소요 시간(초) — 유지 시간 중간값 × 최소 반복(한쪽씩이면 양쪽)
    public var estimatedSeconds: Int {
        ((holdSecondsMin + holdSecondsMax) / 2) * repsMin * (perSide ? 2 : 1)
    }
}

public struct StretchSplit: Codable, Hashable, Sendable {
    public let split: SplitDay
    public let noteKo: String
    public let stretchIds: [String]
}

public struct StretchFile: Codable, Sendable {
    public let schemaVersion: Int
    public let guideKo: String
    /// ACSM 권고(주 2–3일 이상)에서 앱이 목표로 삼는 날 수
    public let weeklyTargetDays: Int
    public let sources: [SourceRef]
    public let stretches: [Stretch]
    public let splits: [StretchSplit]

    public func split(_ s: SplitDay) -> StretchSplit? { splits.first { $0.split == s } }

    /// 그날 분할의 마무리 스트레칭. 아픈 부위가 있으면 그 동작은 뺀다.
    public func routine(for split: SplitDay, excludedPainTags: Set<String> = []) -> [Stretch] {
        let byId = Dictionary(stretches.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return (self.split(split)?.stretchIds ?? []).compactMap { byId[$0] }
            .filter { excludedPainTags.isDisjoint(with: $0.painTags) }
    }

    public func stretch(id: String) -> Stretch? { stretches.first { $0.id == id } }
}

/// 하루 기록 상태 — 체크를 하나도 안 한 날을 '안 한 날'과 구분하기 위한 표시
public enum DayStatus: String, Codable, CaseIterable, Sendable {
    /// 표시 없음 (체크한 대로 판단)
    case none
    /// 운동은 했지만 세트 기록을 생략함
    case didWorkout
    /// 쉬었음 (계획에 없던 휴식)
    case rested

    public var nameKo: String {
        switch self {
        case .none: "표시 없음"
        case .didWorkout: "운동함 (기록 생략)"
        case .rested: "쉬었음"
        }
    }
}
