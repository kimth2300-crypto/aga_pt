import Charts
import FitCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @Binding var tab: AppTab
    @Query(sort: \InBodyRecord.date) private var records: [InBodyRecord]
    @Query(sort: \WorkoutSession.dayKey) private var sessions: [WorkoutSession]
    @State private var showInBody = false
    /// 화면 점검용: --open report 로 실행하면 주간 리포트를 바로 연다
    @State private var openReport = false

    private var today: DayKey { DayKey(Date()) }
    private var completed: Set<DayKey> { Set(sessions.filter { $0.completedAt != nil }.compactMap(\.day)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    greeting
                    AppExpiryCard()
                    quoteCard
                    todayCard
                    WeeklySetGoalCard(profile: profile)
                    streakCard
                    WeeklyReportCard(profile: profile)
                    BodyStatusCard(records: records, heightCm: profile.heightCm) { showInBody = true }
                    TrendCard(records: records)
                    WeeklyWorkoutsCard(completed: completed)
                    suggestionsCard
                }
                .padding()
                .readableWidth()
            }
            .appScreen()
            .navigationTitle("핏코치")
            .navigationDestination(isPresented: $openReport) { WeeklyReportView(profile: profile) }
            .task {
                // 처음부터 true면 맥에서 화면이 넘어가지 않아, 화면이 뜬 뒤에 연다
                if LaunchOption.value("--open") == "report" {
                    try? await Task.sleep(for: .milliseconds(400))
                    openReport = true
                }
            }
            .sheet(isPresented: $showInBody) { InBodyEntryView() }
        }
    }

    // MARK: 인사 (파스텔 머리 카드)

    private var greeting: some View {
        let hour = Calendar.current.component(.hour, from: Date())
        let hello = hour < 12 ? "좋은 아침이에요!" : (hour < 18 ? "좋은 오후예요!" : "좋은 저녁이에요!")
        return HStack(spacing: 14) {
            Image(systemName: "figure.strengthtraining.traditional")
                .font(.title2.weight(.semibold))
                .frame(width: 52, height: 52)
                .background(.white.opacity(0.25), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(hello).font(.title2.bold())
                Text("\(Fmt.date(Date())) · 오늘도 한 걸음씩").font(.subheadline).opacity(0.92)
            }
            Spacer(minLength: 0)
        }
        .heroCard()
    }

    // MARK: 오늘의 명언

    @ViewBuilder private var quoteCard: some View {
        if let q = QuoteProvider.quote(for: today, quotes: AppContent.library.quotes) {
            Card(title: "오늘의 명언", systemImage: "quote.opening") {
                Text(q.textKo).font(.body.weight(.medium))
                Text("— \(q.bylineKo)").font(.footnote).foregroundStyle(.secondary)
                if let s = q.sourceName { Text(s).font(.caption2).foregroundStyle(.tertiary) }
            }
        }
    }

    // MARK: 오늘 운동 요약

    private var todaySession: WorkoutSession? { sessions.first { $0.dayKey == today.string } }

    @ViewBuilder private var todayCard: some View {
        Card(title: "오늘 운동", systemImage: "figure.strengthtraining.traditional") {
            if let s = todaySession {
                HStack {
                    VStack(alignment: .leading) {
                        Text(s.split.nameKo).font(.title3.bold())
                        Text(s.completedAt != nil ? "완료! 수고했어요 🎉" : "\(s.doneItems) / \(s.totalItems) 체크")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ProgressRing(progress: s.progress)
                }
            } else {
                switch WorkoutStore.assignment(for: today, profile: profile, context) {
                case .rest:
                    Text("오늘은 휴식일입니다. 가벼운 걷기와 스트레칭만 하세요.")
                case .train(let split, let k):
                    Text("\(split.nameKo) · \(k + 1)회차").font(.title3.bold())
                    Text("운동 시간 \(Fmt.time(profile.workoutHour, profile.workoutMinute))").foregroundStyle(.secondary)
                }
            }
            Button { tab = .workout } label: {
                Text(todaySession?.isStarted == true ? "이어서 하기" : "오늘 운동 보기").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    // MARK: 연속 기록

    private var streakCard: some View {
        let rest = Set(profile.restWeekdays)
        let streak = StreakCalculator.currentStreak(completed: completed, restWeekdays: rest, today: today)
        let weekStart = Calendar.fitCore.dateInterval(of: .weekOfYear, for: Date()).map { DayKey($0.start) } ?? today
        let weekly = StreakCalculator.adherence(completed: completed, restWeekdays: rest, from: weekStart, through: today)
        return Card(title: "꾸준함", systemImage: "flame.fill") {
            HStack {
                Stat(label: "연속 운동", value: "\(streak)일")
                Stat(label: "이번 주 달성률", value: weekly.map { "\(Int(($0 * 100).rounded()))%" } ?? "-")
                Stat(label: "총 완료", value: "\(completed.count)회")
            }
        }
    }

    // MARK: 추가 운동 제안

    private var suggestions: [Suggestion] {
        let rest = Set(profile.restWeekdays)
        let a14 = StreakCalculator.adherence(completed: completed, restWeekdays: rest, from: today.adding(days: -13), through: today.adding(days: -1))
        let a28 = StreakCalculator.adherence(completed: completed, restWeekdays: rest, from: today.adding(days: -27), through: today.adding(days: -1))
        // 기록이 2주 미만이면 달성률 규칙은 쓰지 않는다
        let oldEnough = (sessions.first?.day.map { $0.days(to: today) } ?? 0) >= 14
        return SuggestionEngine.suggestions(SuggestionInput(
            measurements: records.map(\.measurement),
            adherence14d: oldEnough ? a14 : nil, adherence28d: oldEnough ? a28 : nil,
            consecutiveTrainingDays: StreakCalculator.consecutiveTrainingDays(completed: completed, today: today),
            now: Date()
        ))
    }

    @ViewBuilder private var suggestionsCard: some View {
        Card(title: "코치 제안", systemImage: "lightbulb.fill") {
            let list = suggestions
            if list.isEmpty {
                Text("지금은 계획대로 진행하면 됩니다. 인바디를 2~4주마다 같은 조건에서 기록하면 더 정확한 제안을 드려요.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(list) { s in
                VStack(alignment: .leading, spacing: 4) {
                    Text(s.titleKo).font(.subheadline.bold())
                    Text(s.bodyKo).font(.subheadline)
                    Text("근거: \(s.sourceKo)").font(.caption2).foregroundStyle(.secondary)
                    if case .addCompoundSets = s.action, let t = todaySession, t.completedAt == nil {
                        Button("오늘 루틴에 반영 (복합 운동 +1세트씩)") {
                            WorkoutStore.addSetsToFirstCompounds(t, context)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct Stat: View {
    let label: String
    let value: String

    var body: some View {
        VStack {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

struct ProgressRing: View {
    let progress: Double

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: 8)
            Circle().trim(from: 0, to: progress).stroke(.tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((progress * 100).rounded()))%").font(.caption.bold())
        }
        .frame(width: 56, height: 56)
    }
}

// MARK: - 신체 상태

struct BodyStatusCard: View {
    let records: [InBodyRecord]
    let heightCm: Double
    let onAdd: () -> Void

    var body: some View {
        Card(title: "내 몸 상태", systemImage: "figure.stand") {
            if let s = BodyStatus(measurements: records.map(\.measurement), heightCm: heightCm) {
                Text("최근 측정: \(Fmt.date(s.latest.date))").font(.caption).foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    row("키", "\(Fmt.num(heightCm, 0)) cm", nil)
                    row("체중", "\(Fmt.num(s.latest.weightKg)) kg", s.weightDelta)
                    if let v = s.latest.skeletalMuscleMassKg { row("골격근량", "\(Fmt.num(v)) kg", s.delta(\.skeletalMuscleMassKg)) }
                    if let v = s.latest.bodyFatPercent { row("체지방률", "\(Fmt.num(v)) %", s.delta(\.bodyFatPercent)) }
                    if let v = s.latest.resolvedBodyFatMassKg { row("체지방량", "\(Fmt.num(v)) kg", nil) }
                    if let v = s.fatFreeMassKg { row("제지방량", "\(Fmt.num(v)) kg", nil) }
                    if let v = s.ffmi { row("제지방량 지수(FFMI)", Fmt.num(v), nil) }
                    if let b = s.bmr { row(b.isEstimate ? "기초대사량(추정)" : "기초대사량", "\(Int(b.kcal)) kcal", nil) }
                    if let v = s.latest.visceralFatLevel { row("내장지방 레벨", "\(v)", nil) }
                    row("BMI", "\(Fmt.num(s.bmi)) (\(s.bmiClass.nameKo))", nil)
                }
                Text(BodyMetrics.bmiCaveatKo).font(.caption2).foregroundStyle(.secondary)
                if s.bmr?.isEstimate == true {
                    Text("기초대사량은 인바디 값이 없어 Katch-McArdle 식(370 + 21.6 × 제지방량)으로 추정했습니다.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("아직 기록이 없습니다.")
            }
            Button("인바디 기록 추가", systemImage: "plus", action: onAdd).buttonStyle(.bordered)
        }
    }

    @ViewBuilder private func row(_ label: String, _ value: String, _ delta: Double?) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).bold()
            if let d = delta {
                Text(Fmt.signed(d)).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("")
            }
        }
    }
}

// MARK: - 변화 그래프

enum BodyMetric: String, CaseIterable, Identifiable {
    case weight, smm, fatPercent, fatMass
    var id: String { rawValue }

    var nameKo: String {
        switch self {
        case .weight: "체중"
        case .smm: "골격근량"
        case .fatPercent: "체지방률"
        case .fatMass: "체지방량"
        }
    }

    var unit: String { self == .fatPercent ? "%" : "kg" }

    func value(_ r: InBodyRecord) -> Double? {
        switch self {
        case .weight: r.weightKg
        case .smm: r.skeletalMuscleMassKg
        case .fatPercent: r.bodyFatPercent
        case .fatMass: r.measurement.resolvedBodyFatMassKg
        }
    }
}

struct TrendCard: View {
    let records: [InBodyRecord]
    @State private var metric: BodyMetric = .weight
    @State private var period: TrendPeriod = .weekly

    var body: some View {
        let points = records.compactMap { r in metric.value(r).map { TrendPoint(date: r.date, value: $0) } }
        let cutoff = Calendar.fitCore.date(byAdding: period == .weekly ? .weekOfYear : .month, value: period == .weekly ? -8 : -12, to: Date()) ?? .distantPast
        let buckets = TrendAnalyzer.buckets(points.filter { $0.date >= cutoff }, period: period)
        Card(title: "변화 그래프", systemImage: "chart.xyaxis.line") {
            Picker("항목", selection: $metric) {
                ForEach(BodyMetric.allCases) { Text($0.nameKo).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker("기간", selection: $period) {
                ForEach(TrendPeriod.allCases, id: \.self) { Text($0.nameKo).tag($0) }
            }
            .pickerStyle(.segmented)
            if buckets.count < 2 {
                Text("그래프를 그리려면 서로 다른 \(period == .weekly ? "주" : "달")의 기록이 2개 이상 필요합니다.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart(buckets, id: \.date) { p in
                    LineMark(x: .value("날짜", p.date), y: .value(metric.nameKo, p.value))
                    PointMark(x: .value("날짜", p.date), y: .value(metric.nameKo, p.value))
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
            }
            if let slope = TrendAnalyzer.slopePerWeek(points) {
                Text("추세: 주당 \(Fmt.signed(slope, 2)) \(metric.unit) (전체 기록 기준)").font(.subheadline)
            }
            Text(TrendAnalyzer.measurementNoteKo).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct WeeklyWorkoutsCard: View {
    let completed: Set<DayKey>

    var body: some View {
        let cal = Calendar.fitCore
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let weeks: [(start: Date, count: Int)] = (0..<8).reversed().map { i in
            let start = cal.date(byAdding: .weekOfYear, value: -i, to: thisWeek)!
            let end = cal.date(byAdding: .day, value: 7, to: start)!
            return (start, completed.filter { let d = $0.date(); return d >= start && d < end }.count)
        }
        Card(title: "주간 운동 횟수", systemImage: "calendar") {
            Chart(weeks, id: \.start) { w in
                BarMark(x: .value("주", w.start, unit: .weekOfYear), y: .value("횟수", w.count))
            }
            .chartYScale(domain: 0...7)
            .frame(height: 140)
            Text("목표: 주 6회").font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - 인바디 입력

struct InBodyEntryView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var weight = ""
    @State private var smm = ""
    @State private var fatMass = ""
    @State private var fatPercent = ""
    @State private var bmr = ""
    @State private var visceral = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("측정일", selection: $date, displayedComponents: .date)
                Section("필수") { field("체중 (kg)", $weight) }
                Section("인바디 결과지 (있는 것만)") {
                    field("골격근량 (kg)", $smm)
                    field("체지방량 (kg)", $fatMass)
                    field("체지방률 (%)", $fatPercent)
                    field("기초대사량 (kcal)", $bmr)
                    TextField("내장지방 레벨", text: $visceral).numberKeyboard()
                }
                if !errors.isEmpty {
                    Section {
                        ForEach(errors, id: \.self) { Text($0).foregroundStyle(.red) }
                    }
                }
                Section { TextField("메모 (예: 아침 공복)", text: $note) } footer: {
                    Text(TrendAnalyzer.measurementNoteKo)
                }
            }
            .formStyle(.grouped)
            .appScreen()
            .navigationTitle("인바디 기록")
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 620)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("저장", action: save)
                        .disabled(NumberField.weight.parse(weight).value == nil || !errors.isEmpty)
                }
            }
        }
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text).decimalKeyboard()
    }

    private var errors: [String] {
        [
            NumberField.weight.parse(weight).error, NumberField.smm.parse(smm).error,
            NumberField.fatMass.parse(fatMass).error, NumberField.fatPercent.parse(fatPercent).error,
            NumberField.bmr.parse(bmr).error, NumberField.visceral.parse(visceral).error,
        ].compactMap { $0 }
    }

    private func save() {
        guard errors.isEmpty, let w = NumberField.weight.parse(weight).value else { return }
        context.insert(InBodyRecord(
            date: date, weightKg: w,
            skeletalMuscleMassKg: NumberField.smm.parse(smm).value,
            bodyFatMassKg: NumberField.fatMass.parse(fatMass).value,
            bodyFatPercent: NumberField.fatPercent.parse(fatPercent).value,
            bmrKcal: NumberField.bmr.parse(bmr).value,
            visceralFatLevel: NumberField.visceral.parse(visceral).value.map { Int($0) },
            note: note
        ))
        try? context.save()
        dismiss()
    }
}

// MARK: - 앱 사용 기한

/// 무료 Apple 계정으로 설치한 아이패드 앱은 7일 뒤 열리지 않는다 → 홈에서 기한과 재설치 방법을 알려 준다
struct AppExpiryCard: View {
    private let sync = SyncService.shared

    private struct Row: Identifiable {
        let id: String
        let device: String
        let expiresAt: Date?
    }

    private var rows: [Row] {
        var out: [Row] = []
        #if os(iOS)
        if let d = AppSigning.expiresAt { out.append(Row(id: "self", device: "이 아이패드", expiresAt: d)) }
        #else
        out.append(Row(id: "self", device: "이 맥", expiresAt: nil))
        #endif
        for p in sync.peers {
            if let d = p.appExpiresAt { out.append(Row(id: p.id, device: p.name, expiresAt: d)) }
        }
        return out
    }

    var body: some View {
        let rows = rows
        // 아이패드 기한 정보가 하나도 없으면(시뮬레이터·연동 전 맥) 카드를 숨긴다
        if rows.contains(where: { $0.expiresAt != nil }) {
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                Card(title: "앱 사용 기한", systemImage: "calendar.badge.clock") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(rows) { r in row(r, now: ctx.date) }
                        Text(guide(now: ctx.date))
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    @ViewBuilder private func row(_ r: Row, now: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(r.device).font(.subheadline.weight(.semibold))
            Spacer(minLength: 8)
            if let d = r.expiresAt {
                let level = AppExpiry.level(expiresAt: d, now: now)
                Text("\(Fmt.date(d)) \(Self.time.string(from: d))까지").font(.subheadline).foregroundStyle(.secondary)
                Text(badge(d, level: level, now: now))
                    .font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .foregroundStyle(level == .ok ? Theme.ink : .white)
                    .background(color(level), in: Capsule())
            } else {
                Text("기한 없음").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func badge(_ d: Date, level: AppExpiry.Level, now: Date) -> String {
        if level == .expired { return "만료됨" }
        let days = AppExpiry.daysLeft(expiresAt: d, now: now)
        return days <= 0 ? "오늘 만료" : "D-\(days)"
    }

    private func color(_ level: AppExpiry.Level) -> Color {
        switch level {
        case .ok: Theme.tint
        case .soon: .orange
        case .expired: .red
        }
    }

    private func guide(now: Date) -> String {
        let dates = rows.compactMap(\.expiresAt)
        let worst = dates.map { AppExpiry.level(expiresAt: $0, now: now) }
        var text = "무료 Apple 계정으로 설치한 아이패드 앱은 설치 후 7일이 지나면 열리지 않아요. 만료 전에 맥에서 다시 설치하면 7일이 새로 시작되고, 기록은 그대로 남습니다."
        if worst.contains(.expired) {
            text = "아이패드 앱 기한이 지나 앱이 열리지 않아요. 아이패드 잠금을 풀고 맥과 같은 Wi-Fi에서 다시 설치하세요. 기록은 지워지지 않았어요."
        } else if worst.contains(.soon) {
            text = "곧 만료돼요! 아이패드 잠금을 풀고 맥과 같은 Wi-Fi에 둔 채 다시 설치하세요. 기록은 그대로 남습니다."
        }
        #if os(macOS)
        text += " 맥 앱은 기한이 없어요. 아이패드 기한은 연동 파일로 받아 표시합니다."
        #endif
        return text
    }

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "HH:mm"
        return f
    }()
}

// MARK: - 이번 주 세트 목표

/// "주 몇 회 나갔는지" 대신 "이번 주 근육군별 세트를 채웠는지"를 보여 준다
struct WeeklySetGoalCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile

    var body: some View {
        let r = ReportStore.report(weekStart: WeeklyReport.weekStart(containing: DayKey(Date())), profile: profile, context)
        let rows = r.setProgress
        if !rows.isEmpty {
            Card(title: "이번 주 세트 목표", systemImage: "target") {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(Int((r.setGoalRatio * 100).rounded()))% 달성")
                        .font(.title3.bold()).foregroundStyle(Theme.ink)
                    Spacer()
                    Text("월요일에 새로 시작").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(rows) { p in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(p.group.nameKo).font(.subheadline)
                            Spacer()
                            Text("\(p.done)/\(p.target)세트")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(p.isMet ? .green : .secondary)
                        }
                        ProgressView(value: p.ratio).tint(p.isMet ? .green : Theme.accent)
                    }
                }
                DisclosureGroup("이 목표의 근거") {
                    Text(WeeklySetTargets.noteKo).font(.footnote)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(WeeklySetTargets.sourceKo).font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
            }
        }
    }
}
