import FitCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @State private var agreed = false
    @State private var heightCm = 167.0
    @State private var weightKg = 75.0
    @State private var smmText = ""
    @State private var bodyFatText = ""
    @State private var time = Calendar.current.date(from: DateComponents(hour: 19, minute: 0)) ?? Date()
    @State private var restWeekday = 1
    @State private var importing = false
    private let sync = SyncService.shared

    var body: some View {
        NavigationStack {
            Form {
                // 다른 기기(예: 맥)에서 쓰던 기록을 이 기기로 가져오면 설정·기록이 그대로 이어진다
                Section {
                    Button("iCloud Drive 동기화 폴더에서 가져오기…", systemImage: "icloud.and.arrow.down") { importing = true }
                        .disabled(sync.isSyncing)
                    if sync.isSyncing { ProgressView("가져오는 중…") }
                    if !sync.status.isEmpty {
                        Text(sync.status).font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("다른 기기에서 쓰던 기록이 있나요?")
                } footer: {
                    Text("다른 기기의 설정 > 기기 연동에서 고른 것과 같은 폴더를 고르세요. 가져오면 아래 입력 없이 바로 시작합니다.")
                }
                .fileImporter(isPresented: $importing, allowedContentTypes: [.folder]) { result in
                    guard case .success(let url) = result else { return }
                    do {
                        try sync.connect(folder: url)
                        Task { await sync.sync(context, manual: true) }
                    } catch {
                        sync.status = "폴더를 연결하지 못했어요: \(error.localizedDescription)"
                    }
                }
                Section("시작하기 전에") {
                    DisclaimerText()
                    Toggle("위 내용을 이해했습니다", isOn: $agreed)
                }
                Section {
                    Stepper("키 \(Fmt.num(heightCm, 0))cm", value: $heightCm, in: 140...210, step: 1)
                    Stepper("몸무게 \(Fmt.num(weightKg))kg", value: $weightKg, in: 35...200, step: 0.1)
                    TextField("골격근량 kg (인바디, 선택)", text: $smmText).decimalKeyboard()
                    TextField("체지방률 % (인바디, 선택)", text: $bodyFatText).decimalKeyboard()
                } header: {
                    Text("내 몸")
                } footer: {
                    ForEach(inputErrors, id: \.self) { Text($0).foregroundStyle(.red) }
                }
                Section {
                    DatePicker("운동 시작 시간", selection: $time, displayedComponents: .hourAndMinute)
                    Picker("휴식 요일", selection: $restWeekday) {
                        ForEach(1...7, id: \.self) { Text(DayKey.weekdayNamesKo[$0 - 1] + "요일").tag($0) }
                    }
                } header: {
                    Text("일정")
                } footer: {
                    Text("시작 30분 전 준비 알림, 시작 알림, 체크리스트를 끝낼 때까지 1시간마다 재알림을 보냅니다. 설정에서 바꿀 수 있어요.")
                }
                Section {
                    Button("시작하기", action: start)
                        .frame(maxWidth: .infinity)
                        .disabled(!agreed || !inputErrors.isEmpty)
                }
            }
            .formStyle(.grouped)
            .readableList()
            .appScreen()
            .navigationTitle("핏코치")
        }
    }

    private var inputErrors: [String] {
        [NumberField.smm.parse(smmText).error, NumberField.fatPercent.parse(bodyFatText).error].compactMap { $0 }
    }

    private func start() {
        guard inputErrors.isEmpty else { return }
        let p = UserProfile()
        p.heightCm = heightCm
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        p.workoutHour = c.hour ?? 19
        p.workoutMinute = c.minute ?? 0
        p.restWeekdays = [restWeekday]
        p.disclaimerAcceptedAt = Date()
        context.insert(p)
        context.insert(InBodyRecord(
            date: Date(), weightKg: weightKg,
            skeletalMuscleMassKg: NumberField.smm.parse(smmText).value,
            bodyFatPercent: NumberField.fatPercent.parse(bodyFatText).value
        ))
        try? context.save()
        Task {
            _ = await NotificationScheduler.requestAuthorization()
            await MainActor.run { NotificationScheduler.refresh(profile: p, context) }
        }
    }
}

struct DisclaimerText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("이 앱은 의학적 진단이나 치료를 대신하지 않습니다.")
            Text("• 심장·혈압·관절 질환이 있거나 운동을 오래 쉬었다면 먼저 의사와 상담하세요.")
            Text("• 운동 중 가슴 통증, 어지러움, 관절의 날카로운 통증이 있으면 즉시 멈추세요.")
            Text("• 운동 설명은 ACE·ACSM 등 공개된 자료를 근거로 했지만, 개인 상태에 맞는지는 스스로 판단해야 합니다.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

struct DisclaimerView: View {
    var body: some View {
        ScrollView {
            DisclaimerText().padding()
        }
        .appScreen()
        .navigationTitle("면책 고지")
    }
}
