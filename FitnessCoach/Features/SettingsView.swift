import FitCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
#if os(macOS)
import AppKit
#endif

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @State private var authStatus: UNAuthorizationStatus = .notDetermined

    private static let painAreas: [(tag: String, name: String)] = [
        ("shoulder", "어깨"), ("elbow", "팔꿈치"), ("wrist", "손목"), ("neck", "목"),
        ("lower_back", "허리"), ("hip", "고관절"), ("knee", "무릎"), ("ankle", "발목"),
    ]

    private var workoutTime: Binding<Date> {
        Binding(
            get: { Calendar.current.date(from: DateComponents(hour: profile.workoutHour, minute: profile.workoutMinute)) ?? Date() },
            set: {
                let c = Calendar.current.dateComponents([.hour, .minute], from: $0)
                profile.workoutHour = c.hour ?? 19
                profile.workoutMinute = c.minute ?? 0
            }
        )
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            Form {
                Section("프로필") {
                    Stepper("키 \(Fmt.num(profile.heightCm, 0))cm", value: $profile.heightCm, in: 140...210, step: 1)
                }

                Section {
                    Toggle("운동 알림 받기", isOn: $profile.notificationsEnabled)
                    DatePicker("운동 시작 시간", selection: workoutTime, displayedComponents: .hourAndMinute)
                    Stepper(profile.prepMinutesBefore == 0 ? "준비 알림 끔" : "준비 알림: \(profile.prepMinutesBefore)분 전",
                            value: $profile.prepMinutesBefore, in: 0...60, step: 5)
                    Stepper("재알림 간격: \(profile.nagIntervalMinutes)분", value: $profile.nagIntervalMinutes, in: 15...120, step: 15)
                    Stepper("재알림 최대 \(profile.nagMaxCount)번", value: $profile.nagMaxCount, in: 0...6)
                    Stepper("\(profile.quietHour)시 이후 조용히", value: $profile.quietHour, in: 20...24)
                    if authStatus == .denied {
                        Button("알림이 꺼져 있어요 — 설정 앱에서 켜기") { NotificationScheduler.openSystemSettings() }
                    }
                    Button("5초 뒤 테스트 알림 보내기") { NotificationScheduler.sendTest() }
                } header: {
                    Text("알림")
                } footer: {
                    Text("체크리스트를 모두 끝내면 그날 재알림은 자동으로 취소됩니다. 앱을 2주 넘게 열지 않으면 알림이 멈추니 가끔 열어 주세요.")
                }

                Section("휴식 요일") {
                    ForEach(1...7, id: \.self) { w in
                        Toggle(DayKey.weekdayNamesKo[w - 1] + "요일", isOn: Binding(
                            get: { profile.restWeekdays.contains(w) },
                            set: { on in
                                if on { profile.restWeekdays.append(w) } else { profile.restWeekdays.removeAll { $0 == w } }
                            }
                        ))
                    }
                }

                Section {
                    ForEach(Equipment.allCases.filter { $0 != .bodyweight }, id: \.self) { eq in
                        Toggle(eq.nameKo, isOn: Binding(
                            get: { profile.equipment.contains(eq) },
                            set: { on in
                                var s = profile.equipment
                                if on { s.insert(eq) } else { s.remove(eq) }
                                profile.equipment = s
                            }
                        ))
                    }
                } header: {
                    Text("보유 장비")
                } footer: {
                    Text("없는 장비가 필요한 운동은 추천하지 않고 같은 부위의 다른 운동으로 바꿉니다. 내일 루틴부터 적용됩니다(오늘 루틴은 '오늘 운동'에서 다시 만들 수 있어요).")
                }

                Section {
                    ForEach(Self.painAreas, id: \.tag) { area in
                        Toggle(area.name, isOn: Binding(
                            get: { profile.painTags.contains(area.tag) },
                            set: { on in
                                if on { profile.painTags.append(area.tag) } else { profile.painTags.removeAll { $0 == area.tag } }
                            }
                        ))
                    }
                } header: {
                    Text("불편한 부위")
                } footer: {
                    Text("체크한 부위에 부담이 가는 운동을 빼고 추천합니다. 통증이 계속되면 운동을 멈추고 전문가와 상담하세요.")
                }

                SyncSection().id("sync")

                #if os(macOS)
                BackupSection().id("backup")
                #endif

                Section("정보") {
                    NavigationLink("루틴 원칙과 참고 문헌") { SourcesView() }
                    NavigationLink("면책 고지") { DisclaimerView() }
                }
            }
            .formStyle(.grouped)
            .readableList()
            .appScreen()
            .navigationTitle("설정")
            .task { authStatus = await NotificationScheduler.authorizationStatus() }
            .onChange(of: profile.reminderSettings) { _, _ in
                NotificationScheduler.refresh(profile: profile, context)
            }
            .onAppear {
                // 화면 점검용: --scroll-to backup | sync
                if let target = LaunchOption.value("--scroll-to") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { proxy.scrollTo(target, anchor: .top) }
                }
            }
            }
        }
    }
}

/// 기기 연동 — 맥·아이패드가 iCloud Drive의 같은 폴더로 기록을 주고받는다
struct SyncSection: View {
    @Environment(\.modelContext) private var context
    @State private var picking = false
    private let sync = SyncService.shared

    var body: some View {
        Section {
            if let name = sync.folderName {
                LabeledContent("동기화 폴더", value: name == SyncEngine.folderName ? name : "\(name) › \(SyncEngine.folderName)")
                LabeledContent("마지막 동기화", value: sync.lastSyncAt.map(Fmt.dateTime) ?? "아직 없음")
                if sync.peers.isEmpty {
                    Text("아직 다른 기기의 기록이 보이지 않아요. 다른 기기에서도 같은 폴더를 고르세요.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(sync.peers) { p in
                    LabeledContent(p.name, value: "\(Fmt.dateTime(p.exportedAt))에 올림")
                }
                if let path = sync.cloudBackupPath {
                    LabeledContent("iCloud 백업 위치", value: path)
                }
                if !sync.status.isEmpty {
                    Text(sync.status).font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Button(sync.isSyncing ? "동기화 중…" : "지금 동기화", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await sync.sync(context, manual: true) }
                    }
                    .disabled(sync.isSyncing)
                    Button("지금 iCloud에 백업", systemImage: "icloud.and.arrow.up") {
                        Task { await sync.backupToCloudNow(context) }
                    }
                    Button("폴더 바꾸기", systemImage: "folder") { picking = true }
                    Button("연결 끊기", systemImage: "xmark.circle", role: .destructive) { sync.disconnect() }
                }
                .buttonStyle(.borderless)
            } else {
                Text("맥과 아이패드에서 iCloud Drive의 같은 폴더를 고르면 운동·식단·인바디 기록이 서로 합쳐집니다.")
                    .font(.subheadline)
                Button("iCloud Drive 폴더 고르기…", systemImage: "icloud") { picking = true }
                if !sync.status.isEmpty {
                    Text(sync.status).font(.caption).foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("기기 연동 (iCloud Drive)")
        } footer: {
            Text("두 기기 모두 iCloud Drive의 ‘핏코치’ 폴더(또는 그 안의 ‘\(SyncEngine.folderName)’ 폴더)를 고르세요. 기기마다 자기 파일만 쓰고 다른 기기 파일을 읽어 합칩니다. 앱을 열 때·기록을 저장한 3초 뒤·켜져 있는 동안 30초마다·앱을 닫을 때 동기화해요. iCloud가 파일을 옮기는 데 보통 수십 초~몇 분 걸릴 수 있어요. 같은 기록을 두 기기에서 동시에 고치면 나중에 고친 쪽이 남습니다.\n앱을 닫거나 다른 앱으로 넘어갈 때 기록 전체를 ‘핏코치 › \(SyncService.cloudBackupFolderName)’에 기기별로 백업합니다(30분에 한 번까지, 최근 \(SyncService.cloudBackupKeep)개 보관).")
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                do {
                    try sync.connect(folder: url)
                    Task { await sync.sync(context, manual: true) }
                } catch {
                    sync.status = "폴더를 연결하지 못했어요: \(error.localizedDescription)"
                }
            case .failure(let error):
                sync.status = "폴더를 고르지 못했어요: \(error.localizedDescription)"
            }
        }
    }
}

#if os(macOS)
/// 기록 백업·복원·CSV 내보내기 (맥)
struct BackupSection: View {
    @Environment(\.modelContext) private var context
    @State private var items: [BackupService.Item] = []
    @State private var message: String?
    @State private var restoreTarget: BackupService.Item?
    @State private var cloudItems: [SyncService.CloudBackup] = []

    var body: some View {
        Section {
            LabeledContent("자동 백업", value: "하루 한 번 (앱을 열 때) · 최근 \(BackupService.keepAuto)개 보관")
            LabeledContent("마지막 백업", value: items.first.map { "\(Fmt.dateTime($0.date)) · \($0.kind.nameKo)" } ?? "아직 없음")
            HStack {
                Button("지금 백업", systemImage: "externaldrive.badge.plus") { backupNow() }
                Button("백업 폴더 열기", systemImage: "folder") { NSWorkspace.shared.open(BackupService.folder) }
                Button("CSV로 내보내기…", systemImage: "square.and.arrow.up") { exportCSV() }
            }
            Menu("백업에서 복원…") {
                ForEach(items) { i in
                    Button("\(Fmt.dateTime(i.date)) · \(i.kind.nameKo)") { restoreTarget = i }
                }
            }
            .disabled(items.isEmpty)
            if SyncService.shared.isConnected {
                Menu("iCloud Drive 백업에서 복원…") {
                    ForEach(cloudItems) { c in
                        Button("\(Fmt.dateTime(c.date)) · \(c.device)") {
                            do {
                                restoreTarget = try BackupService.importCloudBackup(c.url)
                                items = BackupService.list()
                            } catch {
                                message = "iCloud 백업을 가져오지 못했어요(아직 내려받는 중일 수 있어요): \(error.localizedDescription)"
                            }
                        }
                    }
                }
                .disabled(cloudItems.isEmpty)
            }
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        } header: {
            Text("기록 백업·내보내기")
        } footer: {
            Text("자동 백업은 이 맥의 ‘~/Library/Application Support/FitCoach/Backups’에 저장됩니다. 기기 연동 폴더를 골라 두면 앱을 닫을 때 iCloud Drive ‘핏코치 › \(SyncService.cloudBackupFolderName)’에도 기기별로 백업하므로, 맥이 고장 나도 아이패드나 새 맥에서 되살릴 수 있습니다.")
        }
        .task {
            items = BackupService.list()
            cloudItems = SyncService.shared.cloudBackups()
        }
        .alert("이 백업으로 되돌릴까요?", isPresented: Binding(get: { restoreTarget != nil }, set: { if !$0 { restoreTarget = nil } })) {
            Button("복원하고 다시 열기", role: .destructive) {
                if let t = restoreTarget { restore(t) }
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text("\(restoreTarget.map { Fmt.dateTime($0.date) } ?? "") 백업으로 모든 기록이 바뀝니다. 지금 기록은 ‘복원 전’ 백업으로 따로 남겨 둡니다. 앱이 종료된 뒤 자동으로 다시 열립니다.")
        }
    }

    private func backupNow() {
        try? context.save()
        do {
            let url = try BackupService.makeBackup(.manual)
            message = "백업했습니다: \(url.lastPathComponent)"
        } catch {
            message = error.localizedDescription
        }
        items = BackupService.list()
    }

    private func exportCSV() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "여기에 내보내기"
        panel.message = "CSV 파일 3개(운동기록·인바디·식단)를 저장할 폴더를 고르세요."
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            let urls = try ExportService.write(to: dir, context)
            message = "CSV \(urls.count)개를 저장했습니다."
            NSWorkspace.shared.activateFileViewerSelecting(urls)
        } catch {
            message = "내보내기 실패: \(error.localizedDescription)"
        }
    }

    /// 복원은 저장소가 닫힌 상태에서 해야 하므로: 예약 → 앱 종료 → 다시 열 때 적용
    private func restore(_ item: BackupService.Item) {
        try? context.save()
        BackupService.scheduleRestore(item)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}
#endif

struct SourcesView: View {
    var body: some View {
        let lib = AppContent.library
        List {
            Section("근력 운동 처방") {
                Text(lib.templates.prescriptionNoteKo).font(.footnote)
                ForEach(lib.templates.sources, id: \.name) { sourceRow($0) }
            }
            Section("유산소") {
                ForEach(lib.cardio) { c in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.nameKo).bold()
                        if let a = c.adaptationNoteKo { Text(a).font(.caption).foregroundStyle(.secondary) }
                        ForEach(c.sources, id: \.name) { sourceRow($0) }
                    }
                }
            }
            Section("운동 설명·영상") {
                Text("운동 \(lib.exercises.count)개의 설명은 ACE Exercise Library 원문과 대조했고, 영상은 유튜브에서 제목·채널이 확인된 것만 넣었습니다. 확인된 영상이 없는 운동은 유튜브 검색으로 연결됩니다. 각 운동 화면 아래에 출처가 있습니다.")
                    .font(.footnote)
            }
            Section("명언") {
                Text("'확인된 인용'은 Wikiquote에서 출처가 있는 항목만 넣었고, 나머지는 속담·고사성어로 표시했습니다. 한국어는 앱에서 옮긴 번역입니다.")
                    .font(.footnote)
            }
            Section("체성분 계산") {
                Text("BMI 구간: 대한비만학회 2022 기준 · FFMI: Kouri et al., 1995 · 기초대사량 추정: Katch-McArdle 식 · 내장지방 레벨 기준: InBody 결과지 해석 (10 미만 권장)")
                    .font(.footnote)
            }
        }
        .appScreen()
        .navigationTitle("참고 문헌")
    }

    @ViewBuilder private func sourceRow(_ s: SourceRef) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let u = s.url.flatMap(URL.init(string:)) {
                Link(s.name, destination: u).font(.caption)
            } else {
                Text(s.name).font(.caption)
            }
            if let n = s.note { Text(n).font(.caption2).foregroundStyle(.secondary) }
        }
    }
}
