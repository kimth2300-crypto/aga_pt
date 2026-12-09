import Foundation
import Testing
@testable import FitCore

@Suite struct SyncCoreTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1000)

    func k(_ kind: String, _ key: String) -> SyncKey { SyncKey(kind: kind, key: key) }

    @Test func detectsNewChangedUnchangedDeletedAndPlaceholder() {
        let prev: [SyncKey: SyncRecordState] = [
            k("meal", "same"): .init(hash: "h1", modifiedAt: t0, deleted: false),
            k("meal", "edited"): .init(hash: "h2", modifiedAt: t0, deleted: false),
            k("meal", "gone"): .init(hash: "h3", modifiedAt: t0, deleted: false),
            k("meal", "tomb"): .init(hash: "", modifiedAt: t0, deleted: true),
        ]
        let now = t0.addingTimeInterval(60)
        let out = SyncCore.detectLocalChanges(current: [
            k("meal", "same"): (hash: "h1", isPlaceholder: false),
            k("meal", "edited"): (hash: "h2x", isPlaceholder: false),
            k("meal", "new"): (hash: "h4", isPlaceholder: false),
            k("session", "2026-09-15"): (hash: "h5", isPlaceholder: true),
        ], previous: prev, now: now)
        #expect(out[k("meal", "same")] == prev[k("meal", "same")])
        #expect(out[k("meal", "edited")] == .init(hash: "h2x", modifiedAt: now, deleted: false))
        #expect(out[k("meal", "new")] == .init(hash: "h4", modifiedAt: now, deleted: false))
        #expect(out[k("meal", "gone")] == .init(hash: "", modifiedAt: now, deleted: true))
        #expect(out[k("meal", "tomb")] == prev[k("meal", "tomb")]) // 이미 지운 것은 그대로
        #expect(out[k("session", "2026-09-15")]?.modifiedAt == .distantPast)
    }

    @Test func newerWinsAndTiesAreDeterministic() {
        let local = SyncRecordState(hash: "b", modifiedAt: t0, deleted: false)
        #expect(SyncCore.remoteWins(local: nil, remote: local))
        #expect(SyncCore.remoteWins(local: local, remote: .init(hash: "a", modifiedAt: t0 + 1, deleted: false)))
        #expect(!SyncCore.remoteWins(local: local, remote: .init(hash: "z", modifiedAt: t0 - 1, deleted: false)))
        #expect(!SyncCore.remoteWins(local: local, remote: local)) // 같으면 그대로
        // 같은 시각·다른 내용: 두 기기 모두 같은 쪽(해시가 큰 쪽)을 고른다
        let other = SyncRecordState(hash: "c", modifiedAt: t0, deleted: false)
        #expect(SyncCore.remoteWins(local: local, remote: other))
        #expect(!SyncCore.remoteWins(local: other, remote: local))
        #expect(SyncCore.remoteWins(local: local, remote: .init(hash: "", modifiedAt: t0, deleted: true)))
        // 열어 보기만 한 기록(아주 옛날 시각)은 실제 기록에 진다
        #expect(SyncCore.remoteWins(local: .init(hash: "p", modifiedAt: .distantPast, deleted: false), remote: local))
    }

    @Test func keyRoundTripAndHash() {
        let key = k("session", "2026-09-14")
        #expect(SyncKey(id: key.id) == key)
        #expect(SyncKey(id: "구분자없음") == nil)
        #expect(SyncCore.hash("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") // SHA-256 표준 예제
    }
}
