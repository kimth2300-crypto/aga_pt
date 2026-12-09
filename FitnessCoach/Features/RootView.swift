import FitCore
import SwiftData
import SwiftUI

enum AppTab: String, Hashable, CaseIterable {
    case home, workout, diet, history, settings

    var title: String {
        switch self {
        case .home: "홈"
        case .workout: "오늘 운동"
        case .diet: "식단"
        case .history: "기록"
        case .settings: "설정"
        }
    }

    var icon: String {
        switch self {
        case .home: "house.fill"
        case .workout: "figure.strengthtraining.traditional"
        case .diet: "fork.knife"
        case .history: "chart.line.uptrend.xyaxis"
        case .settings: "gearshape"
        }
    }

    /// `--tab settings` 처럼 실행하면 그 화면으로 시작한다 (화면 점검용)
    static var launchDefault: AppTab {
        LaunchOption.value("--tab").flatMap(AppTab.init(rawValue:)) ?? .home
    }
}

/// 화면 점검용 실행 인자 (예: `--tab diet --add-food breakfast --food-query 닭가슴`)
enum LaunchOption {
    static func value(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Query private var profiles: [UserProfile]

    var body: some View {
        Group {
            if let p = profiles.first, p.disclaimerAcceptedAt != nil {
                MainTabView(profile: p)
            } else {
                OnboardingView()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // 앱에 들어올 때마다 알림 일정을 다시 채운다 (2주 창 유지)
            if phase == .active, let p = profiles.first, p.disclaimerAcceptedAt != nil {
                NotificationScheduler.refresh(profile: p, context)
            }
            // 기기 연동: 앱으로 돌아오면 받고, 떠날 때 올린다
            if phase == .active { Task { await SyncService.shared.sync(context) } }
            if phase == .background { SyncService.shared.syncOnLeave(context) }
        }
        .task {
            // 화면 점검용: --review-profile 1 로 실행하면(프로필이 없을 때만) 고지 동의만 한 기본 프로필을 만들어 바로 본 화면으로
            if LaunchOption.value("--review-profile") != nil, profiles.isEmpty {
                let p = UserProfile()
                p.disclaimerAcceptedAt = Date()
                p.restWeekdays = [] // 점검용: 어느 요일에 실행해도 오늘 운동 화면이 보이도록
                context.insert(p)
                try? context.save()
            }
        }
        .task {
            // 기기 연동: 시작할 때 한 번, 이 기기에서 저장하면 3초 뒤, 켜져 있는 동안 30초마다 다른 기기 확인
            SyncService.shared.watchLocalChanges(context)
            await SyncService.shared.sync(context, manual: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await SyncService.shared.sync(context)
            }
        }
        .task(id: profiles.first?.disclaimerAcceptedAt) {
            // 실행 방법에 따라 처음부터 '활성' 상태면 위의 변화 알림이 오지 않는다 → 시작할 때 한 번은 꼭 채운다
            if let p = profiles.first, p.disclaimerAcceptedAt != nil {
                NotificationScheduler.refresh(profile: p, context)
            }
        }
    }
}

struct MainTabView: View {
    @Bindable var profile: UserProfile
    @State private var tab: AppTab = AppTab.launchDefault
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        #if os(macOS)
        sidebar
        #else
        // 아이패드(넓은 화면): 맥과 같은 사이드바 · 아이폰: 아래 탭
        Group {
            if sizeClass == .regular { sidebar } else { tabs }
        }
        .environment(\.wideLayout, sizeClass == .regular)
        #endif
    }

    /// 왼쪽 사이드바. 위쪽 탭 막대가 화면 내용을 가리지 않는다.
    private var sidebar: some View {
        NavigationSplitView {
            List(AppTab.allCases, id: \.self, selection: Binding(get: { tab }, set: { if let t = $0 { tab = t } })) { t in
                Label(t.title, systemImage: t.icon).tag(t)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 240)
            .scrollContentBackground(.hidden)
            .background(Theme.backgroundTop.ignoresSafeArea())
        } detail: {
            screen(tab)
        }
    }

    #if os(iOS)
    private var tabs: some View {
        TabView(selection: $tab) {
            ForEach(AppTab.allCases, id: \.self) { t in
                screen(t)
                    .tabItem { Label(t.title, systemImage: t.icon) }
                    .tag(t)
            }
        }
    }
    #endif

    @ViewBuilder private func screen(_ t: AppTab) -> some View {
        switch t {
        case .home: HomeView(profile: profile, tab: $tab)
        case .workout: TodayWorkoutView(profile: profile)
        case .diet: DietView(profile: profile)
        case .history: HistoryView()
        case .settings: SettingsView(profile: profile)
        }
    }
}

// MARK: - 공통 표시 도우미

enum Fmt {
    static func num(_ v: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", v) }

    static func signed(_ v: Double, _ digits: Int = 1) -> String {
        (v > 0 ? "+" : "") + String(format: "%.\(digits)f", v)
    }

    static func date(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 (E)"
        return f.string(from: d)
    }

    static func time(_ h: Int, _ m: Int) -> String { String(format: "%d:%02d", h, m) }

    /// 9/14(월)
    static func shortDate(_ d: DayKey) -> String { "\(d.month)/\(d.day)(\(d.weekdayNameKo()))" }

    /// 9월 14일 13:05
    static func dateTime(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ko_KR")
        f.dateFormat = "M월 d일 HH:mm"
        return f.string(from: d)
    }

    /// 무게: 42.5 → "42.5", 21.25 → "21.25", 40 → "40"
    static func kg(_ v: Double) -> String {
        let r = (v * 100).rounded() / 100
        if r == r.rounded() { return String(Int(r)) }
        return (r * 10).rounded() == r * 10 ? String(format: "%.1f", r) : String(format: "%.2f", r)
    }

    /// 정수면 소수점 없이
    static func amount(_ v: Double) -> String { v.rounded() == v ? String(Int(v)) : String(format: "%.1f", v) }

    /// 기록한 양 표시: 개수 단위(영양제 1정 등)면 "2 × 1정", 아니면 "150g"
    static func portion(_ grams: Double, _ food: FoodItem) -> String {
        if let unit = food.countUnitKo { return "\(amount(grams)) × \(unit)" }
        return "\(num(grams, 0))g"
    }
}

/// 넓은 화면(맥·아이패드)인지 — 운동 카드 2열, 큰 휴식 타이머, 글 폭 제한 등에 쓴다
private struct WideLayoutKey: EnvironmentKey {
    static let defaultValue: Bool = {
        #if os(macOS)
        true
        #else
        false
        #endif
    }()
}

extension EnvironmentValues {
    var wideLayout: Bool {
        get { self[WideLayoutKey.self] }
        set { self[WideLayoutKey.self] = newValue }
    }
}

private struct ReadableWidth: ViewModifier {
    @Environment(\.wideLayout) private var wide
    let max: CGFloat

    func body(content: Content) -> some View {
        if wide {
            content.frame(maxWidth: max).frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

private struct ReadableList: ViewModifier {
    @Environment(\.wideLayout) private var wide
    let max: CGFloat

    func body(content: Content) -> some View {
        if wide {
            GeometryReader { geo in
                // 화면이 글 폭보다 충분히 넓을 때만 가운데로 모은다 (아이패드 세로처럼 좁으면 시스템 기본 여백 그대로)
                if geo.size.width > max + 80 {
                    content.contentMargins(.horizontal, (geo.size.width - max) / 2, for: .scrollContent)
                } else {
                    content
                }
            }
        } else {
            content
        }
    }
}

extension View {
    /// 맥·아이패드의 넓은 화면에서 글줄이 너무 길어지지 않도록 가운데 정렬된 폭으로 제한한다. 아이폰은 그대로.
    func readableWidth(_ max: CGFloat = 760) -> some View {
        modifier(ReadableWidth(max: max))
    }

    /// 목록·폼 화면용: 스크롤 영역은 창 전체 폭 그대로 두고 내용만 가운데 폭으로
    /// (목록 자체를 좁히면 맥 제목 막대 뒤에 목록 폭만 한 옅은 사각형이 생긴다)
    func readableList(_ max: CGFloat = 760) -> some View {
        modifier(ReadableList(max: max))
    }

    /// 아이폰은 소수점 숫자 키패드, 맥은 일반 키보드
    func decimalKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    /// 아이폰은 정수 숫자 키패드, 맥은 일반 키보드
    func numberKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }
}

/// 숫자 입력 검사. 오타(예: 51111%)가 기록·그래프를 망치지 않게, 사람이 가질 수 있는 범위만 받는다.
/// 범위는 입력 실수를 거르기 위한 넉넉한 값이며 건강 기준이 아니다.
struct NumberField {
    let name: String
    let range: ClosedRange<Double>
    let unit: String

    static let weight = NumberField(name: "체중", range: 30...250, unit: "kg")
    static let smm = NumberField(name: "골격근량", range: 10...80, unit: "kg")
    static let fatMass = NumberField(name: "체지방량", range: 1...150, unit: "kg")
    static let fatPercent = NumberField(name: "체지방률", range: 2...70, unit: "%")
    static let bmr = NumberField(name: "기초대사량", range: 800...4000, unit: "kcal")
    static let visceral = NumberField(name: "내장지방 레벨", range: 1...30, unit: "")
    static let kcalTarget = NumberField(name: "목표 칼로리", range: 1000...5000, unit: "kcal")
    static let grams = NumberField(name: "양", range: 1...3000, unit: "g")
    static let servings = NumberField(name: "회량", range: 0.1...20, unit: "회")
    static let foodKcal = NumberField(name: "칼로리", range: 0...5000, unit: "kcal")
    static let macroG = NumberField(name: "영양소", range: 0...1000, unit: "g")
    static let sodiumMg = NumberField(name: "나트륨", range: 0...20000, unit: "mg")
    static let servingWeight = NumberField(name: "1회분 무게", range: 1...3000, unit: "g")

    /// 필수 칸: 비어 있으면 오류
    func required(_ text: String) -> (value: Double?, error: String?) {
        text.trimmingCharacters(in: .whitespaces).isEmpty ? (nil, "\(name): 꼭 입력해 주세요 (없으면 0)") : parse(text)
    }

    /// 빈 칸 → nil(문제 없음), 숫자가 아니거나 범위 밖 → 오류 문구
    func parse(_ text: String) -> (value: Double?, error: String?) {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        if t.isEmpty { return (nil, nil) }
        guard let v = Double(t) else { return (nil, "\(name): 숫자만 입력하세요") }
        guard range.contains(v) else {
            return (nil, "\(name): \(Fmt.num(range.lowerBound, 0))~\(Fmt.num(range.upperBound, 0))\(unit) 사이로 입력하세요")
        }
        return (v, nil)
    }
}

struct Card<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let systemImage {
                    // 파스텔 그라데이션 둥근 아이콘 배지
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 30, height: 30)
                        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                Text(title).font(.headline).foregroundStyle(Theme.ink)
            }
            content
        }
        .pastelCard()
    }
}
