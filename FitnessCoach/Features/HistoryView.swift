import FitCore
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \WorkoutSession.dayKey, order: .reverse) private var sessions: [WorkoutSession]
    @Query(sort: \InBodyRecord.date, order: .reverse) private var records: [InBodyRecord]
    @State private var mode = 0
    @State private var showInBody = false

    var body: some View {
        NavigationStack {
            List {
                Picker("보기", selection: $mode) {
                    Text("운동").tag(0)
                    Text("인바디").tag(1)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)

                if mode == 0 {
                    if sessions.isEmpty { Text("아직 운동 기록이 없습니다.").foregroundStyle(.secondary) }
                    ForEach(sessions) { s in
                        NavigationLink {
                            SessionDetailView(session: s)
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(Fmt.date(s.date)).bold()
                                    Text("\(s.split.shortKo)\(s.mode == .home ? " · 맨몸" : "")\(s.isShort ? " · 짧은 버전" : "") · \(s.rotationIndex + 1)회차 · \(s.doneItems)/\(s.totalItems)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if s.stretchDone {
                                    Image(systemName: "figure.cooldown").foregroundStyle(.teal)
                                }
                                switch s.dayStatus {
                                case .didWorkout: Image(systemName: "checkmark.circle").foregroundStyle(.green)
                                case .rested: Image(systemName: "bed.double.fill").foregroundStyle(.orange)
                                case .none: EmptyView()
                                }
                                if s.completedAt != nil {
                                    Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                }
                            }
                        }
                    }
                } else {
                    Button("인바디 기록 추가", systemImage: "plus") { showInBody = true }
                    ForEach(records) { r in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Fmt.date(r.date)).bold()
                            Text(summary(r)).font(.caption).foregroundStyle(.secondary)
                            if !r.note.isEmpty { Text(r.note).font(.caption2) }
                        }
                    }
                    .onDelete { idx in
                        idx.map { records[$0] }.forEach(context.delete)
                        try? context.save()
                    }
                }
            }
            .readableList()
            .appScreen()
            .navigationTitle("기록")
            .sheet(isPresented: $showInBody) { InBodyEntryView() }
        }
    }

    private func summary(_ r: InBodyRecord) -> String {
        var parts = ["체중 \(Fmt.num(r.weightKg))kg"]
        if let v = r.skeletalMuscleMassKg { parts.append("골격근 \(Fmt.num(v))kg") }
        if let v = r.bodyFatPercent { parts.append("체지방 \(Fmt.num(v))%") }
        if let v = r.visceralFatLevel { parts.append("내장지방 \(v)") }
        return parts.joined(separator: " · ")
    }
}

struct SessionDetailView: View {
    let session: WorkoutSession

    var body: some View {
        List {
            ForEach(session.sortedExercises) { log in
                Section(AppContent.exercise(log.exerciseId)?.nameKo ?? log.exerciseId) {
                    ForEach(log.sortedSets) { set in
                        HStack {
                            Text("\(set.index + 1)세트")
                            Spacer()
                            Text("\(set.weightKg.map { Fmt.num($0) } ?? "-")kg × \(set.reps.map(String.init) ?? "-")")
                                .monospacedDigit()
                            Image(systemName: set.isDone ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(set.isDone ? .green : .secondary)
                        }
                    }
                }
            }
            if let id = session.cardioId, let c = AppContent.library.cardio(id: id) {
                Section("유산소") {
                    Label(c.nameKo, systemImage: session.cardioDone ? "checkmark.circle.fill" : "circle")
                }
            }
        }
        .appScreen()
        .navigationTitle(Fmt.date(session.date))
    }
}
