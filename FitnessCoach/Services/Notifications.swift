import FitCore
import Foundation
import Observation
import os
import SwiftData
import UserNotifications
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// FitCore.NotificationPlanner가 계산한 목록을 실제 iOS 로컬 알림으로 예약한다.
/// 앱을 열 때·설정을 바꿀 때·운동을 끝낼 때마다 우리 알림을 모두 지우고 다시 넣는다(최대 60개).
enum NotificationScheduler {
    static let restTimerId = "rest.timer"
    static let testId = "debug.test"

    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    static func authorizationStatus() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    /// macOS 알림 서버(usernoted)는 한꺼번에 몰려온 요청을 모두 버린다 (시스템 로그: "Too many requests, dropping").
    /// 그래서 이미 같은 시각으로 예약된 알림은 그대로 두고, 새로 필요한 것만 간격을 두고 넣는다.
    /// 로그상 몰린 요청은 분당 십여 개만 받아들여졌다 → 넉넉히 1.5초 간격
    static let addSpacing: Duration = .milliseconds(1500)
    @MainActor private(set) static var reconcileTask: Task<Void, Never>?
    @MainActor private static var reconcileToken = UUID()

    static func reconcile(settings: ReminderSettings, completedDays: Set<DayKey>) async {
        let center = UNUserNotificationCenter.current()
        let plan = NotificationPlanner.plan(now: Date(), settings: settings, completedDays: completedDays)
        let wanted = Dictionary(plan.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var keep = Set<String>()
        var remove: [String] = []
        for r in await center.pendingNotificationRequests() where r.identifier.hasPrefix(NotificationPlanner.idPrefix) {
            if let item = wanted[r.identifier],
               let next = (r.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate(),
               abs(next.timeIntervalSince(item.fireDate)) < 1 {
                keep.insert(r.identifier)
            } else {
                remove.append(r.identifier)
            }
        }
        center.removePendingNotificationRequests(withIdentifiers: remove)

        // 알림 칸이 모자라면 macOS는 새 요청을 받으며 직전 요청을 버린다(로그로 확인).
        // → 먼 날짜부터 넣고 가장 가까운 알림(다음 운동 시간)을 마지막에 넣어, 칸이 적어도 가까운 알림은 남게 한다.
        // → 칸이 모자란 것으로 측정됐으면 하루 동안은 그 개수만큼 가까운 알림만 채운다(수십 개를 넣었다 버려지는 일 방지).
        //   하루가 지나면 다시 전부 넣어 보고 칸 수를 새로 잰다 — 예전 예약이 만료돼 칸이 늘면 저절로 회복.
        let defaults = UserDefaults.standard
        let measured = defaults.object(forKey: capacityKey) as? Int
        let fresh = (defaults.object(forKey: capacityDateKey) as? Date).map { Date().timeIntervalSince($0) < 86_400 } ?? false
        var ordered = plan.sorted { $0.fireDate > $1.fireDate }
        // 칸이 1개뿐이어도 '다음 운동 시작' 알림이 남도록 그것을 맨 마지막에 넣는다
        if let i = ordered.lastIndex(where: { $0.kind == .start }) {
            ordered.append(ordered.remove(at: i))
        }
        let limited = fresh && measured != nil
        if limited, let cap = measured { ordered = Array(ordered.suffix(max(cap, 1))) }
        let toAdd = ordered.filter { !keep.contains($0.id) }
        log.notice("reconcile plan=\(plan.count) keep=\(keep.count) remove=\(remove.count) limited=\(limited) cap=\(measured ?? -1) toAdd=\(toAdd.count) next=\(toAdd.last?.id ?? "-", privacy: .public)")

        // 오늘 운동을 끝냈으면 이미 도착한 재알림도 치운다
        if completedDays.contains(DayKey(Date())) {
            let delivered = await center.deliveredNotifications()
                .map(\.request.identifier)
                .filter { $0.hasPrefix(NotificationPlanner.idPrefix) }
            center.removeDeliveredNotifications(withIdentifiers: delivered)
        }

        for item in toAdd {
            if Task.isCancelled { return }
            let content = UNMutableNotificationContent()
            content.title = item.title
            content.body = item.body
            if item.kind == .start, let q = QuoteProvider.quote(for: item.day, quotes: AppContent.library.quotes) {
                content.body += "\n“\(q.textKo)” — \(q.bylineKo)"
            }
            content.sound = .default
            let comps = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: item.fireDate)
            let request = UNNotificationRequest(
                identifier: item.id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            )
            try? await center.add(request)
            try? await Task.sleep(for: addSpacing)
        }

        // 전부 넣어 본 경우에만 실제로 남은 개수를 잰다
        guard !limited, !toAdd.isEmpty, !Task.isCancelled else { return }
        let kept = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(NotificationPlanner.idPrefix) }.count
        log.notice("reconcile measured kept=\(kept) of \(plan.count)")
        if kept < plan.count {
            defaults.set(kept, forKey: capacityKey)
            defaults.set(Date(), forKey: capacityDateKey)
        } else {
            defaults.removeObject(forKey: capacityKey)
            defaults.removeObject(forKey: capacityDateKey)
        }
    }

    /// `log show --predicate 'subsystem == "com.taemac.fitnesscoach"'` 로 확인
    static let log = Logger(subsystem: "com.taemac.fitnesscoach", category: "notifications")
    private static let capacityKey = "notificationCapacityObserved"
    private static let capacityDateKey = "notificationCapacityObservedAt"

    static func scheduleRestTimer(seconds: Int, label: String) {
        let content = UNMutableNotificationContent()
        content.title = "휴식 끝!"
        content.body = label.isEmpty ? "다음 세트를 시작하세요." : "\(label) 다음 세트를 시작하세요."
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: restTimerId, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(max(seconds, 1)), repeats: false)
        )
        UNUserNotificationCenter.current().add(request)
    }

    static func cancelRestTimer() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [restTimerId])
    }

    static func sendTest(after seconds: Int = 5) {
        let content = UNMutableNotificationContent()
        content.title = "테스트 알림"
        content.body = "알림이 정상적으로 도착했습니다."
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: testId, content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
        ))
    }

    @MainActor
    static func refresh(profile: UserProfile, _ ctx: ModelContext) {
        // 알림 비우기 모드에서는 새로 예약하지 않는다
        if LaunchOption.value("--notification-reset") != nil { return }
        log.notice("refresh requested")
        let settings = profile.reminderSettings
        let done = WorkoutStore.completedDays(ctx)
        // 설정을 연달아 바꾸면 이전 예약 작업은 멈추고 마지막 것만 끝까지 한다
        let token = UUID()
        reconcileToken = token
        reconcileTask?.cancel()
        reconcileTask = Task {
            await reconcile(settings: settings, completedDays: done)
            if reconcileToken == token { reconcileTask = nil }
        }
    }

    @MainActor
    static func openSystemSettings() {
        #if os(iOS)
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            UIApplication.shared.open(url)
        }
        #else
        // 시스템 설정 > 알림
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
        #endif
    }
}

/// 세트 사이 휴식 타이머. 화면 하단 큰 표시 + 끝나면 소리(맥) + 앱을 나가도 알림으로 알려준다.
@Observable
final class RestTimer {
    var endDate: Date?
    /// 진행 막대 계산용 전체 길이(초)
    var totalSeconds: Int = 0
    var label: String = ""
    @ObservationIgnored private var chime: Task<Void, Never>?

    func start(seconds: Int, label: String) {
        self.label = label
        totalSeconds = seconds
        setEnd(Date().addingTimeInterval(TimeInterval(seconds)))
    }

    /// 남은 시간을 늘리거나 줄인다 (±15초 버튼). 1초 이하로 줄면 끝낸다.
    func adjust(by delta: Int, now: Date = Date()) {
        guard let e = endDate, e > now else { return }
        let newEnd = e.addingTimeInterval(TimeInterval(delta))
        guard newEnd.timeIntervalSince(now) > 1 else { cancel(); return }
        totalSeconds = max(totalSeconds + delta, Int(newEnd.timeIntervalSince(now).rounded(.up)))
        setEnd(newEnd)
    }

    func cancel() {
        chime?.cancel()
        endDate = nil
        NotificationScheduler.cancelRestTimer()
    }

    func isRunning(at now: Date) -> Bool {
        guard let e = endDate else { return false }
        return e > now
    }

    /// 남은 비율 (1 → 0)
    func remainingFraction(at now: Date) -> Double {
        guard let e = endDate, totalSeconds > 0 else { return 0 }
        return min(1, max(0, e.timeIntervalSince(now) / Double(totalSeconds)))
    }

    /// 끝난 뒤 10초 동안 '휴식 끝'을 보여 준다
    func justFinished(at now: Date) -> Bool {
        guard let e = endDate else { return false }
        return now >= e && now.timeIntervalSince(e) < 10
    }

    private func setEnd(_ end: Date) {
        endDate = end
        NotificationScheduler.cancelRestTimer()
        #if os(iOS)
        NotificationScheduler.scheduleRestTimer(seconds: Int(end.timeIntervalSinceNow.rounded()), label: label)
        #endif
        // 맥은 소리로만 알린다 — 휴식 알림이 알림 칸을 차지해 다음 운동 알림을 밀어내지 않게
        chime?.cancel()
        chime = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            #if os(macOS)
            NSSound(named: "Glass")?.play()
            #endif
        }
    }
}
