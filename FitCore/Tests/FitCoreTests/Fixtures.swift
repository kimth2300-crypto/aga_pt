import Foundation
@testable import FitCore

enum Fixtures {
    static let cal = Calendar.fitCore

    static func date(_ s: String, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        DayKey(string: s)!.date(hour: hour, minute: minute, calendar: cal)
    }

    static func exercise(
        _ id: String, _ split: SplitDay, _ slot: String,
        equipment: [Equipment] = [.dumbbell], pain: [String] = [], perSide: Bool = false
    ) -> Exercise {
        Exercise(
            id: id, nameKo: id, nameEn: id, split: split, slot: slot, mechanics: .compound,
            equipment: equipment, perSide: perSide, hold: nil,
            primaryMuscles: [Muscle(ko: "근육", en: "muscle")], secondaryMuscles: [],
            feelItKo: "느낌", setupKo: [], stepsKo: ["하나", "둘"],
            grip: GripGuide(typeKo: "a", thumbKo: "b", widthKo: "c", wristKo: "d", fingersKo: "e"),
            breathingKo: "호흡", mistakesKo: ["실수"], safetyKo: [], painTags: pain, loadIncrementKg: nil,
            effort: nil, media: [], sources: [], verifiedAt: nil
        )
    }

    static func slot(_ id: String, _ role: SlotRole, _ priority: Int, sets: Int = 3, minSets: Int = 2,
                     rest: Int = 60, warmup: Int = 0, fallback: String? = nil) -> SlotTemplate {
        SlotTemplate(
            id: id, nameKo: id, role: role, priority: priority,
            prescription: Prescription(sets: sets, minSets: minSets, repsMin: 8, repsMax: 12,
                                       restSec: rest, targetRIR: 2, warmupSets: warmup),
            fallbackExerciseId: fallback
        )
    }

    static let slotIds: [SplitDay: [String]] = [
        .push: ["p1", "p2", "p3", "p4", "p5", "p6"],
        .pull: ["q1", "q2", "q3", "q4", "q5", "q6"],
        .legs: ["l1", "l2", "l3", "l4", "l5", "l6"],
    ]

    static func splitTemplate(_ split: SplitDay) -> SplitTemplate {
        let ids = slotIds[split]!
        return SplitTemplate(split: split, slots: [
            slot(ids[0], .compound, 10, minSets: 3, rest: 120, warmup: 2, fallback: "\(split)_bw"),
            slot(ids[1], .compound, 9, rest: 120, fallback: "\(split)_bw"),
            slot(ids[2], .compound, 7, rest: 90, fallback: "\(split)_bw"),
            slot(ids[3], .accessory, 5, fallback: "\(split)_bw"),
            slot(ids[4], .accessory, 4, fallback: "\(split)_bw"),
            slot(ids[5], .finisher, 3, sets: 2, fallback: "\(split)_bw"),
        ], cardioRotation: ["c_bike", "c_tread"])
    }

    static func cardio(_ id: String, _ eq: Equipment) -> CardioProtocol {
        CardioProtocol(
            id: id, nameKo: id, equipment: eq, isHighIntensity: true,
            steps: [CardioStep(labelKo: "a", seconds: 60, repeats: 15, intensityKo: "b")],
            howToKo: ["x"], intensityGuideKo: "x", cautionKo: [], adaptationNoteKo: nil,
            sources: [SourceRef(name: "s", url: nil, note: nil)], verifiedAt: nil
        )
    }

    /// 분할마다 슬롯당 n개 후보 + 맨몸 대체 운동
    static func library(candidatesPerSlot n: Int = 4) -> ContentLibrary {
        var exercises: [Exercise] = []
        for split in SplitDay.allCases {
            for slot in slotIds[split]! {
                for i in 0..<n { exercises.append(exercise("\(slot)_\(i)", split, slot)) }
            }
            // 맨몸 대체는 슬롯에 속하지 않게 별도 슬롯 이름을 준다
            exercises.append(exercise("\(split)_bw", split, "fallback", equipment: [.bodyweight]))
        }
        let templates = TemplateFile(
            schemaVersion: 1, strengthBudgetMinutes: 45, workSecondsPerSet: 45, transitionSeconds: 60,
            warmupSetSeconds: 90, timingNoteKo: "", prescriptionNoteKo: "",
            splits: SplitDay.allCases.map(splitTemplate), sources: []
        )
        return ContentLibrary(
            exercises: exercises, templates: templates,
            cardio: [cardio("c_bike", .bike), cardio("c_tread", .treadmill)], quotes: []
        )
    }
}
