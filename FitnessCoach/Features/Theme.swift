import SwiftUI

/// 앱 전체 디자인 — 파스텔 하늘색 배경, 흰 둥근 카드, 둥근 San Francisco 글꼴(SF Pro Rounded)
enum Theme {
    /// 강조색 (버튼·선택·진행 표시)
    static let accent = Color(red: 0.36, green: 0.55, blue: 0.95)
    static let accentSoft = Color(red: 0.56, green: 0.72, blue: 1.0)
    static let sky = Color(red: 0.45, green: 0.78, blue: 0.98)
    static let lavender = Color(red: 0.66, green: 0.62, blue: 0.98)
    static let ink = Color(red: 0.16, green: 0.22, blue: 0.38)

    static let backgroundTop = Color(red: 0.89, green: 0.94, blue: 1.0)
    static let backgroundBottom = Color(red: 0.96, green: 0.98, blue: 1.0)
    static let card = Color.white
    /// 그림 칸·입력 칸처럼 카드 안에서 한 번 더 구분하는 옅은 하늘색
    static let tint = Color(red: 0.93, green: 0.96, blue: 1.0)
    static let shadow = Color(red: 0.30, green: 0.45, blue: 0.85).opacity(0.12)

    static let cardRadius: CGFloat = 22

    /// 머리 카드용 파스텔 블루 그라데이션
    static let hero = LinearGradient(
        colors: [Color(red: 0.47, green: 0.62, blue: 0.97), Color(red: 0.60, green: 0.78, blue: 1.0), Color(red: 0.62, green: 0.86, blue: 0.99)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    static let background = LinearGradient(colors: [backgroundTop, backgroundBottom], startPoint: .top, endPoint: .bottom)
}

/// 새 OS(26 이상)는 목록 위쪽에 스크롤 가장자리 효과를 그리는데, 가운데로 좁힌 목록에서는 옅은 사각형으로 떠 보여 끈다
private struct HideTopScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, macOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}

extension View {
    /// 화면 바탕: 파스텔 그라데이션 (목록·폼의 회색 기본 바탕은 숨긴다)
    func appScreen() -> some View {
        scrollContentBackground(.hidden)
            .modifier(HideTopScrollEdge())
            .background(Theme.background.ignoresSafeArea())
    }

    /// 파스텔 블루 그라데이션 머리 카드 (흰 글씨)
    func heroCard(padding: CGFloat = 18) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white)
            .tint(.white)
            .background(Theme.hero, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: Theme.accent.opacity(0.28), radius: 14, y: 6)
    }

    /// 흰 둥근 카드 + 은은한 푸른 그림자
    func pastelCard(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .shadow(color: Theme.shadow, radius: 12, y: 5)
    }
}
