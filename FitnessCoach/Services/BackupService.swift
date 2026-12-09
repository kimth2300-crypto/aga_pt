import Foundation
import SQLite3

/// 기록 백업·복원. 백업은 SQLite `VACUUM INTO`로 만든 한 파일짜리 스냅샷이라 앱이 켜져 있어도 일관된 사본이 된다.
enum BackupService {
    enum Kind: String, CaseIterable {
        case auto, manual, beforeRestore = "before-restore", cloud

        var nameKo: String {
            switch self {
            case .auto: "자동"
            case .manual: "직접"
            case .beforeRestore: "복원 전"
            case .cloud: "iCloud에서 가져옴"
            }
        }
    }

    struct Item: Identifiable, Hashable {
        let url: URL
        let date: Date
        let kind: Kind
        var id: URL { url }
    }

    enum BackupError: LocalizedError {
        case noStore
        case sqlite(String)

        var errorDescription: String? {
            switch self {
            case .noStore: "기록 파일을 찾을 수 없습니다."
            case .sqlite(let m): "백업 파일을 만들지 못했습니다: \(m)"
            }
        }
    }

    /// 자동 백업은 최근 이만큼만 남긴다 (직접 백업·복원 전 백업은 지우지 않음)
    static let keepAuto = 14
    static let pendingRestoreKey = "pendingRestorePath"

    static var folder: URL {
        let dir = URL.applicationSupportDirectory.appending(path: "FitCoach/Backups", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    // MARK: 파일 단위 동작 (점검에서 임시 폴더로 직접 부른다)

    /// 저장소 → 한 파일짜리 일관된 사본
    static func snapshot(of store: URL, to dest: URL) throws {
        guard FileManager.default.fileExists(atPath: store.path) else { throw BackupError.noStore }
        try? FileManager.default.removeItem(at: dest)
        var db: OpaquePointer?
        guard sqlite3_open_v2(store.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            let m = db.map { String(cString: sqlite3_errmsg($0)) } ?? "열기 실패"
            sqlite3_close(db)
            throw BackupError.sqlite(m)
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 3000)
        let sql = "VACUUM INTO '\(dest.path.replacingOccurrences(of: "'", with: "''"))'"
        var err: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &err) == SQLITE_OK else {
            let m = err.map { String(cString: $0) } ?? "알 수 없는 오류"
            sqlite3_free(err)
            throw BackupError.sqlite(m)
        }
    }

    /// 백업 파일로 저장소를 바꾼다. 저장소가 열려 있지 않을 때(앱 시작 직후)만 불러야 한다.
    static func restore(from backup: URL, to store: URL) throws {
        let fm = FileManager.default
        for suffix in ["", "-wal", "-shm"] {
            try? fm.removeItem(atPath: store.path + suffix)
        }
        try fm.copyItem(at: backup, to: store)
    }

    // MARK: 앱에서 쓰는 동작

    @discardableResult
    static func makeBackup(_ kind: Kind, now: Date = Date()) throws -> URL {
        guard let store = DataStore.storeURL else { throw BackupError.noStore }
        let dest = folder.appending(path: "FitCoach-\(stamp.string(from: now))-\(kind.rawValue).store")
        try snapshot(of: store, to: dest)
        prune()
        return dest
    }

    static func list() -> [Item] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { url -> Item? in
            // FitCoach-20260914-130501-auto.store
            let parts = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 3).map(String.init)
            guard url.pathExtension == "store", parts.count == 4, parts[0] == "FitCoach",
                  let d = stamp.date(from: parts[1] + "-" + parts[2]), let k = Kind(rawValue: parts[3]) else { return nil }
            return Item(url: url, date: d, kind: k)
        }
        .sorted { $0.date > $1.date }
    }

    static func prune() {
        for old in list().filter({ $0.kind == .auto }).dropFirst(keepAuto) {
            try? FileManager.default.removeItem(at: old.url)
        }
    }

    /// 앱 시작 시(저장소를 열기 전): 예약된 복원을 적용하고, 마지막 자동 백업이 20시간 넘었으면 새로 만든다.
    static func prepareOnLaunch(now: Date = Date()) {
        guard let store = DataStore.storeURL else { return }
        if let path = UserDefaults.standard.string(forKey: pendingRestoreKey) {
            UserDefaults.standard.removeObject(forKey: pendingRestoreKey)
            let backup = URL(fileURLWithPath: path)
            if FileManager.default.fileExists(atPath: backup.path) {
                try? makeBackup(.beforeRestore, now: now)
                try? restore(from: backup, to: store)
            }
        }
        guard FileManager.default.fileExists(atPath: store.path) else { return }
        let lastAuto = list().first { $0.kind == .auto }?.date
        if lastAuto.map({ now.timeIntervalSince($0) > 20 * 3600 }) ?? true {
            try? makeBackup(.auto, now: now)
        }
    }

    /// iCloud Drive 백업은 내려받기 전일 수 있어, 이 기기 백업 폴더로 먼저 복사한 뒤 복원한다.
    static func importCloudBackup(_ url: URL) throws -> Item {
        let dest = folder.appending(path: url.lastPathComponent)
        if !FileManager.default.fileExists(atPath: dest.path) {
            try SyncEngine.coordinatedRead(url).write(to: dest, options: .atomic)
        }
        guard let item = list().first(where: { $0.url.lastPathComponent == dest.lastPathComponent }) else {
            throw BackupError.sqlite("백업 파일 이름을 읽을 수 없습니다.")
        }
        return item
    }

    static func scheduleRestore(_ item: Item) {
        UserDefaults.standard.set(item.url.path, forKey: pendingRestoreKey)
    }
}
