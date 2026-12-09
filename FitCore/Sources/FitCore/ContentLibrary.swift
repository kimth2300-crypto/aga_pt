import Foundation

public enum ContentError: Error, CustomStringConvertible {
    case missing(String)

    public var description: String {
        switch self {
        case .missing(let name): "번들에 \(name).json 이 없습니다"
        }
    }
}

public struct ContentLibrary: Sendable {
    public let exercises: [Exercise]
    public let templates: TemplateFile
    /// 헬스장에 못 가는 날의 맨몸 루틴 (분할별 템플릿)
    public let homeTemplates: TemplateFile
    public let cardio: [CardioProtocol]
    public let quotes: [Quote]
    /// 식단용 음식 (식약처 DB → USDA 순). 파일이 없으면 빈 목록.
    public let foods: [FoodItem]
    /// 운동 뒤 마무리 스트레칭
    public let stretching: StretchFile

    private let exercisesById: [String: Exercise]
    private let cardioById: [String: CardioProtocol]
    private let foodsById: [String: FoodItem]

    public init(exercises: [Exercise], templates: TemplateFile, cardio: [CardioProtocol], quotes: [Quote], foods: [FoodItem] = [],
                homeTemplates: TemplateFile? = nil, stretching: StretchFile? = nil) {
        self.stretching = stretching ?? StretchFile(schemaVersion: 1, guideKo: "", weeklyTargetDays: 0,
                                                    sources: [], stretches: [], splits: [])
        self.exercises = exercises
        self.templates = templates
        self.homeTemplates = homeTemplates ?? TemplateFile(
            schemaVersion: templates.schemaVersion, strengthBudgetMinutes: templates.strengthBudgetMinutes,
            workSecondsPerSet: templates.workSecondsPerSet, transitionSeconds: templates.transitionSeconds,
            warmupSetSeconds: templates.warmupSetSeconds, timingNoteKo: "", prescriptionNoteKo: "", splits: [], sources: []
        )
        self.cardio = cardio
        self.quotes = quotes
        self.foods = foods
        self.foodsById = Dictionary(foods.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // 중복 id는 ContentValidator가 잡는다. 여기서는 먼저 나온 것을 쓴다.
        self.exercisesById = Dictionary(exercises.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        self.cardioById = Dictionary(cardio.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    static let exerciseFiles = ["exercises_push", "exercises_pull", "exercises_legs", "exercises_home"]

    public static func bundled() throws -> ContentLibrary {
        try load(from: Bundle.module)
    }

    public static func load(from bundle: Bundle) throws -> ContentLibrary {
        func decode<T: Decodable>(_ name: String, _ type: T.Type) throws -> T {
            guard let url = bundle.url(forResource: name, withExtension: "json") else {
                throw ContentError.missing(name)
            }
            return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
        }
        // 운동은 분할별 파일로 나눠 관리한다
        let exercises = try exerciseFiles.flatMap { try decode($0, ExerciseFile.self).exercises }
        // 음식 DB는 선택 — 없는 파일은 건너뛴다
        let foods = foodFiles.flatMap { (try? decode($0, FoodFile.self))?.foods ?? [] }
        return ContentLibrary(
            exercises: exercises,
            templates: try decode("templates", TemplateFile.self),
            cardio: try decode("cardio", CardioFile.self).protocols,
            quotes: try decode("quotes", QuoteFile.self).quotes,
            foods: foods,
            homeTemplates: try decode("templates_home", TemplateFile.self),
            stretching: try decode("stretches", StretchFile.self)
        )
    }

    static let foodFiles = ["foods_mfds", "foods_usda"]

    public func food(id: String) -> FoodItem? { foodsById[id] }

    public func exercise(id: String) -> Exercise? { exercisesById[id] }
    public func cardio(id: String) -> CardioProtocol? { cardioById[id] }
    public func template(for split: SplitDay) -> SplitTemplate? { templates.splits.first { $0.split == split } }
    public func homeTemplate(for split: SplitDay) -> SplitTemplate? { homeTemplates.splits.first { $0.split == split } }
    public func stretchRoutine(for split: SplitDay, excludedPainTags: Set<String> = []) -> [Stretch] {
        stretching.routine(for: split, excludedPainTags: excludedPainTags)
    }
}
