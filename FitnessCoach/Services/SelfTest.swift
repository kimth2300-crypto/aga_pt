import FitCore
import Foundation
import SwiftData
import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#endif

/// `--self-test <결과파일>` 로 실행하면 화면을 띄우지 않고, 앱과 같은 저장 코드로
/// 구동 → 기록 저장 → 재시작 후 복원을 점검하고 종료한다(통과 0, 실패 1).
/// 실제 기록을 건드리지 않도록 임시 저장소를 쓰고, 끝나면 지운다.
enum SelfTest {
    #if os(macOS)
    /// `--render-figures <폴더>`: 모든 운동의 동작 그림을 분할별 PNG로 저장하고 종료한다 (그림 점검용).
    @MainActor
    static func renderFiguresIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--render-figures"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lib = AppContent.library
        for split in SplitDay.allCases {
            let items = lib.exercises.filter { $0.split == split }
            for (page, chunk) in stride(from: 0, to: items.count, by: 10).map({ ($0 / 10, Array(items[$0..<min($0 + 10, items.count)])) }) {
                let sheet = VStack(alignment: .leading, spacing: 14) {
                    ForEach(chunk) { e in
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(e.nameKo)  (\(e.id))").font(.headline)
                            if let fig = ExerciseFigures.figure(for: e.id) {
                                ExerciseFigureStrip(figure: fig, frameHeight: 130)
                            } else {
                                Text("그림 없음").foregroundStyle(.red)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(width: 620)
                .background(Color.white)
                .environment(\.colorScheme, .light)
                let r = ImageRenderer(content: sheet)
                r.scale = 2
                if let cg = r.cgImage {
                    let rep = NSBitmapImageRep(cgImage: cg)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: dir.appending(path: "\(split.rawValue)-\(page + 1).png"))
                }
            }
        }
        exit(0)
    }
    #endif

    /// 앱이 켜져 있을 때 macOS가 앱에 넘겨준 알림 id (AppDelegate.willPresent가 기록) — 알림 점검용
    nonisolated(unsafe) static var presentedIds: [String] = []

    /// `--notification-reset <결과파일>`: 이 앱으로 예약·도착한 알림을 모두 지우고 전후 개수를 기록한 뒤 종료한다.
    /// (예전 서명으로 쌓인 예약이 알림 칸을 차지할 때 비우는 용도. 이 모드에서는 새 예약을 넣지 않는다.)
    static func runNotificationResetIfRequested() {
        guard let out = LaunchOption.value("--notification-reset") else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let pending = await center.pendingNotificationRequests().count
            let delivered = await center.deliveredNotifications().count
            center.removeAllPendingNotificationRequests()
            center.removeAllDeliveredNotifications()
            try? await Task.sleep(for: .seconds(2))
            let after = await center.pendingNotificationRequests().count
            let lines = [
                "before: pending=\(pending) delivered=\(delivered)",
                "after: pending=\(after)",
                "bundle: \(Bundle.main.bundleIdentifier ?? "-") path: \(Bundle.main.bundlePath)",
            ]
            try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    /// `--notification-check <결과파일>`: 앱이 완전히 뜬 뒤 알림 권한을 실제로 요청하고
    /// macOS의 응답(허용/거부/오류 내용)을 그대로 기록한 뒤 종료한다. 추정 대신 확인용.
    static func runNotificationCheckIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--notification-check") else { return }
        let out = i + 1 < args.count ? args[i + 1] : NSTemporaryDirectory() + "fitcoach-notification.txt"
        Task {
            let center = UNUserNotificationCenter.current()
            let before = await center.notificationSettings().authorizationStatus
            var lines = ["before: \(describe(before))"]
            do {
                let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
                lines.append("request: granted=\(granted)")
            } catch {
                let e = error as NSError
                lines.append("request: error domain=\(e.domain) code=\(e.code) \(e.localizedDescription)")
            }
            let after = await center.notificationSettings().authorizationStatus
            lines.append("after: \(describe(after))")
            // 앱이 시작하며 운동 알림을 예약하는 동안은 기다린다 (그 사이에 넣으면 테스트도 몰린 요청으로 취급될 수 있음)
            try? await Task.sleep(for: .seconds(3))
            var waited = 3.0
            while waited < 90, await MainActor.run(body: { NotificationScheduler.reconcileTask != nil }) {
                try? await Task.sleep(for: .milliseconds(500))
                waited += 0.5
            }
            let ours = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(NotificationPlanner.idPrefix) }.sorted()
            lines.append("schedule: waited \(Int(waited))s · pending workout reminders=\(ours.count) \(ours.prefix(5).joined(separator: ", "))")
            // 허용됐으면 실제 알림을 3초 뒤로 예약하고, 알림 센터에 도착했는지 확인한다
            if after == .authorized || after == .provisional {
                let content = UNMutableNotificationContent()
                content.title = "핏코치 알림 점검"
                content.body = "이 알림이 보이면 운동 알림이 정상적으로 옵니다."
                content.sound = .default
                let id = "fitcoach.notification-check"
                let req = UNNotificationRequest(identifier: id, content: content,
                                                trigger: UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false))
                do {
                    try await center.add(req)
                    lines.append("test: scheduled in 3s")
                    // 최대 20초 동안 1초마다: 예약 대기 중인지, 앱에 전달됐는지(willPresent), 알림 센터에 있는지
                    var result = "timeout"
                    for sec in 1...20 {
                        try? await Task.sleep(for: .seconds(1))
                        let pending = await center.pendingNotificationRequests().contains { $0.identifier == id }
                        let delivered = await center.deliveredNotifications().contains { $0.request.identifier == id }
                        let presented = presentedIds.contains(id)
                        result = "\(sec)s pending=\(pending) presented=\(presented) delivered=\(delivered)"
                        if !pending && (presented || delivered) { break }
                    }
                    lines.append("test: \(result)")
                    let s = await center.notificationSettings()
                    lines.append("settings: alert=\(s.alertSetting.rawValue) style=\(s.alertStyle.rawValue) center=\(s.notificationCenterSetting.rawValue) sound=\(s.soundSetting.rawValue)")
                } catch {
                    let e = error as NSError
                    lines.append("test: error domain=\(e.domain) code=\(e.code) \(e.localizedDescription)")
                }
            }
            lines.append("bundle: \(Bundle.main.bundleIdentifier ?? "-") path: \(Bundle.main.bundlePath)")
            try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    private static func describe(_ s: UNAuthorizationStatus) -> String {
        switch s {
        case .notDetermined: "notDetermined(아직 묻지 않음)"
        case .denied: "denied(거부)"
        case .authorized: "authorized(허용)"
        case .provisional: "provisional(조용히 허용)"
        case .ephemeral: "ephemeral"
        @unknown default: "unknown(\(s.rawValue))"
        }
    }

    static func runIfRequested() {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "--self-test") else { return }
        let out = i + 1 < args.count ? args[i + 1] : NSTemporaryDirectory() + "fitcoach-selftest.txt"
        let ok = MainActor.assumeIsolated { run(reportPath: out) }
        exit(ok ? 0 : 1)
    }

    @MainActor
    static func run(reportPath: String) -> Bool {
        var lines: [String] = []
        var failed = 0

        func check(_ name: String, _ cond: Bool, _ detail: String = "") {
            lines.append("\(cond ? "PASS" : "FAIL") \(name)\(detail.isEmpty ? "" : " — \(detail)")")
            if !cond { failed += 1 }
        }

        func finish() -> Bool {
            lines.append(failed == 0 ? "RESULT PASS (\(lines.count)개 항목)" : "RESULT FAIL (\(failed)개 실패)")
            try? lines.joined(separator: "\n").write(toFile: reportPath, atomically: true, encoding: .utf8)
            return failed == 0
        }

        let dir = FileManager.default.temporaryDirectory
            .appending(path: "fitcoach-selftest-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "test.store")

        // 1. 콘텐츠
        let lib = AppContent.library
        check("운동 콘텐츠 불러오기", lib.exercises.count >= 80 && lib.cardio.count == 6 && lib.quotes.count >= 30 && lib.stretching.stretches.count >= 6,
              "운동 \(lib.exercises.count) · 유산소 \(lib.cardio.count) · 스트레칭 \(lib.stretching.stretches.count) · 명언 \(lib.quotes.count)")
        check("콘텐츠 규칙 검사", ContentValidator.validate(lib).isEmpty)

        // 2. 실제 기록 저장 위치
        if let real = DataStore.storeURL {
            let folder = real.deletingLastPathComponent().path
            check("기록 저장 폴더 쓰기 가능", FileManager.default.isWritableFile(atPath: folder), folder)
        }

        let monday = DayKey(string: "2026-09-14")!
        let tuesday = monday.adding(days: 1)
        var doneItems = 0
        var firstWeight = 0.0
        var firstExerciseId = ""

        // 3. 첫 실행 — 입력·기록·저장
        do {
            let container = DataStore.makeContainer(url: url)
            let ctx = container.mainContext
            let p = UserProfile()
            p.disclaimerAcceptedAt = Date()
            ctx.insert(p)

            check("입력 검사: 체지방률 51111% 거부", NumberField.fatPercent.parse("51111").value == nil
                  && NumberField.fatPercent.parse("51111").error != nil)
            check("입력 검사: 체지방률 20.5% 허용", NumberField.fatPercent.parse("20.5").value == 20.5)
            ctx.insert(InBodyRecord(date: monday.date(), weightKg: 75, skeletalMuscleMassKg: 34.2, bodyFatPercent: 20.5))
            try ctx.save()

            guard let s = WorkoutStore.ensureSession(for: monday, profile: p, ctx) else {
                check("월요일 루틴 생성", false)
                return finish()
            }
            check("월요일 루틴 생성", s.split == .push && s.exercises.count == 6 && s.cardioId != nil,
                  "\(s.split.shortKo) · 운동 \(s.exercises.count)개 · 유산소 \(s.cardioId ?? "없음")")
            check("같은 날 다시 열면 같은 루틴", WorkoutStore.ensureSession(for: monday, profile: p, ctx) === s)

            if let first = s.sortedExercises.first, WorkoutStore.canSwap(first, profile: p) {
                let before = first.exerciseId
                WorkoutStore.swap(first, profile: p, ctx)
                check("운동 교체", first.exerciseId != before, "\(before) → \(first.exerciseId)")
            }

            for (i, log) in s.sortedExercises.enumerated() {
                for set in log.sortedSets {
                    set.weightKg = Double(20 + i * 5)
                    set.reps = log.repsMax
                    set.isDone = true
                    set.doneAt = Date()
                }
            }
            check("세트만 끝났을 때는 미완료", WorkoutStore.refreshCompletion(s, ctx) == false && s.completedAt == nil)
            s.cardioDone = true
            check("유산소까지 끝내면 완료", WorkoutStore.refreshCompletion(s, ctx) && s.completedAt != nil)
            doneItems = s.doneItems
            firstExerciseId = s.sortedExercises[0].exerciseId
            firstWeight = s.sortedExercises[0].sortedSets[0].weightKg ?? 0

            // 식단: 닭가슴살(생) 150g + 현미(생쌀) 80g
            check("음식 DB 불러오기", lib.foods.count >= 90, "\(lib.foods.count)개")
            let byEgg = FoodSearch.search("계란", in: lib.foods).first?.nameKo ?? "없음"
            check("음식 검색: '계란' → 달걀", byEgg.hasPrefix("달걀"), byEgg)
            check("음식 검색: 초성 'ㄷㄱㅅ' → 닭가슴살",
                  FoodSearch.search("ㄷㄱㅅ", in: lib.foods).contains { $0.id == "usda_2646170" })
            let brown = FoodSearch.search("현미 생", in: lib.foods).map(\.id)
            check("음식 검색: 여러 단어 '현미 생'", brown.first == "usda_2512380", brown.joined(separator: ", "))
            p.dietTargetKcal = 2000
            if let chicken = AppContent.food("usda_2646170"), let rice = AppContent.food("usda_2512380") {
                ctx.insert(MealEntry(dayKey: monday.string, meal: .lunch, foodId: chicken.id, grams: 150))
                ctx.insert(MealEntry(dayKey: monday.string, meal: .dinner, foodId: rice.id, grams: 80))
                let items = [LoggedFood(food: chicken, grams: 150), LoggedFood(food: rice, grams: 80)]
                let expected = chicken.per100g.kcal * 1.5 + rice.per100g.kcal * 0.8
                let total = DietAdvisor.totals(items).kcal
                check("식단 합계 계산", abs(total - expected) < 0.01, "\(Fmt.num(total, 2)) kcal (손계산 \(Fmt.num(expected, 2)))")
                let ffm = BodyStatus(measurements: [InBodyRecord(date: monday.date(), weightKg: 75, bodyFatPercent: 20.5).measurement],
                                     heightCm: 167)?.fatFreeMassKg
                let targets = DietTargets(kcal: 2000, proteinRangeG: ffm.map { DietPlanner.proteinRange(fatFreeMassKg: $0) },
                                          fiberMinG: DietPlanner.fiberAdequateIntakeMale30to49G)
                let ids = DietAdvisor.suggestions(items: items, targets: targets, foods: lib.foods).map(\.id)
                check("단백질 부족 제안", ids.contains("protein-low"), ids.joined(separator: ", "))

                // 빠른 입력: 점심을 프리셋으로 저장 → 화요일 점심에 적용, 저녁은 '어제와 같게'
                try ctx.save()
                let preset = DietStore.savePreset(name: "평소 점심", day: monday.string, meal: .lunch, ctx)
                check("프리셋 저장", preset?.items.count == 1 && preset?.items.first?.grams == 150)
                if let preset {
                    check("프리셋 적용", DietStore.apply(preset, day: tuesday.string, meal: .lunch, ctx) == 1
                          && DietStore.entries(day: tuesday.string, meal: .lunch, ctx).first?.grams == 150)
                }
                check("어제 저녁 그대로", DietStore.copy(from: monday.string, to: tuesday.string, meal: .dinner, ctx) == 1
                      && DietStore.entries(day: tuesday.string, meal: .dinner, ctx).first?.grams == 80)
                let all = try ctx.fetch(FetchDescriptor<MealEntry>())
                let freq = DietStore.frequent(all, meal: .lunch, catalog: DietStore.catalog(ctx))
                check("자주 먹는 음식 (점심 우선)", freq.first?.foodId == chicken.id && freq.first?.count == 2
                      && freq.first?.lastGrams == 150, freq.map { "\($0.foodId)×\($0.count)" }.joined(separator: ", "))

                // 직접 입력: 밀프랩 1통(350g, 520kcal) + 무게 모르는 보충제(1스쿱 120kcal)
                let prep = CustomFood()
                prep.name = "닭가슴살 현미 도시락"
                prep.kind = .mealPrep
                prep.servingLabel = "1통"
                prep.servingGrams = 350
                (prep.kcal, prep.proteinG, prep.fatG, prep.carbsG, prep.sodiumMg) = (520, 45, 15, 50, 900)
                let scoop = CustomFood()
                scoop.name = "웨이 프로틴"
                scoop.kind = .supplement
                scoop.servingLabel = "1스쿱"
                (scoop.kcal, scoop.proteinG, scoop.fatG, scoop.carbsG) = (120, 24, 1.5, 3)
                ctx.insert(prep)
                ctx.insert(scoop)
                try ctx.save()
                let cat = DietStore.catalog(ctx)
                let prepItem = cat.food(prep.foodItem.id), scoopItem = cat.food(scoop.foodItem.id)
                check("직접 입력 밀프랩 1통 = 입력값", prepItem.map { abs($0.per100g.scaled(toGrams: 350).kcal - 520) < 0.001 } == true
                      && prepItem?.per100g.sodiumMg.map { abs($0 * 3.5 - 900) < 0.001 } == true,
                      prepItem.map { "100g당 \(Fmt.num($0.per100g.kcal, 2))kcal" } ?? "없음")
                check("직접 입력 보충제 2스쿱 (개수 기록)", scoopItem?.countUnitKo == "1스쿱"
                      && scoopItem.map { abs($0.per100g.scaled(toGrams: 2).kcal - 240) < 0.001 } == true)
                ctx.insert(MealEntry(dayKey: tuesday.string, meal: .snack, foodId: scoop.foodItem.id, grams: 2))
                ctx.insert(MealEntry(dayKey: tuesday.string, meal: .lunch, foodId: prep.foodItem.id, grams: 350))
                check("직접 입력 음식은 코치 제안 후보에서 제외",
                      !DietAdvisor.suggestions(items: [LoggedFood(food: rice, grams: 50)], targets: targets, foods: lib.foods)
                        .flatMap(\.foods).contains { $0.food.source == .custom })
                check("기록에 쓴 직접 입력 음식은 삭제 대신 숨김", DietStore.remove(scoop, ctx) && scoop.isArchived
                      && DietStore.catalog(ctx).food(scoop.foodItem.id) != nil
                      && !DietStore.catalog(ctx).pickable.contains { $0.id == scoop.foodItem.id })
            } else {
                check("식단 음식 찾기", false, "usda_2646170 / usda_2512380 없음")
            }
            try ctx.save()
        } catch {
            check("첫 실행 저장", false, "\(error)")
        }

        // 4. 재시작 — 새 컨테이너로 같은 파일을 다시 연다
        do {
            let container = DataStore.makeContainer(url: url)
            let ctx = container.mainContext
            let profiles = try ctx.fetch(FetchDescriptor<UserProfile>())
            check("재시작 후 프로필 유지", profiles.count == 1 && profiles.first?.disclaimerAcceptedAt != nil)
            let records = try ctx.fetch(FetchDescriptor<InBodyRecord>())
            check("재시작 후 인바디 기록 유지",
                  records.count == 1 && records.first?.bodyFatPercent == 20.5 && records.first?.skeletalMuscleMassKg == 34.2)
            let s = WorkoutStore.session(for: monday, ctx)
            check("재시작 후 운동 체크 기록 유지", s?.completedAt != nil && s?.doneItems == doneItems,
                  "체크 \(s?.doneItems ?? 0)/\(doneItems)")
            check("재시작 후 무게 기록 유지", s?.sortedExercises.first?.sortedSets.first?.weightKg == firstWeight,
                  "\(Fmt.num(firstWeight))kg")
            check("완료한 날 집계", WorkoutStore.completedDays(ctx) == [monday])

            if let p = profiles.first {
                let next = WorkoutStore.ensureSession(for: tuesday, profile: p, ctx)
                check("다음 날은 당기기 루틴", next?.split == .pull, next?.split.shortKo ?? "없음")
                let perf = WorkoutStore.lastPerformance(exerciseId: firstExerciseId, before: "2026-09-20", ctx)
                check("지난 무게 불러오기 (다음 목표 계산)", perf?.weightKg == firstWeight && perf?.reachedTop == true)
                let plan = NotificationPlanner.plan(
                    now: Date(), settings: p.reminderSettings, completedDays: WorkoutStore.completedDays(ctx)
                )
                check("알림 일정 계산 (60개 이하)", !plan.isEmpty && plan.count <= NotificationPlanner.budget, "\(plan.count)개")
                check("재시작 후 목표 칼로리 유지", p.dietTargetKcal == 2000)

                let r = ReportStore.report(weekStart: monday, profile: p, ctx)
                let expectedSets = s?.exercises.reduce(0) { $0 + $1.sets.count } ?? -1
                check("주간 리포트: 운동·세트·근육 집계",
                      r.completedWorkouts == 1 && r.plannedWorkouts == 6 && r.doneSets == expectedSets && (r.muscleSets[.chest] ?? 0) > 0,
                      "완료 \(r.completedWorkouts)/\(r.plannedWorkouts) · 세트 \(r.doneSets)/\(expectedSets) · 가슴 \(r.muscleSets[.chest] ?? 0)")
                check("주간 리포트: 식단 기록한 날", r.diet?.loggedDays == 2, "\(r.diet?.loggedDays ?? 0)일")
            }

            // 점진적 과부하: 월요일 첫 운동을 모든 세트 최대 반복으로 끝냈으니 다음엔 한 단계 증량 (맨몸이면 '범위 달성')
            let adv = WorkoutStore.advice(exerciseId: firstExerciseId, before: "2026-09-20", ctx)
            if let inc = AppContent.exercise(firstExerciseId)?.loadIncrementKg {
                check("점진적 과부하: 다음엔 한 단계 증량 + 무게 미리 채움",
                      adv == .increase(fromKg: firstWeight, toKg: firstWeight + inc, percent: inc / firstWeight * 100)
                        && WorkoutStore.startingWeight(exerciseId: firstExerciseId, before: "2026-09-20", ctx) == firstWeight + inc,
                      "\(firstExerciseId) \(Fmt.kg(firstWeight))kg → \(Fmt.kg(firstWeight + inc))kg")
            } else {
                var ok = false
                if case .rangeCompleted = adv { ok = true }
                check("점진적 과부하: 맨몸 운동은 범위 달성", ok, firstExerciseId)
            }
            let meals = try ctx.fetch(FetchDescriptor<MealEntry>())
            check("재시작 후 식단 기록 유지 (월 2 + 화 4)",
                  meals.count == 6 && Set(meals.map(\.grams)) == [150, 80, 2, 350],
                  "\(meals.count)개")
            let customs = try ctx.fetch(FetchDescriptor<CustomFood>())
            check("재시작 후 직접 입력 음식 유지", customs.count == 2
                  && customs.first { $0.name == "닭가슴살 현미 도시락" }?.servingGrams == 350
                  && customs.first { $0.name == "웨이 프로틴" }?.isArchived == true)
            let tueSnack = DietStore.entries(day: tuesday.string, meal: .snack, ctx)
                .compactMap { e in DietStore.catalog(ctx).food(e.foodId).map { $0.per100g.scaled(toGrams: e.grams).kcal } }
            check("재시작 후 숨긴 음식 기록도 계산", tueSnack.count == 1 && abs(tueSnack[0] - 240) < 0.001)
            let presets = try ctx.fetch(FetchDescriptor<MealPreset>())
            check("재시작 후 프리셋 유지", presets.count == 1 && presets.first?.name == "평소 점심"
                  && presets.first?.items.first?.grams == 150)

            // CSV 내보내기
            let mealsCSV = ExportService.mealsCSV(ctx)
            check("CSV 내보내기: 식단 (제목 + 6줄)", mealsCSV.hasPrefix(ExportService.bom) && mealsCSV.split(separator: "\n").count == 7)
            let setCount = try ctx.fetch(FetchDescriptor<SetLog>()).count
            let cardioCount = WorkoutStore.allSessions(ctx).filter { $0.cardioId != nil }.count
            check("CSV 내보내기: 운동 (세트마다 한 줄)",
                  ExportService.workoutsCSV(ctx).split(separator: "\n").count == 1 + setCount + cardioCount, "세트 \(setCount) · 유산소 \(cardioCount)")

            // 백업: 열려 있는 저장소를 한 파일로 복사 → 그 파일로 복원 → 새로 열어 기록 수 확인
            do {
                try ctx.save()
                let snap = dir.appending(path: "backup.store")
                try BackupService.snapshot(of: url, to: snap)
                let restored = dir.appending(path: "restored.store")
                try BackupService.restore(from: snap, to: restored)
                let c2 = DataStore.makeContainer(url: restored)
                let m2 = try c2.mainContext.fetch(FetchDescriptor<MealEntry>()).count
                let s2 = try c2.mainContext.fetch(FetchDescriptor<SetLog>()).count
                let p2 = try c2.mainContext.fetch(FetchDescriptor<UserProfile>()).count
                check("백업 → 복원 후 기록 그대로", m2 == meals.count && s2 == setCount && p2 == 1 && setCount > 0,
                      "식단 \(m2) · 세트 \(s2) · 프로필 \(p2)")
            } catch {
                check("백업 → 복원", false, error.localizedDescription)
            }
        } catch {
            check("재시작 후 읽기", false, "\(error)")
        }

        // 5. 기기 연동 — A(지금까지 쓴 저장소) · B(빈 새 기기) · C(오늘 운동만 열어 본 새 기기)가 임시 폴더 하나로 주고받기
        do {
            let folder = dir.appending(path: "sync", directoryHint: .isDirectory)
            let ca = DataStore.makeContainer(url: url), cb = DataStore.makeContainer(url: dir.appending(path: "b.store"))
            let cc = DataStore.makeContainer(url: dir.appending(path: "c.store"))
            let a = ca.mainContext, b = cb.mainContext, c = cc.mainContext
            func run(_ ctx: ModelContext, _ id: String, _ t: Double) throws -> SyncEngine.Outcome {
                try SyncEngine.runBlocking(ctx, folder: folder, deviceId: id, deviceName: "기기 \(id)",
                                           stateURL: dir.appending(path: "state-\(id).json"),
                                           now: Date(timeIntervalSinceReferenceDate: 800_000_000 + t))
            }
            func count<T: PersistentModel>(_ type: T.Type, _ ctx: ModelContext) -> Int { (try? ctx.fetchCount(FetchDescriptor<T>())) ?? -1 }
            func firstSetWeight(_ ctx: ModelContext) -> Double? {
                WorkoutStore.session(for: monday, ctx)?.sortedExercises.first?.sortedSets.first?.weightKg
            }

            try run(a, "A", 10)
            let r2 = try run(b, "B", 20)
            let bAccepted = try b.fetch(FetchDescriptor<UserProfile>()).first?.disclaimerAcceptedAt
            check("연동: 새 기기가 기록을 모두 받음",
                  count(MealEntry.self, b) == count(MealEntry.self, a) && count(SetLog.self, b) == count(SetLog.self, a)
                    && count(CustomFood.self, b) == 2 && count(MealPreset.self, b) == 1 && count(InBodyRecord.self, b) == 1
                    && bAccepted != nil,
                  "받은 기록 \(r2.applied)건 · 식단 \(count(MealEntry.self, b)) · 세트 \(count(SetLog.self, b))")

            // B에서: 월요일 첫 세트 무게 +2.5kg, 식단 하나 삭제, 인바디 추가
            WorkoutStore.session(for: monday, b)?.sortedExercises.first?.sortedSets.first?.weightKg = firstWeight + 2.5
            if let m = try b.fetch(FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.createdAt)])).first { b.delete(m) }
            b.insert(InBodyRecord(date: monday.adding(days: 7).date(), weightKg: 74.5))
            try b.save()
            try run(b, "B", 30)
            let r4 = try run(a, "A", 40)
            check("연동: B에서 고친 무게·지운 식단·새 인바디가 A에 반영",
                  firstSetWeight(a) == firstWeight + 2.5 && count(MealEntry.self, a) == 5 && count(InBodyRecord.self, a) == 2,
                  "받음 \(r4.applied) · 삭제 \(r4.deleted) · 무게 \(firstSetWeight(a).map { Fmt.kg($0) } ?? "-")kg")

            // C: 새 기기에서 기본 프로필(키 180)을 만들고 월요일 운동을 열어만 봄 → 기존 기록이 이겨야 한다
            let pc = UserProfile()
            pc.heightCm = 180
            pc.disclaimerAcceptedAt = Date()
            c.insert(pc)
            try c.save()
            _ = WorkoutStore.ensureSession(for: monday, profile: pc, c)
            try run(c, "C", 50)
            let cMon = WorkoutStore.session(for: monday, c)
            let cHeight = (try c.fetch(FetchDescriptor<UserProfile>())).first?.heightCm
            check("연동: 새 기기에서 열어만 본 운동·기본 프로필이 기존 기록을 덮지 않음",
                  cMon?.completedAt != nil && firstSetWeight(c) == firstWeight + 2.5 && cHeight == 167 && count(UserProfile.self, c) == 1,
                  "C 월요일 체크 \(cMon?.doneItems ?? 0) · 키 \(cHeight.map { Fmt.num($0, 0) } ?? "-")")

            try run(a, "A", 60)
            let files = ["A", "B", "C"].allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "\($0).json").path) }
            let aHeight = try a.fetch(FetchDescriptor<UserProfile>()).first?.heightCm
            check("연동: 그 뒤에도 A의 기록 유지 + 기기별 파일",
                  WorkoutStore.session(for: monday, a)?.completedAt != nil && firstSetWeight(a) == firstWeight + 2.5
                    && aHeight == 167 && files)
        } catch {
            check("기기 연동", false, "\(error)")
        }

        // 6. 폴더를 다르게 골라도 같은 곳 · 다른 기기 운동이 늦게 들어와도 순서 바로잡기 · 맨몸 대체 · 짧은 버전 · iCloud 백업
        do {
            let icloud = dir.appending(path: "핏코치", directoryHint: .isDirectory)
            let byParent = SyncEngine.syncFolder(forChosen: icloud)
            let bySelf = SyncEngine.syncFolder(forChosen: icloud.appending(path: SyncEngine.folderName, directoryHint: .isDirectory))
            check("연동 폴더: ‘핏코치’를 고르든 ‘핏코치 동기화’를 고르든 같은 폴더", byParent.standardizedFileURL == bySelf.standardizedFileURL,
                  bySelf.path.replacingOccurrences(of: dir.path, with: ""))

            // 예전 버전이 만든 중첩 폴더에 남은 A의 파일도 읽힌다
            let folder = byParent
            let nested = SyncEngine.legacyNestedFolder(folder)
            let ca = DataStore.makeContainer(url: url)
            try SyncEngine.runBlocking(ca.mainContext, folder: nested, deviceId: "A", deviceName: "맥",
                                       stateURL: dir.appending(path: "state-A2.json"))

            // E: 월요일 기록이 없는 새 기기가 다음 주 화요일 루틴을 먼저 열어 둠(→ 밀기) → 연동으로 월요일 밀기 기록이 들어옴 → 당기기로 바로잡힘
            let ce = DataStore.makeContainer(url: dir.appending(path: "e.store"))
            let e = ce.mainContext
            let day2 = monday.adding(days: 8) // A에는 없는 날
            let pe = UserProfile()
            pe.disclaimerAcceptedAt = Date()
            e.insert(pe)
            try e.save()
            guard let tue = WorkoutStore.ensureSession(for: day2, profile: pe, e) else {
                check("화요일 루틴 생성", false)
                return finish()
            }
            let before = tue.split
            let out = try SyncEngine.runBlocking(e, folder: folder, deviceId: "E", deviceName: "아이패드",
                                                 stateURL: dir.appending(path: "state-E.json"))
            let fixed = WorkoutStore.refreshIfStale(tue, profile: pe, e)
            check("연동: 예전 중첩 폴더의 다른 기기 기록도 받음", out.applied > 0 && WorkoutStore.session(for: monday, e)?.completedAt != nil,
                  "받음 \(out.applied)건")
            check("연동: 늦게 들어온 기록으로 시작 전 오늘 루틴 순서 바로잡기", before == .push && fixed && tue.split == .pull,
                  "\(before.shortKo) → \(tue.split.shortKo)")

            // 맨몸운동으로 대체
            let gymCount = tue.exercises.count
            WorkoutStore.switchMode(tue, to: .home, profile: pe, e)
            let homeIds = tue.sortedExercises.map(\.exerciseId)
            let allBodyweight = homeIds.allSatisfy { AppContent.exercise($0)?.isBodyweightOnly == true }
            let homeSlots = AppContent.library.homeTemplate(for: .pull)?.slots.count ?? -1
            check("맨몸 대체: 모두 맨몸 운동 + 맨몸 서킷 유산소",
                  tue.mode == .home && allBodyweight && homeIds.count == homeSlots && tue.cardioId == "home_hict_2rounds",
                  homeIds.joined(separator: ", "))
            check("맨몸 대체: 교체 후보도 맨몸 운동만",
                  tue.sortedExercises.allSatisfy { log in
                      AppContent.generator.candidates(split: .pull, slotId: log.slotId, options: pe.generatorOptions, mode: .home)
                          .allSatisfy(\.isBodyweightOnly)
                  })

            WorkoutStore.setShort(tue, true, profile: pe, e)
            let shortMin = WorkoutStore.estimatedMinutes(tue, mode: .home, short: true, profile: pe)
            check("짧은 버전: 운동 3개 이하 · 최소 세트 · 1바퀴 서킷",
                  tue.isShort && tue.exercises.count <= RoutineGenerator.shortExerciseCount && tue.cardioId == "home_hict_1round",
                  "운동 \(tue.exercises.count)개 · 약 \(shortMin)분")

            // 한 세트 체크 → 바꾸기 막힘 → 다시 열어도 유지 → 다른 기기로 넘어감
            tue.sortedExercises.first?.sortedSets.first?.isDone = true
            try e.save()
            WorkoutStore.switchMode(tue, to: .gym, profile: pe, e)
            check("시작한 뒤에는 루틴 종류를 바꾸지 않음", tue.mode == .home && tue.isShort)

            let ce2 = DataStore.makeContainer(url: dir.appending(path: "e.store"))
            let tue2 = WorkoutStore.session(for: day2, ce2.mainContext)
            check("재시작 후 맨몸·짧은 버전 유지", tue2?.mode == .home && tue2?.isShort == true)

            try SyncEngine.runBlocking(e, folder: folder, deviceId: "E", deviceName: "아이패드", stateURL: dir.appending(path: "state-E.json"))
            let cg = DataStore.makeContainer(url: dir.appending(path: "g.store"))
            try SyncEngine.runBlocking(cg.mainContext, folder: folder, deviceId: "G", deviceName: "맥2",
                                       stateURL: dir.appending(path: "state-G.json"))
            let gTue = WorkoutStore.session(for: day2, cg.mainContext)
            check("연동: 맨몸·짧은 버전 표시가 다른 기기로 넘어감", gTue?.mode == .home && gTue?.isShort == true)

            // 체크를 모두 해제한 것도 전달 (예전: '열어 보기만 한 날'로 취급돼 다른 기기의 체크가 되살아남)
            tue.sortedExercises.first?.sortedSets.first?.isDone = false
            WorkoutStore.refreshCompletion(tue, e)
            try SyncEngine.runBlocking(e, folder: folder, deviceId: "E", deviceName: "아이패드", stateURL: dir.appending(path: "state-E.json"),
                                       now: Date().addingTimeInterval(5))
            try SyncEngine.runBlocking(cg.mainContext, folder: folder, deviceId: "G", deviceName: "맥2",
                                       stateURL: dir.appending(path: "state-G.json"), now: Date().addingTimeInterval(6))
            check("연동: 체크를 모두 해제한 것도 다른 기기에 반영",
                  WorkoutStore.session(for: day2, cg.mainContext)?.doneItems == 0 && tue.doneItems == 0,
                  "다른 기기 체크 \(WorkoutStore.session(for: day2, cg.mainContext)?.doneItems ?? -1)개")

            // 시작 전에 맨몸으로만 바꾼 날도 전달
            let day3 = day2.adding(days: 2)
            if let t3 = WorkoutStore.ensureSession(for: day3, profile: pe, e) {
                WorkoutStore.switchMode(t3, to: .home, profile: pe, e)
                try SyncEngine.runBlocking(e, folder: folder, deviceId: "E", deviceName: "아이패드", stateURL: dir.appending(path: "state-E.json"),
                                           now: Date().addingTimeInterval(7))
                try SyncEngine.runBlocking(cg.mainContext, folder: folder, deviceId: "G", deviceName: "맥2",
                                           stateURL: dir.appending(path: "state-G.json"), now: Date().addingTimeInterval(8))
                let g3 = WorkoutStore.session(for: day3, cg.mainContext)
                check("연동: 세트 체크 전 ‘맨몸운동으로 대체’만 해도 다른 기기에 반영", g3?.mode == .home && t3.isStarted == false,
                      "다른 기기 \(g3?.mode.nameKo ?? "없음")")
            }

            // 헬스장 루틴으로 되돌리기 (시작 전인 다른 날)
            let wed = day2.adding(days: 1)
            if let w = WorkoutStore.ensureSession(for: wed, profile: pe, e) {
                let gymIds = w.sortedExercises.map(\.exerciseId)
                WorkoutStore.switchMode(w, to: .home, profile: pe, e)
                WorkoutStore.switchMode(w, to: .gym, profile: pe, e)
                check("헬스장 루틴으로 되돌리기: 원래 루틴 그대로", w.mode == .gym && w.sortedExercises.map(\.exerciseId) == gymIds
                      && w.cardioId.flatMap(AppContent.library.cardio(id:))?.equipment != .bodyweight,
                      "\(w.split.shortKo) 운동 \(gymIds.count)개 (헬스장 \(gymCount)개)")
            }

            // 마무리 스트레칭 + 하루 기록 표시
            if let w2 = WorkoutStore.session(for: wed, e) {
                let routine = AppContent.library.stretchRoutine(for: w2.split)
                WorkoutStore.setStretchDone(w2, true, e)
                check("스트레칭: 분할에 맞는 동작 + 체크 저장",
                      routine.count >= 3 && w2.stretchDone && routine.allSatisfy { !$0.stepsKo.isEmpty },
                      routine.map(\.nameKo).joined(separator: ", "))

                // 세트를 하나도 체크하지 않은 날: 기본은 '안 한 날', '운동함'으로 표시하면 집계에 포함
                let before = WorkoutStore.completedDays(e).count
                WorkoutStore.setDayStatus(w2, .didWorkout, e)
                let after = WorkoutStore.completedDays(e).count
                WorkoutStore.setDayStatus(w2, .rested, e)
                let rested = WorkoutStore.completedDays(e).count
                check("하루 기록: ‘운동함’은 집계에 포함, ‘쉬었음’은 제외",
                      w2.doneItems == 0 && after == before + 1 && rested == before,
                      "완료일 \(before) → 운동함 \(after) → 쉬었음 \(rested)")

                // 다른 기기로도 전달
                try SyncEngine.runBlocking(e, folder: folder, deviceId: "E", deviceName: "아이패드",
                                           stateURL: dir.appending(path: "state-E.json"), now: Date().addingTimeInterval(9))
                try SyncEngine.runBlocking(cg.mainContext, folder: folder, deviceId: "G", deviceName: "맥2",
                                           stateURL: dir.appending(path: "state-G.json"), now: Date().addingTimeInterval(10))
                let gWed = WorkoutStore.session(for: wed, cg.mainContext)
                check("연동: 스트레칭 체크·하루 표시가 다른 기기로 넘어감",
                      gWed?.stretchDone == true && gWed?.dayStatus == .rested,
                      "\(gWed?.dayStatus.nameKo ?? "없음")")
            }

            // 루틴 밖 운동 기록 (집에서 한 철봉 풀업)
            let extraDay = day2.adding(days: 3)
            if let log = WorkoutStore.addExtra(exerciseId: "pull_up", sets: 3, profile: pe, day: extraDay, e) {
                let sess = WorkoutStore.session(for: extraDay, e)
                for set in log.sortedSets {
                    set.reps = 8
                    set.isDone = true
                }
                try e.save()
                check("빠른 기록: 루틴 밖 운동이 그날 기록에 들어감",
                      log.slotId == WorkoutStore.extraSlotId && sess?.sortedExercises.contains(where: { $0.exerciseId == "pull_up" }) == true
                        && log.sortedSets.count == 3,
                      "\(extraDay.string) · 세트 \(log.sortedSets.count)")

                // 주간 세트 목표에 합산되는지
                let r = ReportStore.report(weekStart: WeeklyReport.weekStart(containing: extraDay), profile: pe, e)
                let backDone = r.setProgress.first { $0.group == .back }?.done ?? 0
                check("빠른 기록: 이번 주 ‘등’ 세트 목표에 합산", backDone >= 3,
                      "등 \(backDone)/\(r.setProgress.first { $0.group == .back }?.target ?? 0)세트")

                // 루틴을 다시 만들어도 직접 추가한 운동은 남는다
                if let sess { WorkoutStore.regenerate(sess, profile: pe, e) }
                check("빠른 기록: 루틴을 다시 만들어도 남음",
                      WorkoutStore.session(for: extraDay, e)?.sortedExercises.contains { $0.exerciseId == "pull_up" } == true)
            } else {
                check("빠른 기록", false, "추가 실패")
            }

            // 노력 수준 안내
            let pullGuide = AppContent.exercise("pull_up").map { EffortGuide.of($0, targetRIR: 2) }
            let benchGuide = AppContent.exercise("bb_bench_press").map { EffortGuide.of($0, targetRIR: 2) }
            check("노력 수준: 체중 고정 운동은 ‘더 못 할 때까지’, 무게 운동은 ‘여유 남기기’",
                  pullGuide == .toFailure && benchGuide == .leaveReps(2),
                  "풀업 \(pullGuide?.shortKo ?? "-") · 벤치 \(benchGuide?.shortKo ?? "-")")

            // 맨몸 루틴은 장비를 모두 가지고 있어도 맨몸 운동만
            let allEquip = AppContent.generator.plan(split: .pull, rotationIndex: 0,
                                                     options: GeneratorOptions(equipment: Set(Equipment.allCases)), mode: .home)
            check("맨몸 대체: 장비를 다 가지고 있어도 맨몸 운동만",
                  allEquip.exercises.allSatisfy { AppContent.exercise($0.exerciseId)?.isBodyweightOnly == true },
                  allEquip.exercises.map(\.exerciseId).joined(separator: ", "))

            // 분할 순서: '운동함'으로 표시한 날도 다음 분할로 넘어간다
            let markDay = extraDay.adding(days: 7)
            if let ms = WorkoutStore.ensureSession(for: markDay, profile: pe, ignoreRestDay: true, e) {
                let todaySplit = ms.split
                WorkoutStore.setDayStatus(ms, .didWorkout, e)
                let nextDay = markDay.adding(days: 1)
                let next = WorkoutStore.assignment(for: nextDay, profile: pe, ignoreRestDay: true, e)
                var nextSplit: SplitDay?
                if case .train(let sp, _) = next { nextSplit = sp }
                check("분할 순서: ‘운동함’ 표시도 다음 분할로 넘어감", nextSplit == todaySplit.next,
                      "\(todaySplit.shortKo) → \(nextSplit?.shortKo ?? "없음")")
            }

            // iCloud 백업: 한 파일짜리 사본 + 최근 20개만
            let backupDir = SyncService.cloudBackupFolder(forChosen: icloud, deviceName: "맥", deviceId: "ABCDEF")
            var last: URL?
            for i in 0..<(SyncService.cloudBackupKeep + 2) {
                last = try SyncService.writeCloudBackup(store: dir.appending(path: "e.store"), to: backupDir,
                                                        now: Date(timeIntervalSinceReferenceDate: 800_000_000 + Double(i)))
            }
            let kept = (try? FileManager.default.contentsOfDirectory(atPath: backupDir.path))?.filter { $0.hasSuffix(".store") }.count ?? 0
            let restored = DataStore.makeContainer(url: last!)
            let rTue = WorkoutStore.session(for: day2, restored.mainContext)
            check("iCloud 백업: ‘핏코치 백업/기기’에 사본 · 최근 \(SyncService.cloudBackupKeep)개 보관 · 열면 기록 그대로",
                  kept == SyncService.cloudBackupKeep && rTue?.mode == .home && backupDir.path.contains("핏코치/핏코치 백업/"),
                  "보관 \(kept)개")
        } catch {
            check("맨몸 대체·연동 폴더·iCloud 백업", false, "\(error)")
        }
        return finish()
    }
}
