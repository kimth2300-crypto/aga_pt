import Foundation

public struct GeneratorOptions: Hashable, Sendable {
    public var equipment: Set<Equipment>
    /// 아픈 부위. 이 태그가 붙은 운동은 빼고 같은 슬롯의 다른 운동을 고른다.
    public var excludedPainTags: Set<String>
    public var version: Int

    public init(
        equipment: Set<Equipment> = Equipment.defaultOwned,
        excludedPainTags: Set<String> = [],
        version: Int = RoutineGenerator.currentVersion
    ) {
        self.equipment = equipment
        self.excludedPainTags = excludedPainTags
        self.version = version
    }
}

/// 그날 루틴의 종류
public enum WorkoutMode: String, Codable, CaseIterable, Sendable {
    /// 헬스장 장비를 쓰는 기본 루틴 (templates.json)
    case gym
    /// 헬스장에 못 가는 날의 맨몸 루틴 (templates_home.json)
    case home

    public var nameKo: String {
        switch self {
        case .gym: "헬스장"
        case .home: "맨몸"
        }
    }
}

public struct PlannedExercise: Codable, Hashable, Sendable {
    public let exerciseId: String
    public let slotId: String
    public let order: Int
    public let perSide: Bool
    public var prescription: Prescription
    public let isFallback: Bool
}

public struct WorkoutPlan: Codable, Hashable, Sendable {
    public let split: SplitDay
    public let rotationIndex: Int
    public let generatorVersion: Int
    public var exercises: [PlannedExercise]
    public let cardioId: String?
    public var estimatedStrengthSeconds: Int
    public var mode: WorkoutMode = .gym
    public var isShort = false
}

/// 분할·회차가 같으면 항상 같은 루틴을 만든다 (순수 함수).
///
/// 슬롯마다 후보를 "셔플 주머니"에 넣고 회차마다 하나씩 꺼낸다.
/// - 같은 분할의 연속된 두 회차는 후보가 2개 이상인 모든 슬롯에서 운동이 다르다.
/// - 후보가 n개면 n회차 동안 모든 후보가 정확히 한 번씩 나온다.
public struct RoutineGenerator: Sendable {
    /// 알고리즘·템플릿 규칙을 바꾸면 올린다. 저장된 과거 세션은 스냅샷이라 영향이 없다.
    public static let currentVersion = 1
    /// 짧은 버전: 우선순위가 높은 운동만 이만큼, 각 슬롯의 최소 세트로
    public static let shortExerciseCount = 3

    public let library: ContentLibrary

    public init(library: ContentLibrary) {
        self.library = library
    }

    public func template(for split: SplitDay, mode: WorkoutMode) -> SplitTemplate? {
        mode == .gym ? library.template(for: split) : library.homeTemplate(for: split)
    }

    /// 시간 계산 기준 (세트 수행 시간·이동 시간·예산)
    public func timing(_ mode: WorkoutMode) -> TemplateFile {
        mode == .gym ? library.templates : library.homeTemplates
    }

    public func isAvailable(_ e: Exercise, options: GeneratorOptions, mode: WorkoutMode = .gym) -> Bool {
        let painFree = options.excludedPainTags.isDisjoint(with: e.painTags)
        switch mode {
        case .gym: return painFree && e.equipment.allSatisfy { $0 == .bodyweight || options.equipment.contains($0) }
        // 맨몸 루틴은 집에서 장비 없이 하는 것이 전제다 (후보는 templates_home에 적힌 것뿐)
        case .home: return painFree && e.isBodyweightOnly
        }
    }

    public func candidates(split: SplitDay, slotId: String, options: GeneratorOptions, mode: WorkoutMode = .gym) -> [Exercise] {
        switch mode {
        case .gym:
            return library.exercises
                .filter { $0.split == split && $0.slot == slotId && isAvailable($0, options: options) }
                .sorted { $0.id < $1.id }
        case .home:
            let ids = template(for: split, mode: .home)?.slots.first { $0.id == slotId }?.candidateIds ?? []
            return ids.compactMap(library.exercise(id:))
                .filter { isAvailable($0, options: options, mode: .home) }
                .sorted { $0.id < $1.id }
        }
    }

    /// offset > 0 이면 "다른 운동으로 교체" — 같은 주머니의 다음 후보
    public func pick(
        split: SplitDay, slot: SlotTemplate, rotationIndex k: Int, offset: Int = 0, options: GeneratorOptions,
        mode: WorkoutMode = .gym
    ) -> (exercise: Exercise, isFallback: Bool)? {
        let c = candidates(split: split, slotId: slot.id, options: options, mode: mode)
        guard !c.isEmpty else {
            guard let id = slot.fallbackExerciseId, let f = library.exercise(id: id) else { return nil }
            return (f, true)
        }
        let n = c.count
        let perm = bagPermutation(ids: c.map(\.id), split: split, slotId: slot.id, bag: k / n, version: options.version)
        let id = perm[((k % n + offset) % n + n) % n]
        return (c.first { $0.id == id }!, false)
    }

    /// 주머니 경계에서 같은 운동이 연달아 나오지 않도록, 새 주머니의 첫 운동이
    /// 이전 주머니의 마지막 운동과 같으면 앞 두 개를 바꾼다.
    func bagPermutation(ids: [String], split: SplitDay, slotId: String, bag: Int, version: Int) -> [String] {
        var perm: [String] = []
        var prevLast: String?
        for b in 0...max(bag, 0) {
            perm = SeededRandom.shuffled(ids, seed: SeededRandom.fnv1a64("v\(version)|\(split.rawValue)|\(slotId)|\(b)"))
            if let last = prevLast, perm.count >= 2, perm[0] == last {
                perm.swapAt(0, 1)
            }
            prevLast = perm.last
        }
        return perm
    }

    public func plan(
        split: SplitDay, rotationIndex k: Int, options: GeneratorOptions = GeneratorOptions(),
        mode: WorkoutMode = .gym, short: Bool = false
    ) -> WorkoutPlan {
        guard let t = template(for: split, mode: mode) else {
            return WorkoutPlan(split: split, rotationIndex: k, generatorVersion: options.version,
                               exercises: [], cardioId: nil, estimatedStrengthSeconds: 0, mode: mode, isShort: short)
        }
        var items: [PlannedExercise] = []
        for (i, slot) in t.slots.enumerated() {
            guard let p = pick(split: split, slot: slot, rotationIndex: k, options: options, mode: mode) else { continue }
            items.append(PlannedExercise(
                exerciseId: p.exercise.id, slotId: slot.id, order: i, perSide: p.exercise.perSide,
                prescription: slot.prescription, isFallback: p.isFallback
            ))
        }
        if short {
            items = shortVersion(items, slots: t.slots)
        } else {
            fitToBudget(&items, slots: t.slots, mode: mode)
        }

        let available = { (ids: [String]) in
            ids.compactMap(library.cardio(id:)).filter { options.equipment.contains($0.equipment) || $0.equipment == .bodyweight }
        }
        let choices: [CardioProtocol]
        if short {
            if let shortIds = t.shortCardioRotation, !available(shortIds).isEmpty {
                choices = available(shortIds)
            } else {
                // 짧은 버전 전용 목록이 없으면 이 분할에서 고를 수 있는 것 중 가장 짧은 것
                choices = available(t.cardioRotation).min { $0.totalSeconds < $1.totalSeconds }.map { [$0] } ?? []
            }
        } else {
            choices = available(t.cardioRotation)
        }
        return WorkoutPlan(
            split: split, rotationIndex: k, generatorVersion: options.version, exercises: items,
            cardioId: choices.isEmpty ? nil : choices[k % choices.count].id,
            estimatedStrengthSeconds: estimateSeconds(items, mode: mode), mode: mode, isShort: short
        )
    }

    /// 앱의 추정치: 세트 수 × (수행 시간 + 휴식) + 운동 간 이동 + 워밍업 세트
    public func estimateSeconds(_ items: [PlannedExercise], mode: WorkoutMode = .gym) -> Int {
        let tf = timing(mode)
        return items.reduce(0) { total, it in
            let p = it.prescription
            let work = tf.workSecondsPerSet * (it.perSide ? 2 : 1)
            return total + p.sets * (work + p.restSec) + tf.transitionSeconds + p.warmupSets * tf.warmupSetSeconds
        }
    }

    /// 예산을 넘으면 우선순위가 낮은 슬롯부터 한 세트씩 줄인다 (최소 세트까지만).
    func fitToBudget(_ items: inout [PlannedExercise], slots: [SlotTemplate], mode: WorkoutMode = .gym) {
        let budget = timing(mode).strengthBudgetMinutes * 60
        let priority = Dictionary(slots.map { ($0.id, $0.priority) }, uniquingKeysWith: { a, _ in a })
        while estimateSeconds(items, mode: mode) > budget {
            let trimmable = items.indices.filter { items[$0].prescription.sets > items[$0].prescription.minSets }
            guard let idx = trimmable.min(by: {
                (priority[items[$0].slotId] ?? 0, -items[$0].order) < (priority[items[$1].slotId] ?? 0, -items[$1].order)
            }) else { break }
            items[idx].prescription.sets -= 1
        }
    }

    /// 짧은 버전(시간 없는 날): 우선순위가 가장 높은 슬롯 몇 개만 남기고 각 슬롯의 최소 세트로 한다.
    func shortVersion(_ items: [PlannedExercise], slots: [SlotTemplate]) -> [PlannedExercise] {
        let priority = Dictionary(slots.map { ($0.id, $0.priority) }, uniquingKeysWith: { a, _ in a })
        let keep = Set(items.sorted { (priority[$0.slotId] ?? 0, -$0.order) > (priority[$1.slotId] ?? 0, -$1.order) }
            .prefix(Self.shortExerciseCount).map(\.slotId))
        return items.filter { keep.contains($0.slotId) }.map { item in
            var p = item
            p.prescription.sets = p.prescription.minSets
            return p
        }
    }
}
