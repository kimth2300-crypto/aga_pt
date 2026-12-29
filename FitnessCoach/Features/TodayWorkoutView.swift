import FitCore
import SwiftData
import SwiftUI

struct TodayWorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(RestTimer.self) private var restTimer
    @Bindable var profile: UserProfile
    @Query(sort: \WorkoutSession.dayKey) private var sessions: [WorkoutSession]
    @State private var celebrate = false
    @State private var addingExercise = false

    private var today: DayKey { DayKey(Date()) }
    private var session: WorkoutSession? { sessions.first { $0.dayKey == today.string } }

    var body: some View {
        NavigationStack {
            Group {
                if let s = session {
                    SessionView(session: s, profile: profile, onChange: { changed(s) })
                        .onAppear {
                            WorkoutStore.refreshIfStale(s, profile: profile, context)
                            // 화면 점검용: --workout-mode home / --workout-short 1 (시작 전인 오늘 루틴에만 적용)
                            if LaunchOption.value("--workout-mode") == "home", s.mode != .home {
                                WorkoutStore.switchMode(s, to: .home, profile: profile, context)
                            }
                            if LaunchOption.value("--workout-short") == "1", !s.isShort {
                                WorkoutStore.setShort(s, true, profile: profile, context)
                            }
                        }
                } else if case .rest = WorkoutStore.assignment(for: today, profile: profile, context) {
                    restDay
                } else {
                    ProgressView().onAppear { WorkoutStore.ensureSession(for: today, profile: profile, context) }
                }
            }
            .appScreen()
            .navigationTitle("오늘 운동")
            .onAppear {
                // 화면 점검용: --rest-timer 90 으로 실행하면 휴식 타이머가 바로 돌아간다
                if let s = LaunchOption.value("--rest-timer").flatMap(Int.init), !restTimer.isRunning(at: Date()) {
                    restTimer.start(seconds: s, label: "화면 점검")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if session != nil { RestTimerBanner() }
            }
            .sheet(isPresented: $addingExercise) { AddExerciseSheet(profile: profile) }
            .alert("오늘 운동 완료! 🎉", isPresented: $celebrate) {
                Button("좋아요") {}
            } message: {
                Text("오늘 재알림은 모두 취소했습니다. 단백질 챙기고 푹 쉬세요.")
            }
        }
    }

    private var restDay: some View {
        ContentUnavailableView {
            Label("오늘은 휴식일", systemImage: "bed.double.fill")
        } description: {
            Text("근육은 쉬는 동안 회복합니다. 가벼운 걷기와 스트레칭만 하세요.")
        } actions: {
            VStack(spacing: 8) {
                Button("그래도 오늘 운동하기") {
                    WorkoutStore.ensureSession(for: today, profile: profile, ignoreRestDay: true, context)
                }
                .buttonStyle(.bordered)
                Button("오늘 한 운동 기록하기", systemImage: "plus.circle") { addingExercise = true }
                    .buttonStyle(.borderless)
                Text("집에서 한 철봉 풀업처럼 루틴 밖 운동도 기록할 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func changed(_ s: WorkoutSession) {
        if WorkoutStore.refreshCompletion(s, context) {
            restTimer.cancel()
            celebrate = true
            Task { await SyncService.shared.sync(context, manual: true) } // 끝낸 운동을 바로 다른 기기로
        }
        NotificationScheduler.refresh(profile: profile, context)
    }
}

// MARK: - 세션

struct SessionView: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: WorkoutSession
    @Bindable var profile: UserProfile
    let onChange: () -> Void
    @Environment(\.wideLayout) private var wide

    var body: some View {
        if wide {
        // 맥·아이패드: 넓은 화면을 쓰도록 운동 카드를 두 줄(2열)로 배치한다
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SessionHeader(session: session).heroCard()
                DayOptionsCard(session: session, profile: profile).cardStyle()
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 16, alignment: .top), GridItem(.flexible(), spacing: 16, alignment: .top)],
                    alignment: .leading, spacing: 16
                ) {
                    ForEach(session.sortedExercises) { log in
                        VStack(alignment: .leading, spacing: 8) {
                            ExerciseHeader(log: log, profile: profile)
                            if let fig = ExerciseFigures.figure(for: log.exerciseId) {
                                ExerciseFigureStrip(figure: fig)
                            }
                            Divider()
                            ExerciseSets(log: log, onChange: onChange)
                        }
                        .cardStyle()
                    }
                }
                if let id = session.cardioId, let c = AppContent.library.cardio(id: id) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("유산소 · \(c.totalSeconds / 60)분 — \(c.nameKo)").font(.headline)
                        CardioContent(session: session, cardio: c, onChange: onChange)
                    }
                    .cardStyle()
                }
                AddExerciseButton(profile: profile).cardStyle()
                StretchCard(session: session, profile: profile).cardStyle()
                DayLogCard(session: session).cardStyle()
                if !session.isStarted {
                    VStack(alignment: .leading, spacing: 4) {
                        Button("현재 설정(장비·통증)으로 루틴 다시 만들기") {
                            WorkoutStore.regenerate(session, profile: profile, context)
                        }
                        Text("아직 한 세트도 체크하지 않았을 때만 다시 만들 수 있습니다.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
            .frame(maxWidth: 1180)
            .frame(maxWidth: .infinity)
        }
        } else {
        List {
            Section { SessionHeader(session: session) }
            Section { DayOptionsCard(session: session, profile: profile) }
            ForEach(session.sortedExercises) { log in
                Section {
                    if let fig = ExerciseFigures.figure(for: log.exerciseId) {
                        ExerciseFigureStrip(figure: fig, frameHeight: 90)
                    }
                    ExerciseSets(log: log, onChange: onChange)
                } header: {
                    ExerciseHeader(log: log, profile: profile)
                }
            }
            if let id = session.cardioId, let c = AppContent.library.cardio(id: id) {
                Section {
                    CardioContent(session: session, cardio: c, onChange: onChange)
                } header: {
                    Text("유산소 · \(c.totalSeconds / 60)분 — \(c.nameKo)").textCase(nil)
                }
            }
            Section { AddExerciseButton(profile: profile) }
            Section { StretchCard(session: session, profile: profile) }
            Section { DayLogCard(session: session) }
            if !session.isStarted {
                Section {
                    Button("현재 설정(장비·통증)으로 루틴 다시 만들기") {
                        WorkoutStore.regenerate(session, profile: profile, context)
                    }
                } footer: {
                    Text("아직 한 세트도 체크하지 않았을 때만 다시 만들 수 있습니다.")
                }
            }
        }
        }
    }
}

private extension View {
    /// 맥 2열 배치용 카드 모양
    func cardStyle() -> some View {
        pastelCard(padding: 16)
    }
}

struct SessionHeader: View {
    let session: WorkoutSession

    private var estimateMinutes: Int {
        let t = AppContent.generator.timing(session.mode)
        let secs = session.exercises.reduce(0) { total, e in
            let work = t.workSecondsPerSet * (e.perSide ? 2 : 1)
            return total + e.sets.count * (work + e.restSec) + t.transitionSeconds + e.warmupSets * t.warmupSetSeconds
        }
        return Int((Double(secs) / 60).rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(session.split.nameKo).font(.title2.bold())
                if session.mode == .home { DayBadge(text: "맨몸운동", systemImage: "house.fill", color: .mint) }
                if session.isShort { DayBadge(text: "짧은 버전", systemImage: "timer", color: .orange) }
            }
            Text("\(session.rotationIndex + 1)회차 · 근력 약 \(estimateMinutes)분 + 유산소 · \(session.doneItems)/\(session.totalItems) 체크")
                .foregroundStyle(.secondary)
            ProgressView(value: session.progress)
            DisclosureGroup("오늘 루틴의 원칙") {
                Text(AppContent.generator.timing(session.mode).prescriptionNoteKo).font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
                Text(AppContent.generator.timing(session.mode).timingNoteKo).font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.subheadline)
        }
    }
}

struct DayBadge: View {
    let text: String
    let systemImage: String
    let color: Color

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.bold())
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.35), in: Capsule())
    }
}

/// 오늘만 바꾸기: 맨몸운동으로 대체 ↔ 헬스장 루틴 · 짧은 버전 ↔ 전체 버전
struct DayOptionsCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: WorkoutSession
    @Bindable var profile: UserProfile

    private var locked: Bool { session.isStarted }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("오늘 상황에 맞추기").font(.headline)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { buttons }
                VStack(alignment: .leading, spacing: 8) { buttons }
            }
            .buttonStyle(.bordered)
            .disabled(locked)
            if session.mode == .home, session.split == .pull {
                Text("철봉·밴드 없이는 등을 당기는 저항 운동을 할 수 없어, 오늘은 등·어깨 안정화와 코어 운동으로 대신합니다. 헬스장 당기기 운동을 완전히 대신하지는 못해요.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if session.mode == .home {
                Text("의자는 바퀴가 없고 접히지 않는 튼튼한 것을 쓰세요. 맨몸 서킷은 고혈압·심장질환이 있으면 버티기 동작을 움직이는 동작으로 바꾸라고 원 논문이 안내합니다(유산소 설명 참고).")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(locked ? "세트를 체크한 뒤에는 바꿀 수 없어요 (오늘 기록을 지키기 위해)." : "오늘 하루만 바뀌고, 내일부터는 원래 순서대로 이어집니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var buttons: some View {
        if session.mode == .gym {
            Button("맨몸운동으로 대체", systemImage: "figure.cross.training") {
                withAnimation { WorkoutStore.switchMode(session, to: .home, profile: profile, context) }
            }
        } else {
            Button("헬스장 루틴으로 되돌리기", systemImage: "dumbbell.fill") {
                withAnimation { WorkoutStore.switchMode(session, to: .gym, profile: profile, context) }
            }
        }
        if session.isShort {
            Button("전체 버전으로 (약 \(WorkoutStore.estimatedMinutes(session, mode: session.mode, short: false, profile: profile))분)",
                   systemImage: "list.bullet") {
                withAnimation { WorkoutStore.setShort(session, false, profile: profile, context) }
            }
        } else {
            Button("짧은 버전 (약 \(WorkoutStore.estimatedMinutes(session, mode: session.mode, short: true, profile: profile))분)",
                   systemImage: "timer") {
                withAnimation { WorkoutStore.setShort(session, true, profile: profile, context) }
            }
        }
    }
}

// MARK: - 운동 한 개

struct ExerciseHeader: View {
    @Environment(\.modelContext) private var context
    @Bindable var log: ExerciseLog
    @Bindable var profile: UserProfile

    var body: some View {
        let e = AppContent.exercise(log.exerciseId)
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                if let e {
                    NavigationLink {
                        ExerciseDetailView(exercise: e)
                    } label: {
                        HStack(spacing: 4) {
                            Text(e.nameKo).font(.headline).foregroundStyle(.primary)
                            Image(systemName: "info.circle").foregroundStyle(.tint)
                        }
                    }
                    // 맥에서는 헤더 속 링크가 회색 버튼으로 그려진다 → 제목처럼 보이게
                    .buttonStyle(.plain)
                    .help("자세 설명·영상 보기")
                }
                Spacer()
                if WorkoutStore.canSwap(log, profile: profile) {
                    Button("교체", systemImage: "arrow.triangle.2.circlepath") {
                        WorkoutStore.swap(log, profile: profile, context)
                    }
                    .labelStyle(.iconOnly)
                    .help("같은 부위의 다른 운동으로 교체")
                }
                if log.slotId == WorkoutStore.extraSlotId, !log.isStarted {
                    Button("지우기", systemImage: "trash") { WorkoutStore.removeExtra(log, context) }
                        .labelStyle(.iconOnly)
                        .help("직접 추가한 운동 지우기")
                }
                if log.isDone { Image(systemName: "checkmark.seal.fill").foregroundStyle(.green) }
            }
            Text(prescription(e)).font(.caption).foregroundStyle(.secondary).textCase(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func prescription(_ e: Exercise?) -> String {
        let guide = e.map { EffortGuide.of($0, targetRIR: log.targetRIR) }
        let amount: String
        switch guide {
        case .holdUntilForm:
            amount = e?.hold.map { "\($0.minSeconds)–\($0.maxSeconds)초" } ?? "버티기"
        case .toFailure:
            amount = "가능한 만큼"
        default:
            amount = "\(log.repsMin)–\(log.repsMax)회"
        }
        // 횟수 칸에 이미 '가능한 만큼'이라고 적히므로 중복 설명은 빼고, 여유를 남기는 경우만 덧붙인다
        let effort: String
        switch guide {
        case .leaveReps(let n): effort = " · 마지막에 \(n)회 여유"
        case .toFailure: effort = " · 자세가 무너지기 직전까지"
        default: effort = ""
        }
        return "\(log.sets.count)세트 × \(amount)\(log.perSide ? " (한쪽씩)" : "") · 휴식 \(log.restSec)초\(effort)"
            + (log.isFallback ? " · 장비 대체 운동" : "")
            + (log.slotId == WorkoutStore.extraSlotId ? " · 직접 추가" : "")
    }
}

struct ExerciseSets: View {
    @Environment(\.modelContext) private var context
    @Environment(RestTimer.self) private var restTimer
    @Bindable var log: ExerciseLog
    let onChange: () -> Void

    var body: some View {
        let e = AppContent.exercise(log.exerciseId)
        if log.warmupSets > 0 {
            Label("먼저 가벼운 무게로 워밍업 \(log.warmupSets)세트", systemImage: "thermometer.low")
                .font(.footnote).foregroundStyle(.secondary)
        }
        if e?.hold == nil, let dayKey = log.session?.dayKey {
            ProgressionBadge(advice: WorkoutStore.advice(exerciseId: log.exerciseId, before: dayKey, context), log: log)
        }
        ForEach(log.sortedSets) { set in
            SetRow(set: set, index: set.index + 1, isHold: e?.hold != nil, bodyweight: e?.isBodyweightOnly == true) { toggled(set, e) }
        }
    }

    private func toggled(_ set: SetLog, _ e: Exercise?) {
        set.isDone.toggle()
        set.doneAt = set.isDone ? Date() : nil
        if set.isDone, let s = log.session, !s.isAllDone {
            restTimer.start(seconds: log.restSec, label: e?.nameKo ?? "")
        }
        onChange()
    }
}

/// 점진적 과부하 — 지난 기록으로 계산한 오늘 목표 (ACSM 2009 진행 모델 기반 더블 프로그레션)
struct ProgressionBadge: View {
    let advice: ProgressionAdvice
    let log: ExerciseLog

    var body: some View {
        let c = content
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: c.icon).font(.title3).foregroundStyle(c.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.title).font(.subheadline.weight(.semibold))
                Text(c.detail).font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(c.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .help(ProgressionAdvisor.sourceKo)
        .accessibilityElement(children: .combine)
    }

    private var content: (icon: String, color: Color, title: String, detail: String) {
        switch advice {
        case .firstTime:
            if let e = AppContent.exercise(log.exerciseId) {
                switch EffortGuide.of(e, targetRIR: log.targetRIR) {
                case .toFailure:
                    return ("flag.fill", Theme.lavender, "첫 기록 · 더 못 할 때까지",
                            "무게를 올릴 수 없는 운동이라 횟수를 정해 두지 않습니다. 자세가 무너지기 직전까지 하고 그 횟수를 적으세요.")
                case .holdUntilForm:
                    return ("flag.fill", Theme.lavender, "첫 기록",
                            "자세가 무너지기 시작하면 멈추고 버틴 시간을 적으세요.")
                case .leaveReps(let n):
                    return ("flag.fill", Theme.lavender, "첫 기록",
                            "마지막 세트에 \(n)회 정도 여유가 남는 무게로 시작하세요. 다음부터 목표를 계산해 드려요.")
                }
            }
            return ("flag.fill", Theme.lavender, "첫 기록",
                    "마지막 세트에 \(log.targetRIR)회 정도 여유가 남는 무게로 시작하세요. 다음부터 목표를 계산해 드려요.")
        case .increase(let from, let to, let p):
            let over = ProgressionAdvisor.exceedsACSM(p) ? " 이 운동은 한 단계 증량 폭이 권장 범위(2–10%)보다 큽니다." : ""
            return ("arrow.up.circle.fill", .green,
                    "오늘 \(Fmt.kg(to))kg 도전 · +\(Fmt.kg(to - from))kg (+\(Fmt.num(p, 0))%)",
                    "지난번 \(Fmt.kg(from))kg로 모든 세트 \(log.repsMax)회 이상 → 한 단계 올려요." + over)
        case .addReps(let w, let lowest, let target):
            let head = w.map { "\(Fmt.kg($0))kg 유지" } ?? "같은 방법으로"
            return ("arrow.right.circle.fill", .blue, "\(head) · 모든 세트 \(target)회 목표",
                    "지난번 가장 적게 한 세트 \(lowest)회. 모든 세트가 \(target)회에 닿으면 다음에 무게를 올려요.")
        case .rangeCompleted(let reps):
            if AppContent.exercise(log.exerciseId).map({ EffortGuide.of($0, targetRIR: log.targetRIR) }) == .toFailure {
                return ("arrow.up.circle.fill", .green, "지난번 \(reps)회 · 오늘은 한 개라도 더",
                        "무게를 올릴 수 없으니 횟수로 늘립니다. 더 못 할 때까지 하고 나온 횟수를 적으세요.")
            }
            return ("checkmark.circle.fill", .green, "지난번 모든 세트 \(reps)회 달성",
                    "올릴 무게가 없는 운동이에요. 같은 반복 수를 자세가 무너지지 않게 유지하세요.")
        }
    }
}

struct SetRow: View {
    @Bindable var set: SetLog
    let index: Int
    let isHold: Bool
    /// 맨몸 운동은 무게 칸 없이 횟수(초)만
    var bodyweight = false
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text("\(index)세트").font(.subheadline.monospacedDigit()).frame(width: 44, alignment: .leading)
            if bodyweight {
                Text("맨몸").font(.caption).foregroundStyle(.secondary).frame(width: 70 + 10 + 18, alignment: .leading)
            } else {
                TextField("무게", value: $set.weightKg, format: .number)
                    .decimalKeyboard()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                Text("kg").font(.caption).foregroundStyle(.secondary)
            }
            TextField(isHold ? "시간" : "횟수", value: $set.reps, format: .number)
                .numberKeyboard()
                .textFieldStyle(.roundedBorder)
                .frame(width: 60)
            Text(isHold ? "초" : "회").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(action: onToggle) {
                Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(set.isDone ? .green : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(set.isDone ? "완료 취소" : "세트 완료")
        }
        // 무게·횟수를 직접 고치면 체크 전이라도 다른 기기로 전달되게
        .onChange(of: set.weightKg) { set.exercise?.session?.userEdited = true }
        .onChange(of: set.reps) { set.exercise?.session?.userEdited = true }
    }
}

// MARK: - 유산소

struct CardioContent: View {
    @Bindable var session: WorkoutSession
    let cardio: CardioProtocol
    let onChange: () -> Void

    var body: some View {
        ForEach(Array(cardio.steps.enumerated()), id: \.offset) { _, s in
            HStack {
                Text(s.labelKo)
                Spacer()
                Text("\(s.seconds >= 60 ? "\(s.seconds / 60)분\(s.seconds % 60 > 0 ? " \(s.seconds % 60)초" : "")" : "\(s.seconds)초")\(s.repeats > 1 ? " × \(s.repeats)" : "") · \(s.intensityKo)")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
        DisclosureGroup("하는 방법·강도·근거") {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(cardio.howToKo, id: \.self) { Text("• \($0)").font(.footnote) }
                Text(cardio.intensityGuideKo).font(.footnote)
                ForEach(cardio.cautionKo, id: \.self) { Text("⚠️ \($0)").font(.footnote) }
                if let a = cardio.adaptationNoteKo { Text(a).font(.footnote).foregroundStyle(.secondary) }
                ForEach(cardio.sources, id: \.name) { src in
                    if let u = src.url.flatMap(URL.init(string:)) {
                        Link(src.name, destination: u).font(.caption)
                    } else {
                        Text(src.name).font(.caption)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        Toggle("유산소 완료", isOn: Binding(
            get: { session.cardioDone },
            set: { session.cardioDone = $0; onChange() }
        ))
    }
}

/// 화면 하단의 큰 휴식 타이머. 세트를 체크하면 처방된 휴식 시간으로 자동 시작하고, 직접 시작할 수도 있다.
struct RestTimerBanner: View {
    @Environment(RestTimer.self) private var restTimer
    @Environment(\.wideLayout) private var wide
    private static let presets = [60, 90, 120]

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let now = ctx.date
            Group {
                if restTimer.isRunning(at: now), let end = restTimer.endDate {
                    running(now: now, end: end)
                } else if restTimer.justFinished(at: now) {
                    finished
                } else {
                    idle
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .frame(maxWidth: 1148)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.accentSoft.opacity(0.35)))
            .shadow(color: Theme.shadow, radius: 16, y: 5)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func running(now: Date, end: Date) -> some View {
        let tint: Color = end.timeIntervalSince(now) <= 10 ? .orange : .accentColor
        let clock = Text(timerInterval: now...end, countsDown: true)
            .font(.system(size: 56, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(tint)
        let title = VStack(alignment: .leading, spacing: 3) {
            Label("휴식 중", systemImage: "timer").font(.headline).foregroundStyle(tint)
            Text(restTimer.label.isEmpty ? "직접 시작한 휴식" : "다음 세트: \(restTimer.label)")
                .font(.subheadline).lineLimit(1)
            #if os(macOS)
            Text("끝나면 소리로 알려 드려요").font(.caption).foregroundStyle(.secondary)
            #else
            Text("끝나면 알림으로 알려 드려요").font(.caption).foregroundStyle(.secondary)
            #endif
        }
        let buttons = HStack(spacing: 8) {
            Button("−15초") { restTimer.adjust(by: -15) }
            Button("+15초") { restTimer.adjust(by: 15) }
            Button("건너뛰기") { restTimer.cancel() }.buttonStyle(.borderedProminent)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        if wide {
            HStack(spacing: 24) {
                title.frame(minWidth: 180, alignment: .leading)
                VStack(spacing: 6) {
                    clock
                    ProgressView(value: restTimer.remainingFraction(at: now)).tint(tint)
                }
                .frame(maxWidth: .infinity)
                buttons
            }
        } else {
            VStack(spacing: 8) {
                HStack { title; Spacer(); clock }
                ProgressView(value: restTimer.remainingFraction(at: now)).tint(tint)
                buttons
            }
        }
    }

    private var finished: some View {
        HStack(spacing: 14) {
            Image(systemName: "bell.badge.fill").font(.largeTitle).foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 2) {
                Text("휴식 끝! 다음 세트를 시작하세요").font(.title2.bold())
                if !restTimer.label.isEmpty { Text(restTimer.label).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("닫기") { restTimer.cancel() }.buttonStyle(.bordered).controlSize(.large)
        }
    }

    private var idle: some View {
        HStack(spacing: 12) {
            Label("휴식 타이머", systemImage: "timer").font(.headline)
            if wide {
                Text("세트를 체크하면 처방된 휴식 시간으로 자동 시작돼요").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            ForEach(Self.presets, id: \.self) { s in
                Button("\(s)초") { restTimer.start(seconds: s, label: "") }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
    }
}

// MARK: - 마무리 스트레칭

/// 운동 뒤 정적 스트레칭 (ACE 동작 · ACSM 권고 주 2–3일, 15–30초 × 2–4회)
struct StretchCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: WorkoutSession
    @Bindable var profile: UserProfile

    private var routine: [Stretch] {
        AppContent.library.stretchRoutine(for: session.split, excludedPainTags: Set(profile.painTags))
    }

    var body: some View {
        let list = routine
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("마무리 스트레칭").font(.headline)
                    Spacer()
                    Text("최소 반복 기준 약 \(max(1, list.reduce(0) { $0 + $1.estimatedSeconds } / 60))분")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let note = AppContent.library.stretching.split(session.split)?.noteKo {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(list) { s in
                    NavigationLink {
                        StretchDetailView(stretch: s)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Text(s.nameKo).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                                    Image(systemName: "info.circle").font(.caption).foregroundStyle(.tint)
                                }
                                Text("\(s.targetKo) · \(s.prescriptionKo)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Toggle(isOn: Binding(
                    get: { session.stretchDone },
                    set: { WorkoutStore.setStretchDone(session, $0, context) }
                )) {
                    Label("오늘 스트레칭 완료", systemImage: "figure.cooldown")
                }
                .toggleStyle(.switch)
                Text(AppContent.library.stretching.guideKo)
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct StretchDetailView: View {
    let stretch: Stretch

    var body: some View {
        List {
            Section {
                LabeledContent("늘리는 곳", value: stretch.targetKo)
                LabeledContent("준비물", value: stretch.equipmentKo)
                LabeledContent("유지·반복", value: stretch.prescriptionKo)
            }
            Section("하는 법") {
                ForEach(Array(stretch.stepsKo.enumerated()), id: \.offset) { i, step in
                    Label {
                        Text(step).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Text("\(i + 1)").font(.caption.bold()).foregroundStyle(.secondary)
                    }
                }
            }
            if !stretch.cautionKo.isEmpty {
                Section("주의") {
                    ForEach(stretch.cautionKo, id: \.self) { c in
                        Label(c, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Section("출처") {
                if let url = stretch.source.url.flatMap(URL.init(string:)) {
                    Link(stretch.source.name, destination: url)
                } else {
                    Text(stretch.source.name)
                }
                if let note = stretch.source.note {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                Text("확인일 \(stretch.verifiedAt)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .readableList()
        .appScreen()
        .navigationTitle(stretch.nameKo)
    }
}

// MARK: - 하루 기록 표시

/// 세트를 체크하지 않은 날이 '안 한 날'로 집계되지 않도록, 하루를 직접 표시한다
struct DayLogCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var session: WorkoutSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("오늘 기록").font(.headline)
            HStack(spacing: 10) {
                Button {
                    WorkoutStore.setDayStatus(session, .didWorkout, context)
                } label: {
                    Label("운동함 (기록 생략)", systemImage: "checkmark.circle")
                }
                .buttonStyle(.bordered)
                .tint(session.dayStatus == .didWorkout ? .green : nil)
                Button {
                    WorkoutStore.setDayStatus(session, .rested, context)
                } label: {
                    Label("쉬었음", systemImage: "bed.double")
                }
                .buttonStyle(.bordered)
                .tint(session.dayStatus == .rested ? .orange : nil)
            }
            Text(statusNote).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusNote: String {
        switch session.dayStatus {
        case .didWorkout:
            "‘운동함’으로 표시했습니다. 세트 기록은 없지만 꾸준함·주간 운동 횟수에는 포함됩니다. 다시 누르면 표시가 지워집니다."
        case .rested:
            "‘쉬었음’으로 표시했습니다. 기록 화면에서 빠뜨린 날과 구분됩니다. 다시 누르면 표시가 지워집니다."
        case .none:
            "세트를 체크하지 못한 날에 눌러 두면, 운동한 날과 쉰 날이 구분돼 주간 리포트가 정확해집니다."
        }
    }
}

// MARK: - 루틴 밖 운동 기록

/// "오늘 한 운동 추가" — 집에서 한 철봉 풀업처럼 루틴에 없는 운동을 그날 기록에 넣는다
struct AddExerciseSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @State private var query = ""
    @State private var sets = 3

    private var results: [Exercise] {
        let all = AppContent.library.exercises.sorted { $0.nameKo < $1.nameKo }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return Array(all.prefix(30)) }
        return all.filter { $0.nameKo.contains(q) || $0.nameEn.lowercased().contains(q.lowercased()) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Stepper("세트 수 \(sets)", value: $sets, in: 1...10)
                } footer: {
                    Text("루틴에 없는 운동도 기록해 두면 이번 주 세트 수에 함께 집계됩니다. 휴식일에 한 운동도 넣을 수 있어요.")
                }
                Section("운동 고르기") {
                    ForEach(results) { e in
                        Button {
                            WorkoutStore.addExtra(exerciseId: e.id, sets: sets, profile: profile, context)
                            dismiss()
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(e.nameKo).foregroundStyle(.primary)
                                Text(e.primaryMuscles.map(\.ko).joined(separator: " · ")
                                     + (e.isBodyweightOnly ? " · 맨몸" : " · " + e.equipment.map(\.nameKo).joined(separator: ", ")))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .searchable(text: $query, prompt: "운동 이름 (예: 풀업)")
            .readableList()
            .appScreen()
            .navigationTitle("오늘 한 운동 추가")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기") { dismiss() } }
            }
        }
    }
}

/// 세션 화면에서 루틴 밖 운동을 추가하는 버튼
struct AddExerciseButton: View {
    @Bindable var profile: UserProfile
    @State private var adding = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button("오늘 한 운동 추가", systemImage: "plus.circle") { adding = true }
                .buttonStyle(.bordered)
            Text("루틴에 없는 운동(집에서 한 철봉 풀업 등)도 이번 주 세트 수에 들어갑니다.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(isPresented: $adding) { AddExerciseSheet(profile: profile) }
    }
}
