import Foundation

public enum QuoteProvider {
    static let epoch = DayKey(year: 2026, month: 1, day: 1)

    /// 고정된 셔플 순서를 하루에 하나씩 넘긴다 → 목록을 다 돌기 전에는 반복되지 않는다.
    public static func quote(for day: DayKey, quotes: [Quote], calendar: Calendar = .fitCore) -> Quote? {
        guard !quotes.isEmpty else { return nil }
        let ordered = quotes.sorted { $0.id < $1.id }
        let order = SeededRandom.shuffled(Array(ordered.indices), seed: SeededRandom.fnv1a64("quotes|\(ordered.count)"))
        let n = order.count
        let i = ((epoch.days(to: day, calendar: calendar) % n) + n) % n
        return ordered[order[i]]
    }
}
