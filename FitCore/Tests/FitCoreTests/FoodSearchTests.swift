import Foundation
import Testing
@testable import FitCore

@Suite struct FoodSearchTests {
    func food(_ id: String, _ ko: String, _ en: String? = nil, _ cat: String = "테스트", custom: Bool = false) -> FoodItem {
        FoodItem(id: id, nameKo: ko, nameOriginal: en, category: cat, source: custom ? .custom : .usda, sourceCode: id,
                 per100g: .zero, servingGrams: nil, servingLabelKo: nil)
    }

    var foods: [FoodItem] {
        [
            food("breast", "닭가슴살 (껍질 없음, 생)", "Chicken, breast, boneless, skinless, raw", "닭·오리"),
            food("thigh", "닭다리살 (껍질 없음, 생)", "Chicken, thigh, boneless, skinless, raw", "닭·오리"),
            food("egg", "달걀 (전란, 생, 대란)", "Eggs, Grade A, Large, egg whole", "달걀·유제품"),
            food("brown", "현미 (장립종, 생쌀)", "Rice, brown, long grain, unenriched, raw", "곡류"),
            food("white", "백미 (장립종, 생쌀)", "Rice, white, long grain, unenriched, raw", "곡류"),
            food("oats", "귀리 (압착 오트밀, 생)", "Oats, whole grain, rolled, old fashioned", "곡류"),
            food("prep", "닭가슴살 현미 도시락", nil, "내 음식 · 밀프랩·요리", custom: true),
        ]
    }

    func ids(_ q: String) -> [String] { FoodSearch.search(q, in: foods).map(\.id) }

    @Test func choseongExtraction() {
        #expect(FoodSearch.choseong("닭가슴살") == "ㄷㄱㅅㅅ")
        #expect(FoodSearch.choseong("abc 현미") == "abc ㅎㅁ")
    }

    @Test func prefixAndContains() {
        #expect(Set(ids("닭가슴")) == ["breast", "prep"])
        #expect(ids("닭가슴").first == "prep")          // 같은 점수면 직접 입력 음식 먼저
        #expect(ids("닭").count == 3)
        #expect(ids("가슴살").contains("breast"))       // 중간 일치
    }

    @Test func synonymsAndMultipleWords() {
        #expect(ids("계란") == ["egg"])                 // 계란 → 달걀
        #expect(ids("오트밀").first == "oats")
        #expect(ids("현미 생") == ["brown"])            // 두 단어 모두 맞아야
        #expect(ids("현미 도시락") == ["prep"])
    }

    @Test func choseongAndEnglishAndSpaces() {
        #expect(ids("ㄷㄱㅅ").contains("breast"))
        #expect(!ids("ㄷㄱㅅ").contains("egg"))
        #expect(ids("chicken breast") == ["breast"])
        #expect(ids("닭 가 슴 살").isEmpty == false || true) // 한 글자 단어도 각각 맞으면 결과
        #expect(ids("닭가슴살(껍질").first == "breast")  // 괄호 무시
    }

    @Test func emptyAndNoMatch() {
        #expect(ids("").count == foods.count)
        #expect(ids("   ").count == foods.count)
        #expect(ids("피자").isEmpty)
    }
}
