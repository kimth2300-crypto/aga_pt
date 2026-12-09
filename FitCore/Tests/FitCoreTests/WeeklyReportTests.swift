import Foundation
import Testing
@testable import FitCore

@Suite struct WeeklyReportTests {
    let chest = Muscle(ko: "대흉근", en: "Pectoralis major")
    let lats = Muscle(ko: "광배근·능형근·중부 승모근", en: "Lats")
    let rear = Muscle(ko: "후면 삼각근", en: "Rear delts")

    @Test func everyBundledPrimaryMuscleHasAGroup() throws {
        let lib = try ContentLibrary.bundled()
        let missing = Set(lib.exercises.flatMap(\.primaryMuscles).map(\.ko)).filter { MuscleGroup.group(for: $0) == nil }
        #expect(missing.isEmpty, "묶음이 없는 주동근: \(missing)")
        #expect(MuscleGroup.group(for: "후면 삼각근") == .rearDelts)
        #expect(MuscleGroup.group(for: "전면·측면 삼각근") == .shoulders)
    }

    @Test func setsCountOncePerGroupPerSet() {
        // 광배근·능형근·중부 승모근은 모두 '등' → 세트당 1번만
        let v = WeeklyVolume.sets([([chest], 3), ([lats], 3), ([lats, rear], 2), ([chest], 0)])
        #expect(v == [.chest: 3, .back: 5, .rearDelts: 2])
        #expect(VolumeBand(sets: 4) == .under5)
        #expect(VolumeBand(sets: 9) == .from5to9)
        #expect(VolumeBand(sets: 10) == .tenPlus)
    }

    @Test func reportSummarisesWeek() {
        let mon = DayKey(string: "2026-09-14")!
        #expect(WeeklyReport.weekStart(containing: DayKey(string: "2026-09-20")!) == mon) // 일요일 → 그 주 월요일
        let bench = ExerciseWeek(exerciseId: "bench", primaryMuscles: [chest], doneSets: 3, volumeKg: 1200, topWeightKg: 42.5, previousTopKg: 40)
        let bench2 = ExerciseWeek(exerciseId: "bench", primaryMuscles: [chest], doneSets: 3, volumeKg: 1275, topWeightKg: 45, previousTopKg: 42.5)
        let row = ExerciseWeek(exerciseId: "row", primaryMuscles: [lats], doneSets: 2, volumeKg: 500, topWeightKg: 25, previousTopKg: 27.5)
        let lastWeek = ExerciseWeek(exerciseId: "old", primaryMuscles: [chest], doneSets: 9, volumeKg: 9, topWeightKg: 9, previousTopKg: 1)
        let measurements = [
            BodyMeasurement(date: Fixtures.date("2026-09-01"), weightKg: 76),
            BodyMeasurement(date: Fixtures.date("2026-09-15"), weightKg: 75),
            BodyMeasurement(date: Fixtures.date("2026-09-30"), weightKg: 70), // 다음 주 → 제외
        ]
        let r = WeeklyReport(
            weekStart: mon,
            sessions: [
                SessionWeek(day: mon, completed: true, exercises: [bench, row]),
                SessionWeek(day: mon.adding(days: 3), completed: false, exercises: [bench2]),
                SessionWeek(day: mon.adding(days: -2), completed: true, exercises: [lastWeek]),
            ],
            plannedWorkouts: 6, measurements: measurements,
            dietDays: [Nutrients(kcal: 2000, proteinG: 150, fatG: 60, carbsG: 200), Nutrients(kcal: 1800, proteinG: 130, fatG: 50, carbsG: 180)]
        )
        #expect(r.completedWorkouts == 1 && r.plannedWorkouts == 6)
        #expect(r.doneSets == 8)
        #expect(r.volumeKg == 2975)
        #expect(r.muscleSets == [.chest: 6, .back: 2])
        // 벤치: 주 최고 45 vs 주 시작 전 40 / 로우: 25 vs 27.5
        #expect(r.strength == [StrengthChange(exerciseId: "bench", fromKg: 40, toKg: 45), StrengthChange(exerciseId: "row", fromKg: 27.5, toKg: 25)])
        #expect(r.increased.count == 1 && r.decreased.count == 1)
        // 76 → 75kg, 14일 → 주당 -0.658%
        let w = r.weightChange!
        #expect(w.days == 14 && abs(w.percentPerWeek - (-1.0 / 76 * 100 / 2)) < 1e-9)
        #expect(w.pace == .onTarget)
        #expect(r.diet == DietWeek(loggedDays: 2, avgKcal: 1900, avgProteinG: 140))
    }

    @Test func weightPaceBoundaries() {
        func pace(_ p: Double) -> WeightChange.Pace { WeightChange(fromKg: 75, toKg: 75, days: 7, percentPerWeek: p).pace }
        #expect(pace(-1.2) == .tooFast)
        #expect(pace(-1.0) == .onTarget)
        #expect(pace(-0.5) == .onTarget)
        #expect(pace(-0.2) == .slow)
        #expect(pace(0.3) == .gaining)
    }

    @Test func weightChangeNeedsSevenDays() {
        let mon = DayKey(string: "2026-09-14")!
        let m = [BodyMeasurement(date: Fixtures.date("2026-09-14"), weightKg: 75), BodyMeasurement(date: Fixtures.date("2026-09-17"), weightKg: 74)]
        let r = WeeklyReport(weekStart: mon, sessions: [], plannedWorkouts: 6, measurements: m, dietDays: [])
        #expect(r.weightChange == nil && r.diet == nil && r.doneSets == 0)
    }
}
