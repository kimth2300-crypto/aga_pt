import FitCore
import Foundation

// 사용법:
//   swift run fitcore-preview [yyyy-MM-dd] [--days N] [--detail]
//   swift run fitcore-preview --exercise <id>
//   swift run fitcore-preview --validate [--draft]

let args = Array(CommandLine.arguments.dropFirst())

func value(_ flag: String) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

let lib: ContentLibrary
do {
    lib = try ContentLibrary.bundled()
} catch {
    print("콘텐츠를 불러오지 못했습니다: \(error)")
    exit(1)
}

func reps(_ p: Prescription, _ e: Exercise) -> String {
    let sets = p.warmupSets > 0 ? "워밍업 \(p.warmupSets)세트 + \(p.sets)세트" : "\(p.sets)세트"
    let amount = e.hold.map { "\($0.minSeconds)–\($0.maxSeconds)초" } ?? "\(p.repsMin)–\(p.repsMax)회"
    return "\(sets) × \(amount)\(e.perSide ? " (한쪽씩)" : "") · 휴식 \(p.restSec)초 · 여유 \(p.targetRIR)회"
}

func printExercise(_ e: Exercise, indent: String = "") {
    let i = indent
    print("\(i)■ \(e.nameKo) (\(e.nameEn))")
    print("\(i)  주동근: \(e.primaryMuscles.map(\.ko).joined(separator: ", "))"
        + (e.secondaryMuscles.isEmpty ? "" : " / 보조: \(e.secondaryMuscles.map(\.ko).joined(separator: ", "))"))
    print("\(i)  느낌: \(e.feelItKo)")
    if !e.setupKo.isEmpty { print("\(i)  준비:"); e.setupKo.forEach { print("\(i)    - \($0)") } }
    print("\(i)  동작:")
    for (n, s) in e.stepsKo.enumerated() { print("\(i)    \(n + 1). \(s)") }
    print("\(i)  손: \(e.grip.typeKo) · 너비 \(e.grip.widthKo)")
    print("\(i)      엄지 — \(e.grip.thumbKo)")
    print("\(i)      손목 — \(e.grip.wristKo)")
    print("\(i)      손가락 — \(e.grip.fingersKo)")
    print("\(i)  호흡: \(e.breathingKo)")
    print("\(i)  흔한 실수: \(e.mistakesKo.joined(separator: " / "))")
    if !e.safetyKo.isEmpty { print("\(i)  안전: \(e.safetyKo.joined(separator: " / "))") }
    for m in e.media { print("\(i)  ▶ \(m.title): \(m.resolvedURL?.absoluteString ?? "-")") }
    print("\(i)  출처: \(e.sources.map(\.name).joined(separator: "; "))")
}

if args.contains("--validate") {
    let issues = ContentValidator.validate(lib, requireVerified: !args.contains("--draft"))
    if issues.isEmpty {
        print("✅ 콘텐츠 검사 통과 — 운동 \(lib.exercises.count)개, 유산소 \(lib.cardio.count)개, 명언 \(lib.quotes.count)개")
        exit(0)
    }
    issues.forEach { print("❌ \($0)") }
    print("문제 \(issues.count)건")
    exit(1)
}

if let id = value("--exercise") {
    guard let e = lib.exercise(id: id) else { print("운동 \(id) 없음"); exit(1) }
    printExercise(e)
    exit(0)
}

let start = args.compactMap { DayKey(string: $0) }.first ?? DayKey(Date())
let days = Int(value("--days") ?? "") ?? 1
let detail = args.contains("--detail")
let generator = RoutineGenerator(library: lib)

for (day, assignment) in RotationService.projectedSchedule(from: start, days: days, restWeekdays: [1], history: []) {
    let header = "\(day) (\(day.weekdayNameKo()))"
    let quote = QuoteProvider.quote(for: day, quotes: lib.quotes)
    switch assignment {
    case .rest:
        print("━━━ \(header) · 휴식일 ━━━")
        print("  가벼운 걷기·스트레칭만. 근육은 쉬는 동안 회복합니다.")
    case .train(let split, let k):
        let plan = generator.plan(split: split, rotationIndex: k)
        print("━━━ \(header) · \(split.nameKo) · \(k + 1)회차 ━━━")
        print("  [근력 · 약 \(Int((Double(plan.estimatedStrengthSeconds) / 60).rounded()))분]")
        for (n, item) in plan.exercises.enumerated() {
            guard let e = lib.exercise(id: item.exerciseId) else { continue }
            print("   \(n + 1). \(e.nameKo) (\(e.nameEn))\(item.isFallback ? " [대체]" : "")")
            print("      \(reps(item.prescription, e))")
            if detail { printExercise(e, indent: "      ") }
        }
        if let id = plan.cardioId, let c = lib.cardio(id: id) {
            print("  [유산소 · \(c.totalSeconds / 60)분] \(c.nameKo)")
            for s in c.steps {
                print("      - \(s.labelKo) \(s.seconds)초\(s.repeats > 1 ? " × \(s.repeats)" : "") · \(s.intensityKo)")
            }
        }
    }
    if let q = quote { print("  💬 \"\(q.textKo)\" — \(q.bylineKo)") }
    print("")
}
