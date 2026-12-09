import Foundation

/// 무료 개발자 계정으로 설치한 앱의 사용 기한 (프로비저닝 프로파일의 ExpirationDate)
public enum AppExpiry {
    public enum Level: Equatable, Sendable {
        /// 넉넉함
        case ok
        /// 이틀 이내 — 재설치 준비
        case soon
        /// 지남 — 앱이 열리지 않음
        case expired
    }

    /// 곧 만료로 표시하는 기준
    public static let soonInterval: TimeInterval = 2 * 24 * 3600

    /// embedded.mobileprovision(서명된 CMS 안에 plist가 그대로 들어 있음)에서 만료 시각을 읽는다
    public static func expirationDate(provisionData data: Data) -> Date? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex) else { return nil }
        let plist = data.subdata(in: start.lowerBound..<end.upperBound)
        guard let dict = try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any] else { return nil }
        return dict["ExpirationDate"] as? Date
    }

    public static func level(expiresAt: Date, now: Date) -> Level {
        let left = expiresAt.timeIntervalSince(now)
        if left <= 0 { return .expired }
        return left <= soonInterval ? .soon : .ok
    }

    /// 달력 날짜 기준 남은 날 (오늘 만료 = 0, 이미 지남 = 음수)
    public static func daysLeft(expiresAt: Date, now: Date, calendar: Calendar = .fitCore) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expiresAt)).day ?? 0
    }
}
