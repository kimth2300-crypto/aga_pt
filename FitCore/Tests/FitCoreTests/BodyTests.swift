import Foundation
import Testing
@testable import FitCore

@Suite struct BodyMetricsTests {
    @Test func bmiForUser() {
        let bmi = BodyMetrics.bmi(weightKg: 75, heightCm: 167)
        #expect(abs(bmi - 26.89) < 0.01)
        #expect(BodyMetrics.bmiClassKorea(bmi) == .obese1)
        #expect(BodyMetrics.bmiClassKorea(22.9) == .normal)
        #expect(BodyMetrics.bmiClassKorea(23) == .preobese)
        #expect(BodyMetrics.bmiClassKorea(25) == .obese1)
    }

    @Test func derivedValues() {
        let ffm = BodyMetrics.fatFreeMass(weightKg: 75, bodyFatMassKg: 15)
        #expect(ffm == 60)
        #expect(BodyMetrics.katchMcArdleBMR(fatFreeMassKg: 60) == 370 + 21.6 * 60)
        #expect(abs(BodyMetrics.ffmi(fatFreeMassKg: 60, heightCm: 167) - 21.51) < 0.01)
    }

    @Test func statusPrefersInBodyBMRAndComputesDeltas() {
        let a = BodyMeasurement(date: Fixtures.date("2026-09-01"), weightKg: 76, skeletalMuscleMassKg: 34, bodyFatPercent: 22)
        let b = BodyMeasurement(date: Fixtures.date("2026-09-14"), weightKg: 75, skeletalMuscleMassKg: 34.2, bodyFatMassKg: 15, bmrKcal: 1650)
        let s = BodyStatus(measurements: [b, a], heightCm: 167)!
        #expect(s.weightDelta == -1)
        #expect(abs(s.delta(\.skeletalMuscleMassKg)! - 0.2) < 1e-9)
        #expect(s.bmr!.kcal == 1650 && s.bmr!.isEstimate == false)
        #expect(s.fatFreeMassKg == 60)

        let onlyPercent = BodyStatus(measurements: [a], heightCm: 167)!
        #expect(onlyPercent.bmr!.isEstimate)
        #expect(abs(onlyPercent.fatFreeMassKg! - (76 - 76 * 0.22)) < 1e-9)
    }
}

@Suite struct TrendTests {
    func pts(_ values: [Double], everyDays: Int = 7) -> [TrendPoint] {
        values.enumerated().map { i, v in
            TrendPoint(date: Fixtures.date("2026-09-01").addingTimeInterval(Double(i * everyDays) * 86_400), value: v)
        }
    }

    @Test func linearSlope() {
        #expect(abs(TrendAnalyzer.slopePerWeek(pts([75, 74.5, 74, 73.5]))! - -0.5) < 1e-9)
    }

    @Test func tooFewOrTooShortIsNil() {
        #expect(TrendAnalyzer.slopePerWeek(pts([75, 74])) == nil)
        #expect(TrendAnalyzer.slopePerWeek(pts([75, 74, 73], everyDays: 3)) == nil)
    }

    @Test func weeklyBucketsAverage() {
        let mon = Fixtures.date("2026-09-14")
        let p = [TrendPoint(date: mon, value: 74), TrendPoint(date: mon.addingTimeInterval(3 * 86_400), value: 76),
                 TrendPoint(date: mon.addingTimeInterval(8 * 86_400), value: 70)]
        let b = TrendAnalyzer.buckets(p, period: .weekly)
        #expect(b.map(\.value) == [75, 70])
        #expect(b[0].date == mon)
    }
}

@Suite struct SuggestionTests {
    let now = Fixtures.date("2026-09-30")

    func m(_ day: String, _ w: Double, smm: Double? = nil, bf: Double? = nil, visceral: Int? = nil) -> BodyMeasurement {
        BodyMeasurement(date: Fixtures.date(day), weightKg: w, skeletalMuscleMassKg: smm, bodyFatPercent: bf, visceralFatLevel: visceral)
    }

    func ids(_ ms: [BodyMeasurement], a14: Double? = 1, a28: Double? = 1, streak: Int = 0) -> [String] {
        SuggestionEngine.suggestions(SuggestionInput(measurements: ms, adherence14d: a14, adherence28d: a28,
                                                     consecutiveTrainingDays: streak, now: now)).map(\.id)
    }

    @Test func healthyProgressHasNoSuggestions() {
        #expect(ids([m("2026-09-02", 75, smm: 34, bf: 20), m("2026-09-16", 74.6, smm: 34, bf: 19.6), m("2026-09-30", 74.2, smm: 34, bf: 19.2)]).isEmpty)
    }

    @Test func muscleLossRuleAndBoundary() {
        #expect(ids([m("2026-09-02", 75, smm: 34), m("2026-09-16", 75, smm: 33.5), m("2026-09-30", 75, smm: 32.8)]).contains("R1"))
        #expect(!ids([m("2026-09-02", 75, smm: 34), m("2026-09-16", 75, smm: 33.5), m("2026-09-30", 75, smm: 33.0)]).contains("R1"))
        // 기간이 21일 미만이면 판단하지 않는다
        #expect(!ids([m("2026-09-16", 75, smm: 34), m("2026-09-23", 75, smm: 33.5), m("2026-09-30", 75, smm: 32)]).contains("R1"))
    }

    @Test func fastLossRule() {
        #expect(ids([m("2026-09-09", 76), m("2026-09-16", 75), m("2026-09-23", 74), m("2026-09-30", 73)]).contains("R2"))
        #expect(!ids([m("2026-09-09", 75), m("2026-09-16", 74.7), m("2026-09-23", 74.4), m("2026-09-30", 74.1)]).contains("R2"))
    }

    @Test func plateauNeedsGoodAdherence() {
        let flat = [m("2026-09-01", 75, bf: 20), m("2026-09-15", 75, bf: 20.1), m("2026-09-30", 75, bf: 20)]
        #expect(ids(flat, a28: 0.9).contains("R3"))
        #expect(!ids(flat, a28: 0.5).contains("R3"))
    }

    @Test func adherenceVisceralAndRest() {
        #expect(ids([], a14: 0.5).contains("R4"))
        #expect(ids([m("2026-09-30", 75, visceral: 10)]).contains("R5"))
        #expect(!ids([m("2026-09-30", 75, visceral: 9)]).contains("R5"))
        #expect(ids([], streak: 7).contains("R6"))
        #expect(!ids([], streak: 6).contains("R6"))
    }
}

@Suite struct QuoteTests {
    func q(_ id: String) -> Quote {
        Quote(id: id, textKo: id, textOriginal: nil, author: nil, authorKo: nil, attribution: .anonymous,
              sourceName: nil, sourceUrl: nil, verifiedAt: nil)
    }

    @Test func noRepeatsWithinCycleAndDeterministic() {
        let quotes = (0..<30).map { q(String(format: "q%02d", $0)) }
        let start = DayKey(string: "2026-09-14")!
        let seen = (0..<30).map { QuoteProvider.quote(for: start.adding(days: $0), quotes: quotes)!.id }
        #expect(Set(seen).count == 30)
        #expect(QuoteProvider.quote(for: start, quotes: quotes) == QuoteProvider.quote(for: start, quotes: quotes.reversed()))
        #expect(QuoteProvider.quote(for: DayKey(string: "2025-01-01")!, quotes: quotes) != nil)
        #expect(QuoteProvider.quote(for: start, quotes: []) == nil)
    }
}
