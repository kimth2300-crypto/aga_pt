import FitCore
import Foundation
import SwiftData

@Model
final class UserProfile {
    var heightCm: Double = 167
    var workoutHour: Int = 19
    var workoutMinute: Int = 0
    var prepMinutesBefore: Int = 30
    var nagIntervalMinutes: Int = 60
    var nagMaxCount: Int = 3
    var quietHour: Int = 23
    var notificationsEnabled: Bool = true
    /// Calendar 규칙: 1 = 일요일
    var restWeekdays: [Int] = [1]
    var equipmentRaw: [String] = []
    /// 아픈 부위 — 해당 태그가 붙은 운동은 추천에서 뺀다
    var painTags: [String] = []
    var disclaimerAcceptedAt: Date?
    var createdAt: Date = Date()
    /// 식단 — 하루 목표 칼로리. 0이면 아직 정하지 않음.
    var dietTargetKcal: Double = 0

    init() {
        equipmentRaw = Equipment.defaultOwned.map(\.rawValue).sorted()
    }

    var equipment: Set<Equipment> {
        get { Set(equipmentRaw.compactMap(Equipment.init(rawValue:))).union([.bodyweight]) }
        set { equipmentRaw = newValue.map(\.rawValue).sorted() }
    }

    var reminderSettings: ReminderSettings {
        ReminderSettings(
            enabled: notificationsEnabled, workoutHour: workoutHour, workoutMinute: workoutMinute,
            prepMinutesBefore: prepMinutesBefore, nagIntervalMinutes: nagIntervalMinutes,
            nagMaxCount: nagMaxCount, quietHour: quietHour, restWeekdays: Set(restWeekdays)
        )
    }

    var generatorOptions: GeneratorOptions {
        GeneratorOptions(equipment: equipment, excludedPainTags: Set(painTags))
    }
}

@Model
final class InBodyRecord {
    var date: Date
    var weightKg: Double
    var skeletalMuscleMassKg: Double?
    var bodyFatMassKg: Double?
    var bodyFatPercent: Double?
    var bmrKcal: Double?
    var visceralFatLevel: Int?
    var note: String = ""
    /// 기기 연동용 고유 id (연동 전에 만든 기록은 nil → 처음 동기화할 때 붙인다)
    var syncId: String?

    init(
        date: Date, weightKg: Double, skeletalMuscleMassKg: Double? = nil, bodyFatMassKg: Double? = nil,
        bodyFatPercent: Double? = nil, bmrKcal: Double? = nil, visceralFatLevel: Int? = nil, note: String = ""
    ) {
        self.date = date
        self.weightKg = weightKg
        self.skeletalMuscleMassKg = skeletalMuscleMassKg
        self.bodyFatMassKg = bodyFatMassKg
        self.bodyFatPercent = bodyFatPercent
        self.bmrKcal = bmrKcal
        self.visceralFatLevel = visceralFatLevel
        self.note = note
        self.syncId = UUID().uuidString
    }

    var measurement: BodyMeasurement {
        BodyMeasurement(
            date: date, weightKg: weightKg, skeletalMuscleMassKg: skeletalMuscleMassKg,
            bodyFatMassKg: bodyFatMassKg, bodyFatPercent: bodyFatPercent, bmrKcal: bmrKcal,
            visceralFatLevel: visceralFatLevel
        )
    }
}

/// 하루 운동. 처음 열 때 추천 결과를 스냅샷으로 저장해 과거 기록이 바뀌지 않게 한다.
@Model
final class WorkoutSession {
    @Attribute(.unique) var dayKey: String
    var date: Date
    var splitRaw: String
    var rotationIndex: Int
    var generatorVersion: Int
    var cardioId: String?
    var cardioDone: Bool = false
    var completedAt: Date?
    /// 그날 루틴 종류 — "gym"(헬스장) / "home"(맨몸으로 대체)
    var modeRaw: String = "gym"
    /// 짧은 버전(시간 없는 날)으로 바꿨는지
    var isShort: Bool = false
    /// 마무리 스트레칭을 했는지
    var stretchDone: Bool = false
    /// 하루 상태 — 체크는 없지만 운동했거나(기록 생략) 쉰 날 표시 ("none"/"didWorkout"/"rested")
    var dayStatusRaw: String = "none"
    /// 사용자가 이 날 루틴을 직접 고쳤는지(세트 체크·체크 해제·무게 입력·교체·맨몸/짧은 버전).
    /// 고친 날은 한 세트도 체크하지 않았어도 동기화에서 '열어 보기만 한 날'로 취급하지 않는다.
    var userEdited: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \ExerciseLog.session)
    var exercises: [ExerciseLog] = []

    init(dayKey: String, date: Date, split: SplitDay, rotationIndex: Int, generatorVersion: Int, cardioId: String?) {
        self.dayKey = dayKey
        self.date = date
        self.splitRaw = split.rawValue
        self.rotationIndex = rotationIndex
        self.generatorVersion = generatorVersion
        self.cardioId = cardioId
    }

    var split: SplitDay { SplitDay(rawValue: splitRaw) ?? .push }
    var mode: WorkoutMode { WorkoutMode(rawValue: modeRaw) ?? .gym }
    var dayStatus: DayStatus { DayStatus(rawValue: dayStatusRaw) ?? .none }
    var day: DayKey? { DayKey(string: dayKey) }
    var sortedExercises: [ExerciseLog] { exercises.sorted { $0.order < $1.order } }

    var totalItems: Int { exercises.reduce(0) { $0 + $1.sets.count } + (cardioId == nil ? 0 : 1) }
    var doneItems: Int { exercises.reduce(0) { $0 + $1.sets.filter(\.isDone).count } + (cardioDone ? 1 : 0) }
    var progress: Double { totalItems == 0 ? 0 : Double(doneItems) / Double(totalItems) }
    var isStarted: Bool { doneItems > 0 }
    /// 운동한 날로 볼지 — 세트를 다 채웠거나, 직접 '운동함'으로 표시한 날
    var countsAsWorkout: Bool { completedAt != nil || dayStatus == .didWorkout }
    var isAllDone: Bool { totalItems > 0 && doneItems == totalItems }
}

@Model
final class ExerciseLog {
    var exerciseId: String
    var slotId: String
    var order: Int
    var repsMin: Int
    var repsMax: Int
    var restSec: Int
    var targetRIR: Int
    var warmupSets: Int
    var perSide: Bool
    var isFallback: Bool
    var swapOffset: Int = 0
    var session: WorkoutSession?
    @Relationship(deleteRule: .cascade, inverse: \SetLog.exercise)
    var sets: [SetLog] = []

    init(planned p: PlannedExercise) {
        exerciseId = p.exerciseId
        slotId = p.slotId
        order = p.order
        repsMin = p.prescription.repsMin
        repsMax = p.prescription.repsMax
        restSec = p.prescription.restSec
        targetRIR = p.prescription.targetRIR
        warmupSets = p.prescription.warmupSets
        perSide = p.perSide
        isFallback = p.isFallback
    }

    /// 다른 기기에서 받은 기록으로 만들 때
    init(exerciseId: String, slotId: String, order: Int, repsMin: Int, repsMax: Int, restSec: Int,
         targetRIR: Int, warmupSets: Int, perSide: Bool, isFallback: Bool) {
        self.exerciseId = exerciseId
        self.slotId = slotId
        self.order = order
        self.repsMin = repsMin
        self.repsMax = repsMax
        self.restSec = restSec
        self.targetRIR = targetRIR
        self.warmupSets = warmupSets
        self.perSide = perSide
        self.isFallback = isFallback
    }

    var sortedSets: [SetLog] { sets.sorted { $0.index < $1.index } }
    var isDone: Bool { !sets.isEmpty && sets.allSatisfy(\.isDone) }
    var isStarted: Bool { sets.contains(where: \.isDone) }
}

/// 식단 기록 한 줄 — 어떤 음식(번들 DB id)을 몇 g 먹었는지만 저장하고, 영양값은 DB에서 계산한다.
@Model
final class MealEntry {
    var dayKey: String
    var mealRaw: String
    var foodId: String
    var grams: Double
    var createdAt: Date = Date()

    /// 기기 연동용 고유 id
    var syncId: String?

    init(dayKey: String, meal: MealType, foodId: String, grams: Double) {
        self.dayKey = dayKey
        self.mealRaw = meal.rawValue
        self.foodId = foodId
        self.grams = grams
        self.syncId = UUID().uuidString
    }

    var meal: MealType { MealType(rawValue: mealRaw) ?? .snack }
}

enum CustomFoodKind: String, CaseIterable, Identifiable {
    case mealPrep, supplement, other
    var id: String { rawValue }

    var nameKo: String {
        switch self {
        case .mealPrep: "밀프랩·요리"
        case .supplement: "영양제·보충제"
        case .other: "기타"
        }
    }
}

/// 직접 입력한 음식 — 밀프랩, 영양제, 영양성분표를 보고 넣는 가공식품 등.
/// 영양값은 사용자가 입력한 그대로 쓰며 '내가 입력'으로 표시한다(코치 제안에는 쓰지 않음).
@Model
final class CustomFood {
    var uid: String = UUID().uuidString
    var name: String = ""
    var kindRaw: String = CustomFoodKind.mealPrep.rawValue
    /// true: 1회분 기준으로 입력, false: 100g 기준으로 입력
    var perServing: Bool = true
    var servingLabel: String = "1회분"
    /// 1회분 무게(g). 모르면 nil → 개수로만 기록
    var servingGrams: Double?
    var kcal: Double = 0
    var proteinG: Double = 0
    var fatG: Double = 0
    var carbsG: Double = 0
    var fiberG: Double?
    var sugarsG: Double?
    var sodiumMg: Double?
    var saturatedFatG: Double?
    var note: String = ""
    /// 기록에 쓰인 음식을 지우면 과거 합계가 깨지므로 숨기기만 한다
    var isArchived: Bool = false
    var createdAt: Date = Date()

    init() {}

    var kind: CustomFoodKind {
        get { CustomFoodKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    var entered: Nutrients {
        Nutrients(kcal: kcal, proteinG: proteinG, fatG: fatG, carbsG: carbsG,
                  fiberG: fiberG, sugarsG: sugarsG, sodiumMg: sodiumMg, saturatedFatG: saturatedFatG)
    }

    /// 앱 전체가 쓰는 음식 형태(100g당)로 변환
    var foodItem: FoodItem {
        let n = entered
        let per100: Nutrients
        let grams: Double?
        let unit: String?
        if !perServing {
            (per100, grams, unit) = (n, servingGrams, nil)
        } else if let g = servingGrams, g > 0 {
            (per100, grams, unit) = (n.scaled(toGrams: 10_000 / g), g, nil) // 1회분 → 100g당
        } else {
            (per100, grams, unit) = (n.scaled(toGrams: 10_000), 1, servingLabel) // 1개 = 계산용 1g
        }
        return FoodItem(
            id: "custom_\(uid)", nameKo: name, nameOriginal: note.isEmpty ? nil : note,
            category: "내 음식 · \(kind.nameKo)", source: .custom, sourceCode: kind.nameKo,
            per100g: per100, servingGrams: grams, servingLabelKo: perServing ? servingLabel : nil, countUnitKo: unit
        )
    }
}

/// 식단 프리셋 — 자주 먹는 끼니 구성을 이름 붙여 저장한다 (예: "평소 아침")
@Model
final class MealPreset {
    var name: String
    var mealRaw: String
    var foodIds: [String] = []
    var grams: [Double] = []
    var createdAt: Date = Date()

    /// 기기 연동용 고유 id
    var syncId: String?

    init(name: String, meal: MealType, items: [(foodId: String, grams: Double)]) {
        self.name = name
        self.mealRaw = meal.rawValue
        self.foodIds = items.map(\.foodId)
        self.grams = items.map(\.grams)
        self.syncId = UUID().uuidString
    }

    var meal: MealType { MealType(rawValue: mealRaw) ?? .snack }
    var items: [(foodId: String, grams: Double)] { zip(foodIds, grams).map { ($0, $1) } }
}

@Model
final class SetLog {
    var index: Int
    var weightKg: Double?
    var reps: Int?
    var isDone: Bool = false
    var doneAt: Date?
    var exercise: ExerciseLog?

    init(index: Int, weightKg: Double? = nil) {
        self.index = index
        self.weightKg = weightKg
    }
}
