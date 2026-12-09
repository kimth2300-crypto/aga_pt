import Foundation

/// 음식 검색 — 한글 초성, 여러 단어, 다른 이름(계란↔달걀 등), 영문 이름을 지원한다.
public enum FoodSearch {
    /// 같은 음식을 부르는 다른 이름 (번들 DB 이름에 맞춤)
    static let synonyms: [String: [String]] = [
        "계란": ["달걀"], "달걀": ["계란"],
        "요구르트": ["요거트"], "요거트": ["요구르트"],
        "오트밀": ["귀리"], "귀리": ["오트밀"],
        "쇠고기": ["소고기"], "소고기": ["쇠고기"],
        "쌀": ["미"], "밥": ["미"],
        "치즈": ["cheese"], "우유": ["milk"],
        "프로틴": ["단백질", "protein"],
    ]

    static let initials: [Character] = ["ㄱ", "ㄲ", "ㄴ", "ㄷ", "ㄸ", "ㄹ", "ㅁ", "ㅂ", "ㅃ", "ㅅ", "ㅆ", "ㅇ", "ㅈ", "ㅉ", "ㅊ", "ㅋ", "ㅌ", "ㅍ", "ㅎ"]

    /// 한글 음절의 초성만 뽑는다 ("닭가슴살" → "ㄷㄱㅅㅅ"). 한글이 아닌 글자는 그대로.
    public static func choseong(_ s: String) -> String {
        String(s.unicodeScalars.map { u -> Character in
            guard (0xAC00...0xD7A3).contains(u.value) else { return Character(u) }
            return initials[Int((u.value - 0xAC00) / 588)]
        })
    }

    static func isChoseongOnly(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { initials.contains($0) }
    }

    /// 비교용: 소문자, 공백·괄호·구두점 제거
    static func normalize(_ s: String) -> String {
        s.lowercased().filter { !" ()·,-%/".contains($0) }
    }

    /// 모든 단어가 맞아야 결과에 들어간다. 이름 앞부분 일치 → 이름 포함 → 분류·원문 이름 → 초성 순, 같으면 직접 입력 음식 먼저.
    public static func search(_ query: String, in foods: [FoodItem]) -> [FoodItem] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { String($0) }
        guard !tokens.isEmpty else { return foods }

        func score(_ f: FoodItem) -> Int? {
            let name = normalize(f.nameKo)
            let other = normalize((f.nameOriginal ?? "") + f.category)
            let initialsOfName = choseong(name)
            var best = 0
            for (i, token) in tokens.enumerated() {
                let t = normalize(token)
                let variants = [t] + (synonyms[t] ?? []).map(normalize)
                let s: Int
                if variants.contains(where: { name.hasPrefix($0) }) { s = i == 0 ? 0 : 1 }
                else if variants.contains(where: { name.contains($0) }) { s = 1 }
                else if variants.contains(where: { other.contains($0) }) { s = 2 }
                else if isChoseongOnly(t) && initialsOfName.contains(t) { s = 3 }
                else { return nil } // 한 단어라도 안 맞으면 제외
                best = max(best, s)
            }
            return best
        }

        return foods.compactMap { f in score(f).map { (f, $0) } }
            .sorted { a, b in
                (a.1, a.0.source == .custom ? 0 : 1, a.0.nameKo) < (b.1, b.0.source == .custom ? 0 : 1, b.0.nameKo)
            }
            .map(\.0)
    }
}
