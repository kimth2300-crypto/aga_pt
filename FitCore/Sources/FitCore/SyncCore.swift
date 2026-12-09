import CryptoKit
import Foundation

// 기기 간 동기화의 순수 규칙.
// 기록 하나는 (종류, 키)로 구분하고, 내용 해시로 이 기기에서 바뀐 것을 찾아 '고친 시각'을 붙인다.
// 다른 기기의 기록과 비교할 때는 고친 시각이 늦은 쪽이 이긴다(삭제도 기록으로 남겨 전달).

public struct SyncKey: Hashable, Codable, Comparable, Sendable {
    public let kind: String
    public let key: String

    public init(kind: String, key: String) {
        self.kind = kind
        self.key = key
    }

    /// "종류|키"
    public var id: String { "\(kind)|\(key)" }

    public init?(id: String) {
        guard let i = id.firstIndex(of: "|") else { return nil }
        kind = String(id[..<i])
        key = String(id[id.index(after: i)...])
    }

    public static func < (a: SyncKey, b: SyncKey) -> Bool { a.id < b.id }
}

public struct SyncRecordState: Codable, Hashable, Sendable {
    /// 내용 해시 (삭제된 기록은 "")
    public var hash: String
    public var modifiedAt: Date
    public var deleted: Bool

    public init(hash: String, modifiedAt: Date, deleted: Bool) {
        self.hash = hash
        self.modifiedAt = modifiedAt
        self.deleted = deleted
    }
}

/// 동기화 파일의 기록 한 줄
public struct SyncRecord: Codable, Hashable, Sendable {
    public let kind: String
    public let key: String
    public let modifiedAt: Date
    public let deleted: Bool
    /// 기록 내용(JSON 문자열). 삭제면 nil
    public let payload: String?

    public init(kind: String, key: String, modifiedAt: Date, deleted: Bool, payload: String?) {
        self.kind = kind
        self.key = key
        self.modifiedAt = modifiedAt
        self.deleted = deleted
        self.payload = payload
    }
}

/// 기기 하나가 쓰는 동기화 파일 전체
public struct SyncEnvelope: Codable, Sendable {
    public let schema: Int
    public let deviceId: String
    public let deviceName: String
    public let exportedAt: Date
    public let records: [SyncRecord]
    /// 이 기기 앱의 사용 기한 (무료 계정 설치 아이패드). 맥 앱처럼 기한이 없으면 nil
    public let appExpiresAt: Date?

    public init(schema: Int, deviceId: String, deviceName: String, exportedAt: Date, records: [SyncRecord], appExpiresAt: Date? = nil) {
        self.schema = schema
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.exportedAt = exportedAt
        self.records = records
        self.appExpiresAt = appExpiresAt
    }
}

public enum SyncCore {
    public static func hash(_ payload: String) -> String {
        SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 지금 기록과 지난 동기화 상태를 비교해 새 상태를 만든다.
    /// - 새로 생기거나 내용이 바뀐 기록 → 고친 시각 = now
    /// - isPlaceholder(예: 열어 보기만 한 운동) → 고친 시각 = 아주 옛날 → 다른 기기의 실제 기록이 이긴다
    /// - 지난번엔 있었는데 없어진 기록 → 삭제 표시(고친 시각 = now)
    public static func detectLocalChanges(
        current: [SyncKey: (hash: String, isPlaceholder: Bool)],
        previous: [SyncKey: SyncRecordState],
        now: Date
    ) -> [SyncKey: SyncRecordState] {
        var out = previous
        for (k, c) in current {
            if let p = previous[k], !p.deleted, p.hash == c.hash { continue }
            out[k] = SyncRecordState(hash: c.hash, modifiedAt: c.isPlaceholder ? .distantPast : now, deleted: false)
        }
        for (k, p) in previous where current[k] == nil && !p.deleted {
            out[k] = SyncRecordState(hash: "", modifiedAt: now, deleted: true)
        }
        return out
    }

    /// 다른 기기의 기록이 이 기기 것을 이기는지
    public static func remoteWins(local: SyncRecordState?, remote: SyncRecordState) -> Bool {
        guard let l = local else { return true }
        if remote.modifiedAt != l.modifiedAt { return remote.modifiedAt > l.modifiedAt }
        if remote.deleted != l.deleted { return remote.deleted } // 같은 시각이면 삭제 우선
        // 같은 시각·다른 내용: 두 기기가 같은 쪽을 고르도록 해시 크기로 정한다
        return remote.hash > l.hash
    }
}
