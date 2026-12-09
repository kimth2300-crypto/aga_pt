import FitCore
import SwiftData
import SwiftUI

/// 주간 리포트 계산 — 저장된 기록을 FitCore.WeeklyReport 입력으로 바꾼다.
@MainActor
enum ReportStore {
    static func plannedWorkouts(_ profile: UserProfile) -> Int {
        7 - Set(profile.restWeekdays).intersection(1...7).count
    }

    static func report(weekStart: DayKey, profile: UserProfile, _ ctx: ModelContext) -> WeeklyReport {
        let end = weekStart.adding(days: 6)
        let sessions = WorkoutStore.allSessions(ctx).compactMap { s -> SessionWeek? in
            guard let day = s.day, day >= weekStart, day <= end else { return nil }
            return SessionWeek(day: day, completed: s.countsAsWorkout, exercises: s.sortedExercises.map { log in
                let e = AppContent.exercise(log.exerciseId)
                let done = log.sortedSets.filter(\.isDone)
                // 버티기 운동은 '횟수' 칸이 초라서 볼륨에서 뺀다
                let volume = e?.hold != nil ? 0 : done.reduce(0.0) { $0 + ($1.weightKg ?? 0) * Double($1.reps ?? 0) }
                return ExerciseWeek(
                    exerciseId: log.exerciseId, primaryMuscles: e?.primaryMuscles ?? [], doneSets: done.count, volumeKg: volume,
                    topWeightKg: done.compactMap(\.weightKg).max(),
                    previousTopKg: WorkoutStore.lastPerformance(exerciseId: log.exerciseId, before: weekStart.string, ctx)?.weightKg
                )
            }, stretched: s.stretchDone)
        }
        let records = (try? ctx.fetch(FetchDescriptor<InBodyRecord>())) ?? []
        let cat = DietStore.catalog(ctx)
        let keys = Set((0..<7).map { weekStart.adding(days: $0).string })
        let entries = ((try? ctx.fetch(FetchDescriptor<MealEntry>())) ?? []).filter { keys.contains($0.dayKey) }
        let dietDays = Dictionary(grouping: entries, by: \.dayKey).values.compactMap { es -> Nutrients? in
            let items = es.compactMap { e in cat.food(e.foodId).map { LoggedFood(food: $0, grams: e.grams) } }
            return items.isEmpty ? nil : DietAdvisor.totals(items)
        }
        return WeeklyReport(weekStart: weekStart, sessions: sessions, plannedWorkouts: plannedWorkouts(profile),
                            measurements: records.map(\.measurement), dietDays: dietDays)
    }
}

// MARK: - 홈 카드

struct WeeklyReportCard: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile

    var body: some View {
        let r = ReportStore.report(weekStart: WeeklyReport.weekStart(containing: DayKey(Date())), profile: profile, context)
        Card(title: "이번 주 리포트", systemImage: "list.clipboard") {
            Text("\(Fmt.shortDate(r.weekStart)) – \(Fmt.shortDate(r.weekEnd)) · 매주 월요일에 새로 시작")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Stat(label: "운동", value: "\(r.completedWorkouts)/\(r.plannedWorkouts)회")
                Stat(label: "완료 세트", value: "\(r.doneSets)")
                Stat(label: "무게 올린 운동", value: "\(r.increased.count)개")
                Stat(label: "체중 변화(주당)", value: r.weightChange.map { "\(Fmt.signed($0.percentPerWeek, 1))%" } ?? "–")
                Stat(label: "스트레칭", value: "\(r.stretchDays)/\(AppContent.library.stretching.weeklyTargetDays)일")
            }
            if !r.muscleSets.isEmpty {
                Text("근육별 세트 · " + MuscleGroup.allCases.compactMap { g in r.muscleSets[g].map { "\(g.nameKo) \($0)" } }
                    .joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            NavigationLink {
                WeeklyReportView(profile: profile)
            } label: {
                Label("주간 리포트 자세히 보기", systemImage: "chevron.right").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
    }
}

// MARK: - 상세 화면

struct WeeklyReportView: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @Query(sort: \InBodyRecord.date) private var records: [InBodyRecord]
    @State private var weeksAgo = 0

    private struct MuscleRow: Identifiable {
        let group: MuscleGroup
        let sets: Int
        var id: MuscleGroup { group }
    }

    private var thisWeek: DayKey { WeeklyReport.weekStart(containing: DayKey(Date())) }

    var body: some View {
        let r = ReportStore.report(weekStart: thisWeek.adding(days: -7 * weeksAgo), profile: profile, context)
        ScrollView {
            VStack(spacing: 14) {
                Picker("보는 주", selection: $weeksAgo) {
                    ForEach(0..<8, id: \.self) { Text(weekLabel($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .frame(maxWidth: .infinity, alignment: .leading)
                workoutCard(r)
                muscleCard(r)
                strengthCard(r)
                weightCard(r)
                dietCard(r)
            }
            .padding()
            .readableWidth()
        }
        .appScreen()
        .navigationTitle("주간 리포트")
    }

    private func weekLabel(_ i: Int) -> String {
        let s = thisWeek.adding(days: -7 * i)
        let name = i == 0 ? "이번 주" : (i == 1 ? "지난주" : "\(i)주 전")
        return "\(name) (\(Fmt.shortDate(s)) – \(Fmt.shortDate(s.adding(days: 6))))"
    }

    private func workoutCard(_ r: WeeklyReport) -> some View {
        Card(title: "운동", systemImage: "figure.strengthtraining.traditional") {
            HStack {
                Stat(label: "완료한 날", value: "\(r.completedWorkouts)/\(r.plannedWorkouts)회")
                Stat(label: "완료 세트", value: "\(r.doneSets)")
                Stat(label: "총 볼륨", value: "\(Int(r.volumeKg.rounded()))kg")
            }
            Text("총 볼륨 = 완료한 세트의 무게 × 횟수 합계 (맨몸·버티기 운동 제외)").font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func muscleCard(_ r: WeeklyReport) -> some View {
        let rows = MuscleGroup.allCases.map { MuscleRow(group: $0, sets: r.muscleSets[$0] ?? 0) }
        let scale = Double(max(12, (rows.map(\.sets).max() ?? 0) + 2))
        return Card(title: "근육별 주간 세트", systemImage: "chart.bar.fill") {
            VStack(spacing: 7) {
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        Text(row.group.nameKo).font(.subheadline).frame(width: 86, alignment: .leading)
                        GeometryReader { geo in
                            let w = geo.size.width
                            ZStack(alignment: .leading) {
                                Capsule().fill(.quaternary.opacity(0.6))
                                Capsule().fill(bandColor(row.sets))
                                    .frame(width: row.sets > 0 ? max(8, w * Double(row.sets) / scale) : 0)
                                // 5세트·10세트 기준선
                                ForEach([5, 10], id: \.self) { m in
                                    Rectangle().fill(.secondary.opacity(0.6)).frame(width: 1)
                                        .offset(x: w * Double(m) / scale)
                                }
                            }
                        }
                        .frame(height: 14)
                        Text("\(row.sets)").font(.subheadline.monospacedDigit())
                            .foregroundStyle(row.sets == 0 ? .secondary : .primary)
                            .frame(width: 28, alignment: .trailing)
                    }
                }
                HStack(spacing: 14) {
                    ForEach([0, 5, 10], id: \.self) { n in
                        HStack(spacing: 4) {
                            Circle().fill(bandColor(n)).frame(width: 8, height: 8)
                            Text(VolumeBand(sets: n).nameKo)
                        }
                    }
                    Text("세로선: 5세트 · 10세트").foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.caption2)
                .padding(.top, 2)
            }
            Text(WeeklyVolume.noteKo).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("출처: " + WeeklyVolume.sourceKo).font(.caption2).foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func bandColor(_ sets: Int) -> Color {
        switch VolumeBand(sets: sets) {
        case .under5: .gray
        case .from5to9: .blue
        case .tenPlus: .green
        }
    }

    private func strengthCard(_ r: WeeklyReport) -> some View {
        Card(title: "무게 변화 (그 전 기록 대비)", systemImage: "arrow.up.right") {
            if r.strength.isEmpty {
                Text("이 주에 한 운동 중 비교할 이전 기록이 있는 운동이 없어요.").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(r.strength, id: \.exerciseId) { c in
                HStack {
                    Text(AppContent.exercise(c.exerciseId)?.nameKo ?? c.exerciseId)
                    Spacer()
                    Text("\(Fmt.kg(c.fromKg)) → \(Fmt.kg(c.toKg))kg").monospacedDigit()
                    Text(c.deltaKg == 0 ? "유지" : "\(Fmt.signed(c.deltaKg, 1))kg")
                        .monospacedDigit()
                        .foregroundStyle(c.deltaKg > 0 ? .green : (c.deltaKg < 0 ? .orange : .secondary))
                        .frame(width: 70, alignment: .trailing)
                }
                .font(.subheadline)
            }
            Text("가장 무거운 완료 세트 기준 · 증량 규칙 근거: " + ProgressionAdvisor.sourceKo).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func weightCard(_ r: WeeklyReport) -> some View {
        Card(title: "체중 변화 속도", systemImage: "scalemass") {
            if let w = r.weightChange {
                Text("\(Fmt.num(w.fromKg)) → \(Fmt.num(w.toKg))kg (\(w.days)일) · 주당 \(Fmt.signed(w.percentPerWeek, 2))%")
                    .font(.headline)
                let pace: (String, String, Color) = switch w.pace {
                case .tooFast: ("권장보다 빨라요 (주당 1% 넘게 감소)", "exclamationmark.triangle.fill", .orange)
                case .onTarget: ("권장 범위 안이에요 (주당 0.5–1% 감소)", "checkmark.circle.fill", .green)
                case .slow: ("권장보다 느려요 (주당 0.5% 미만 감소)", "tortoise.fill", .blue)
                case .gaining: ("체중이 늘었어요", "arrow.up.circle.fill", .blue)
                }
                Label(pace.0, systemImage: pace.1).foregroundStyle(pace.2)
            } else {
                Text("이 주의 끝에서 6주 안에, 7일 이상 떨어진 인바디(체중) 기록이 2개 이상 있으면 계산돼요.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Text(WeeklyReport.lossPaceNoteKo).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func dietCard(_ r: WeeklyReport) -> some View {
        let protein = BodyStatus(measurements: records.map(\.measurement), heightCm: profile.heightCm)?.fatFreeMassKg
            .map { DietPlanner.proteinRange(fatFreeMassKg: $0) }
        return Card(title: "식단 평균", systemImage: "fork.knife") {
            if let d = r.diet {
                Text("식단을 기록한 \(d.loggedDays)일 기준").font(.caption).foregroundStyle(.secondary)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow {
                        Text("칼로리").foregroundStyle(.secondary)
                        Text("\(Int(d.avgKcal.rounded())) kcal").bold()
                        Text(profile.dietTargetKcal > 0 ? "목표 \(Int(profile.dietTargetKcal)) kcal" : "목표 미설정")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    GridRow {
                        Text("단백질").foregroundStyle(.secondary)
                        Text("\(Int(d.avgProteinG.rounded())) g").bold()
                        Text(protein.map { "권장 \(Int($0.lowerBound))–\(Int($0.upperBound)) g" } ?? "인바디 체지방 기록이 있으면 계산")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(DietPlanner.proteinSourceKo).font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("이 주의 식단 기록이 없어요.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}
