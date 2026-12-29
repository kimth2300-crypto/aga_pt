import FitCore
import Foundation
import SwiftData

enum AppContent {
    static let library: ContentLibrary = {
        do {
            return try ContentLibrary.bundled()
        } catch {
            fatalError("운동 콘텐츠를 불러오지 못했습니다: \(error)")
        }
    }()

    static let generator = RoutineGenerator(library: library)

    static func exercise(_ id: String) -> Exercise? { library.exercise(id: id) }

    static func food(_ id: String) -> FoodItem? { library.food(id: id) }
}

/// 운동 세션 생성·수정 규칙. 화면에서는 이것만 부른다.
@MainActor
enum WorkoutStore {
    static func allSessions(_ ctx: ModelContext) -> [WorkoutSession] {
        (try? ctx.fetch(FetchDescriptor<WorkoutSession>(sortBy: [SortDescriptor(\.dayKey)]))) ?? []
    }

    static func session(for day: DayKey, _ ctx: ModelContext) -> WorkoutSession? {
        let key = day.string
        var d = FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.dayKey == key })
        d.fetchLimit = 1
        return try? ctx.fetch(d).first
    }

    static func completedDays(_ ctx: ModelContext) -> Set<DayKey> {
        Set(allSessions(ctx).filter(\.countsAsWorkout).compactMap(\.day))
    }

    /// "오늘 운동함(기록 생략)" / "오늘 쉬었음" 표시. 같은 것을 다시 누르면 표시를 지운다.
    static func setDayStatus(_ s: WorkoutSession, _ status: DayStatus, _ ctx: ModelContext) {
        s.dayStatusRaw = (s.dayStatus == status ? DayStatus.none : status).rawValue
        s.userEdited = true
        try? ctx.save()
    }

    /// 루틴에 없는 운동을 오늘 기록에 추가한다 (집에서 한 철봉 풀업 등).
    /// 휴식일이어도 그날 세션을 만들어 붙인다 — 주간 세트 집계에 들어가게 하려고.
    @discardableResult
    static func addExtra(exerciseId: String, sets: Int, profile: UserProfile, day: DayKey = DayKey(Date()),
                         _ ctx: ModelContext) -> ExerciseLog? {
        guard let e = AppContent.exercise(exerciseId),
              let s = session(for: day, ctx) ?? ensureSession(for: day, profile: profile, ignoreRestDay: true, ctx)
        else { return nil }
        let log = ExerciseLog(
            exerciseId: e.id, slotId: extraSlotId, order: (s.exercises.map(\.order).max() ?? -1) + 1,
            repsMin: e.hold?.minSeconds ?? 1, repsMax: e.hold?.maxSeconds ?? 30, restSec: 90,
            targetRIR: 1, warmupSets: 0, perSide: e.perSide, isFallback: false
        )
        ctx.insert(log)
        log.session = s
        let weight = startingWeight(exerciseId: e.id, before: s.dayKey, ctx)
        for i in 0..<max(1, sets) {
            let set = SetLog(index: i, weightKg: weight)
            ctx.insert(set)
            set.exercise = log
        }
        s.userEdited = true
        try? ctx.save()
        return log
    }

    /// 루틴 밖에서 직접 추가한 운동의 슬롯 이름
    static let extraSlotId = "extra"

    /// 직접 추가한 운동 지우기 (세트를 체크하기 전에만)
    static func removeExtra(_ log: ExerciseLog, _ ctx: ModelContext) {
        guard log.slotId == extraSlotId else { return }
        log.session?.userEdited = true
        ctx.delete(log)
        try? ctx.save()
    }

    /// 마무리 스트레칭 체크
    static func setStretchDone(_ s: WorkoutSession, _ done: Bool, _ ctx: ModelContext) {
        s.stretchDone = done
        s.userEdited = true
        try? ctx.save()
    }

    /// 순서 계산에는 실제로 한 날만 쓴다 — 세트를 체크했거나 '운동함'으로 표시한 날.
    /// 열어보기만 한 날은 건너뛴 것으로 본다.
    static func history(before day: DayKey, _ ctx: ModelContext) -> [SessionRecord] {
        allSessions(ctx)
            .filter { $0.isStarted || $0.countsAsWorkout }
            .compactMap { s in s.day.map { SessionRecord(day: $0, split: s.split) } }
            .filter { $0.day < day }
    }

    static func assignment(for day: DayKey, profile: UserProfile, ignoreRestDay: Bool = false, _ ctx: ModelContext) -> DayAssignment {
        RotationService.assignment(
            for: day, restWeekdays: ignoreRestDay ? [] : Set(profile.restWeekdays), history: history(before: day, ctx)
        )
    }

    /// 오늘 세션이 없으면 만든다. 휴식일이면 nil.
    @discardableResult
    static func ensureSession(for day: DayKey, profile: UserProfile, ignoreRestDay: Bool = false, _ ctx: ModelContext) -> WorkoutSession? {
        if let s = session(for: day, ctx) { return s }
        guard case .train(let split, let k) = assignment(for: day, profile: profile, ignoreRestDay: ignoreRestDay, ctx) else {
            return nil
        }
        let plan = AppContent.generator.plan(split: split, rotationIndex: k, options: profile.generatorOptions)
        let s = WorkoutSession(
            dayKey: day.string, date: day.date(), split: split, rotationIndex: k,
            generatorVersion: plan.generatorVersion, cardioId: plan.cardioId
        )
        ctx.insert(s)
        fill(s, with: plan, ctx)
        try? ctx.save()
        return s
    }

    private static func fill(_ s: WorkoutSession, with plan: WorkoutPlan, _ ctx: ModelContext) {
        for p in plan.exercises {
            let log = ExerciseLog(planned: p)
            ctx.insert(log)
            log.session = s
            let weight = startingWeight(exerciseId: p.exerciseId, before: s.dayKey, ctx)
            for i in 0..<p.prescription.sets {
                let set = SetLog(index: i, weightKg: weight)
                ctx.insert(set)
                set.exercise = log
            }
        }
    }

    /// 오늘 세트에 미리 채울 무게: 점진적 과부하 제안(증량이면 올린 무게), 없으면 지난 최고 무게
    static func startingWeight(exerciseId: String, before dayKey: String, _ ctx: ModelContext) -> Double? {
        advice(exerciseId: exerciseId, before: dayKey, ctx).suggestedWeightKg
            ?? lastPerformance(exerciseId: exerciseId, before: dayKey, ctx)?.weightKg
    }

    /// 지난 기록으로 계산한 오늘 목표 (ACSM 2009 진행 모델 기반 더블 프로그레션)
    static func advice(exerciseId: String, before dayKey: String, _ ctx: ModelContext) -> ProgressionAdvice {
        guard let log = lastLog(exerciseId: exerciseId, before: dayKey, ctx) else { return .firstTime }
        return ProgressionAdvisor.advise(
            lastSets: log.sortedSets.map { SetResult(weightKg: $0.weightKg, reps: $0.reps, done: $0.isDone) },
            repsMax: log.repsMax, incrementKg: AppContent.exercise(exerciseId)?.loadIncrementKg
        )
    }

    /// 설정(장비·통증)을 바꾼 뒤, 아직 시작하지 않은 오늘 루틴을 다시 만든다. 맨몸·짧은 버전 선택은 그대로 둔다.
    static func regenerate(_ s: WorkoutSession, profile: UserProfile, _ ctx: ModelContext) {
        guard !s.isStarted else { return }
        s.userEdited = true
        rebuild(s, mode: s.mode, short: s.isShort, profile: profile, ctx)
    }

    /// "맨몸운동으로 대체" / "헬스장 루틴으로 되돌리기" — 그날 하루만 바꾼다. 세트를 체크하기 전에만.
    static func switchMode(_ s: WorkoutSession, to mode: WorkoutMode, profile: UserProfile, _ ctx: ModelContext) {
        guard !s.isStarted else { return }
        s.userEdited = true
        rebuild(s, mode: mode, short: s.isShort, profile: profile, ctx)
    }

    /// "짧은 버전" 켜고 끄기. 세트를 체크하기 전에만.
    static func setShort(_ s: WorkoutSession, _ short: Bool, profile: UserProfile, _ ctx: ModelContext) {
        guard !s.isStarted else { return }
        s.userEdited = true
        rebuild(s, mode: s.mode, short: short, profile: profile, ctx)
    }

    private static func rebuild(_ s: WorkoutSession, mode: WorkoutMode, short: Bool, profile: UserProfile, _ ctx: ModelContext) {
        guard !s.isStarted else { return }
        // 직접 추가한 운동은 루틴을 다시 만들어도 남긴다
        let extras = s.exercises.filter { $0.slotId == extraSlotId }
        for e in s.exercises where e.slotId != extraSlotId { ctx.delete(e) }
        s.exercises = extras
        let plan = AppContent.generator.plan(
            split: s.split, rotationIndex: s.rotationIndex, options: profile.generatorOptions, mode: mode, short: short
        )
        s.modeRaw = mode.rawValue
        s.isShort = short
        s.generatorVersion = plan.generatorVersion
        s.cardioId = plan.cardioId
        s.cardioDone = false
        fill(s, with: plan, ctx)
        try? ctx.save()
    }

    /// 버튼에 보여 줄 예상 시간(분): 근력 추정 + 유산소 프로토콜 길이
    static func estimatedMinutes(_ s: WorkoutSession, mode: WorkoutMode, short: Bool, profile: UserProfile) -> Int {
        let plan = AppContent.generator.plan(
            split: s.split, rotationIndex: s.rotationIndex, options: profile.generatorOptions, mode: mode, short: short
        )
        let cardio = plan.cardioId.flatMap(AppContent.library.cardio(id:))?.totalSeconds ?? 0
        return Int((Double(plan.estimatedStrengthSeconds + cardio) / 60).rounded())
    }

    /// 열어만 두고 시작하지 않은 날의 분할이 실제 기록 순서와 어긋났으면 바로잡는다.
    /// 예: 다른 기기에서 한 운동이 연동으로 뒤늦게 들어와 "마지막으로 한 분할"이 바뀐 경우.
    @discardableResult
    static func refreshIfStale(_ s: WorkoutSession, profile: UserProfile, _ ctx: ModelContext) -> Bool {
        guard !s.isStarted, let day = s.day,
              case .train(let split, let k) = assignment(for: day, profile: profile, ignoreRestDay: true, ctx),
              split != s.split || k != s.rotationIndex else { return false }
        s.splitRaw = split.rawValue
        s.rotationIndex = k
        rebuild(s, mode: s.mode, short: s.isShort, profile: profile, ctx)
        return true
    }

    /// "다른 운동으로 교체" — 같은 슬롯 셔플 주머니의 다음 후보
    static func swap(_ log: ExerciseLog, profile: UserProfile, _ ctx: ModelContext) {
        guard !log.isStarted, let s = log.session,
              let slot = AppContent.generator.template(for: s.split, mode: s.mode)?.slots.first(where: { $0.id == log.slotId })
        else { return }
        let n = AppContent.generator.candidates(split: s.split, slotId: slot.id, options: profile.generatorOptions, mode: s.mode).count
        guard n > 1 else { return }
        log.swapOffset = (log.swapOffset + 1) % n
        guard let pick = AppContent.generator.pick(
            split: s.split, slot: slot, rotationIndex: s.rotationIndex, offset: log.swapOffset, options: profile.generatorOptions,
            mode: s.mode
        ) else { return }
        s.userEdited = true
        log.exerciseId = pick.exercise.id
        log.perSide = pick.exercise.perSide
        log.isFallback = pick.isFallback
        let weight = startingWeight(exerciseId: pick.exercise.id, before: s.dayKey, ctx)
        for set in log.sets { set.weightKg = weight; set.reps = nil }
        try? ctx.save()
    }

    static func canSwap(_ log: ExerciseLog, profile: UserProfile) -> Bool {
        guard !log.isStarted, let s = log.session else { return false }
        return AppContent.generator.candidates(split: s.split, slotId: log.slotId, options: profile.generatorOptions, mode: s.mode).count > 1
    }

    /// 완료 상태를 다시 계산. 방금 완료됐으면 true.
    @discardableResult
    static func refreshCompletion(_ s: WorkoutSession, _ ctx: ModelContext) -> Bool {
        var justCompleted = false
        s.userEdited = true
        if s.isAllDone {
            if s.completedAt == nil {
                s.completedAt = Date()
                justCompleted = true
            }
        } else {
            s.completedAt = nil
        }
        try? ctx.save()
        return justCompleted
    }

    /// 제안 R1 — 첫 복합 운동 두 개에 1세트씩 추가
    static func addSetsToFirstCompounds(_ s: WorkoutSession, _ ctx: ModelContext) {
        let compounds = s.sortedExercises.filter { log in
            AppContent.generator.template(for: s.split, mode: s.mode)?.slots.first { $0.id == log.slotId }?.role == .compound
        }
        for log in compounds.prefix(2) {
            let set = SetLog(index: log.sets.count, weightKg: log.sortedSets.last?.weightKg)
            ctx.insert(set)
            set.exercise = log
        }
        s.completedAt = nil
        s.userEdited = true
        try? ctx.save()
    }

    struct Performance { let weightKg: Double?; let reps: Int?; let reachedTop: Bool }

    /// 같은 운동의 가장 최근 기록 (무게 미리 채우기·다음 목표 계산용)
    static func lastPerformance(exerciseId: String, before dayKey: String, _ ctx: ModelContext) -> Performance? {
        guard let log = lastLog(exerciseId: exerciseId, before: dayKey, ctx) else { return nil }
        let done = log.sortedSets.filter(\.isDone)
        let top = done.compactMap(\.weightKg).max()
        let reachedTop = !done.isEmpty && done.count == log.sets.count && done.allSatisfy { ($0.reps ?? 0) >= log.repsMax }
        return Performance(weightKg: top, reps: done.last?.reps, reachedTop: reachedTop)
    }

    /// 그 날 이전에 실제로 한(체크한 세트가 있는) 같은 운동의 가장 최근 기록
    static func lastLog(exerciseId: String, before dayKey: String, _ ctx: ModelContext) -> ExerciseLog? {
        let logs = (try? ctx.fetch(FetchDescriptor<ExerciseLog>(predicate: #Predicate { $0.exerciseId == exerciseId }))) ?? []
        return logs
            .filter { ($0.session?.dayKey ?? "") < dayKey && $0.isStarted }
            .max { ($0.session?.dayKey ?? "") < ($1.session?.dayKey ?? "") }
    }
}
