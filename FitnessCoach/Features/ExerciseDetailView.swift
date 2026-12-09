import FitCore
import SwiftUI

struct ExerciseDetailView: View {
    let exercise: Exercise

    var body: some View {
        List {
            if let fig = ExerciseFigures.figure(for: exercise.id) {
                Section {
                    ExerciseFigureStrip(figure: fig, frameHeight: 150)
                    Text(ExerciseFigures.disclaimerKo).font(.caption2).foregroundStyle(.secondary)
                } header: {
                    Text("동작 그림 — 파랑: 이완(늘어남) · 빨강: 수축")
                }
            }
            Section("사진·영상으로 자세 보기") {
                ForEach(exercise.media, id: \.title) { m in
                    if let u = m.resolvedURL {
                        Link(destination: u) {
                            Label {
                                VStack(alignment: .leading) {
                                    Text(m.title).lineLimit(2)
                                    Text(m.provider ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: m.kind == .video ? (m.url == nil ? "magnifyingglass" : "play.rectangle.fill") : "photo.on.rectangle")
                            }
                        }
                    }
                }
            }
            Section("어디에 느낌이 와야 하나") {
                Text(exercise.feelItKo)
                Text("주동근: " + exercise.primaryMuscles.map(\.ko).joined(separator: ", ")).font(.subheadline)
                if !exercise.secondaryMuscles.isEmpty {
                    Text("보조: " + exercise.secondaryMuscles.map(\.ko).joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if !exercise.setupKo.isEmpty {
                Section("준비 자세") { numbered(exercise.setupKo) }
            }
            Section("동작 순서") { numbered(exercise.stepsKo) }
            Section("손·손가락") {
                labeled("그립", exercise.grip.typeKo)
                labeled("너비", exercise.grip.widthKo)
                labeled("엄지", exercise.grip.thumbKo)
                labeled("손목", exercise.grip.wristKo)
                labeled("손가락", exercise.grip.fingersKo)
            }
            Section("호흡") { Text(exercise.breathingKo) }
            Section("흔한 실수") {
                ForEach(exercise.mistakesKo, id: \.self) { Label($0, systemImage: "xmark.circle").foregroundStyle(.red) }
            }
            if !exercise.safetyKo.isEmpty {
                Section("안전") {
                    ForEach(exercise.safetyKo, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
                }
            }
            Section("출처") {
                ForEach(exercise.sources, id: \.name) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        if let u = s.url.flatMap(URL.init(string:)) {
                            Link(s.name, destination: u)
                        } else {
                            Text(s.name)
                        }
                        if let n = s.note { Text(n).font(.caption).foregroundStyle(.secondary) }
                    }
                }
                if let v = exercise.verifiedAt { Text("확인일: \(v)").font(.caption).foregroundStyle(.secondary) }
            }
        }
        .readableList()
        .appScreen()
        .navigationTitle(exercise.nameKo)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func numbered(_ items: [String]) -> some View {
        ForEach(Array(items.enumerated()), id: \.offset) { i, t in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(i + 1).").bold().monospacedDigit()
                Text(t)
            }
        }
    }

    private func labeled(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 52, alignment: .leading)
            Text(value)
        }
    }
}
