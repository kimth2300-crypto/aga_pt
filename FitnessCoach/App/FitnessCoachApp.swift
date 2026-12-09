import SwiftData
import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#endif

@main
struct FitnessCoachApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif
    @State private var restTimer = RestTimer()
    private let container: ModelContainer

    init() {
        SelfTest.runIfRequested() // --self-test 인자가 있으면 점검 후 여기서 종료
        #if os(macOS)
        MainActor.assumeIsolated { SelfTest.renderFiguresIfRequested() } // --render-figures <폴더>
        #endif
        BackupService.prepareOnLaunch() // 예약된 복원 적용 + 하루 한 번 자동 백업 (저장소를 열기 전)
        container = DataStore.makeContainer()
        DataStore.shared = container
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(restTimer)
                // 디자인: 둥근 San Francisco(SF Pro Rounded) · 파스텔 블루 강조색 · 밝은 파스텔 화면 · 둥근 버튼
                .fontDesign(.rounded)
                .tint(Theme.accent)
                .preferredColorScheme(.light)
                .buttonBorderShape(.capsule)
            #if os(macOS)
                .frame(minWidth: 760, minHeight: 560)
            #endif
        }
        .modelContainer(container)
        #if os(macOS)
        // 맥북 화면(메뉴 막대·Dock 제외)에 들어가는 크기
        .defaultSize(width: 1100, height: 780)
        #endif
    }
}

/// 기록 저장소 (SwiftData)
enum DataStore {
    static let schema = Schema([
        UserProfile.self, InBodyRecord.self, WorkoutSession.self, ExerciseLog.self, SetLog.self, MealEntry.self, MealPreset.self, CustomFood.self,
    ])

    /// ⚠️ 맥 앱은 샌드박스 없이 실행되므로 SwiftData 기본 위치(~/Library/Application Support/default.store)를
    /// 다른 앱과 같이 쓰게 될 수 있다. 전용 폴더에 저장한다. 아이폰은 앱마다 분리돼 있어 기본 위치를 쓴다.
    /// 앱 종료 처리(맥)에서 쓰는 앱 저장소
    nonisolated(unsafe) static var shared: ModelContainer?

    static var storeURL: URL? {
        #if os(macOS)
        let dir = URL.applicationSupportDirectory.appending(path: "FitCoach", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "FitCoach.store")
        #else
        return nil
        #endif
    }

    static func makeContainer(url: URL? = storeURL) -> ModelContainer {
        let config = url.map { ModelConfiguration(schema: schema, url: $0) } ?? ModelConfiguration(schema: schema)
        do {
            return try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("기록 저장소를 열 수 없습니다: \(error)")
        }
    }
}

#if os(iOS)
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // 앱을 보고 있을 때도 배너를 띄운다 (휴식 타이머 종료 등)
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
#else
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        SelfTest.runNotificationCheckIfRequested() // --notification-check 일 때만 동작
        SelfTest.runNotificationResetIfRequested() // --notification-reset 일 때만 동작
    }

    // 창을 닫으면 앱도 종료한다. 예약된 알림은 앱이 꺼져 있어도 macOS가 보낸다.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // 맥은 창을 닫으면 바로 종료되므로, 끝나기 직전에 동기화 + iCloud Drive 백업
    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let c = DataStore.shared else { return }
            SyncService.shared.finishOnQuit(c.mainContext)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        SelfTest.presentedIds.append(notification.request.identifier)
        return [.banner, .sound, .list]
    }
}
#endif
