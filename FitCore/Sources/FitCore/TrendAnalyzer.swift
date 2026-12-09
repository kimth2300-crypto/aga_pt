import Foundation

public struct TrendPoint: Hashable, Sendable {
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public enum TrendPeriod: String, CaseIterable, Sendable {
    case weekly, monthly

    public var nameKo: String { self == .weekly ? "주간" : "월간" }
}

public enum TrendAnalyzer {
    public static let measurementNoteKo =
        "체성분 측정(생체전기저항)은 수분·식사·운동 직후 여부에 따라 달라집니다. 같은 요일·같은 시간·공복 등 같은 조건에서 재야 추세를 믿을 수 있어요."

    /// 최소제곱 기울기 (단위/주). 점이 3개 미만이거나 기간이 14일 미만이면 nil — 소음을 추세로 오해하지 않게.
    public static func slopePerWeek(_ points: [TrendPoint], minPoints: Int = 3, minSpanDays: Double = 14) -> Double? {
        guard points.count >= minPoints,
              let first = points.map(\.date).min(), let last = points.map(\.date).max(),
              last.timeIntervalSince(first) >= minSpanDays * 86_400 else { return nil }
        let xs = points.map { $0.date.timeIntervalSince(first) / (7 * 86_400) }
        let ys = points.map(\.value)
        let n = Double(points.count)
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        let sxx = xs.reduce(0) { $0 + ($1 - mx) * ($1 - mx) }
        guard sxx > 0 else { return nil }
        let sxy = zip(xs, ys).reduce(0) { $0 + ($1.0 - mx) * ($1.1 - my) }
        return sxy / sxx
    }

    /// 주(월요일 시작)·월 단위 평균. date는 구간 시작일.
    public static func buckets(_ points: [TrendPoint], period: TrendPeriod, calendar: Calendar = .fitCore) -> [TrendPoint] {
        let component: Calendar.Component = period == .weekly ? .weekOfYear : .month
        var groups: [Date: [Double]] = [:]
        for p in points {
            guard let start = calendar.dateInterval(of: component, for: p.date)?.start else { continue }
            groups[start, default: []].append(p.value)
        }
        return groups
            .map { TrendPoint(date: $0.key, value: $0.value.reduce(0, +) / Double($0.value.count)) }
            .sorted { $0.date < $1.date }
    }
}
