import Foundation
import Testing
@testable import FitCore

@Suite struct HomeRoutineTests {
    let lib = try! ContentLibrary.bundled()

    @Test func bundledContentStillValid() {
        let issues = ContentValidator.validate(lib)
        #expect(issues.isEmpty, "\(issues)")
    }

    @Test func homePlanUsesOnlyBodyweightExercisesAndHomeCardio() {
        let g = RoutineGenerator(library: lib)
        for split in SplitDay.allCases {
            for k in 0..<6 {
                let p = g.plan(split: split, rotationIndex: k, mode: .home)
                #expect(p.mode == .home && !p.isShort)
                #expect(p.exercises.count == lib.homeTemplate(for: split)?.slots.count)
                #expect(p.exercises.allSatisfy { lib.exercise(id: $0.exerciseId)?.isBodyweightOnly == true })
                #expect(Set(p.exercises.map(\.exerciseId)).count == p.exercises.count, "같은 날 같은 운동 중복")
                #expect(p.cardioId.flatMap(lib.cardio(id:))?.equipment == .bodyweight)
                #expect(p == g.plan(split: split, rotationIndex: k, mode: .home), "같은 날은 항상 같은 루틴")
            }
        }
    }

    @Test func homeRoutineStaysBodyweightEvenWithEquipment() {
        let g = RoutineGenerator(library: lib)
        // 헬스장 장비를 모두 가지고 있어도 맨몸 루틴에는 맨몸 운동만 들어온다 (집에 철봉도 없다는 전제)
        let all = g.plan(split: .pull, rotationIndex: 0, options: GeneratorOptions(equipment: Set(Equipment.allCases)), mode: .home)
        #expect(all.exercises.allSatisfy { lib.exercise(id: $0.exerciseId)?.isBodyweightOnly == true },
                Comment(rawValue: all.exercises.map(\.exerciseId).joined(separator: ", ")))
        #expect(all.exercises.allSatisfy { !($0.exerciseId.contains("pull_up") || $0.exerciseId.contains("chin_up")) })
    }

    @Test func effortGuideMatchesExerciseType() {
        func guide(_ id: String) -> EffortGuide? { lib.exercise(id: id).map { EffortGuide.of($0, targetRIR: 2) } }
        // 체중이 고정된 운동: 더 못 할 때까지
        #expect(guide("pull_up") == .toFailure)
        #expect(guide("push_up") == .toFailure)
        #expect(guide("bodyweight_squat") == .toFailure)
        // 무게를 올릴 수 있는 운동: 여유 남기기
        #expect(guide("bb_bench_press") == .leaveReps(2))
        // 버티기
        #expect(guide("front_plank") == .holdUntilForm)
        // 자세 품질이 우선인 안정화·코어 운동은 콘텐츠에서 '여유 남기기'로 지정
        #expect(guide("bird_dog") == .leaveReps(2))
        #expect(guide("dead_bug") == .leaveReps(2))
        #expect(guide("supermans") == .leaveReps(2))
    }

    @Test func homeIgnoresGymEquipmentButRespectsPain() {
        let g = RoutineGenerator(library: lib)
        // 헬스장 장비를 하나도 안 켜도 맨몸 루틴은 모두 채워진다
        let p = g.plan(split: .legs, rotationIndex: 0, options: GeneratorOptions(equipment: [.bodyweight]), mode: .home)
        #expect(p.exercises.count == lib.homeTemplate(for: .legs)?.slots.count)
        // 어깨가 아프면 어깨 태그 운동은 빠진다
        let sore = g.plan(split: .push, rotationIndex: 1, options: GeneratorOptions(excludedPainTags: ["shoulder"]), mode: .home)
        #expect(sore.exercises.allSatisfy { lib.exercise(id: $0.exerciseId)?.painTags.contains("shoulder") == false })
    }

    @Test func shortVersionKeepsTopPrioritiesAtMinimumSetsWithShorterCardio() {
        let g = RoutineGenerator(library: lib)
        for mode in WorkoutMode.allCases {
            for split in SplitDay.allCases {
                let full = g.plan(split: split, rotationIndex: 2, mode: mode)
                let short = g.plan(split: split, rotationIndex: 2, mode: mode, short: true)
                #expect(short.isShort)
                #expect(short.exercises.count == min(RoutineGenerator.shortExerciseCount, full.exercises.count))
                #expect(short.exercises.allSatisfy { $0.prescription.sets == $0.prescription.minSets })
                let top = g.template(for: split, mode: mode)?.slots.max { $0.priority < $1.priority }?.id
                #expect(short.exercises.contains { $0.slotId == top }, "\(mode) \(split): 가장 중요한 슬롯이 빠짐")
                #expect(short.estimatedStrengthSeconds < full.estimatedStrengthSeconds)
                let fullCardio = full.cardioId.flatMap(lib.cardio(id:))?.totalSeconds ?? 0
                let shortCardio = short.cardioId.flatMap(lib.cardio(id:))?.totalSeconds ?? 0
                #expect(shortCardio > 0 && shortCardio <= fullCardio)
            }
        }
    }

    @Test func hictProtocolMatchesPaper() {
        // Klika & Jordan 2013: 12개 동작 × 30초, 전환 10초
        for (id, rounds) in [("home_hict_2rounds", 2), ("home_hict_1round", 1)] {
            let c = lib.cardio(id: id)
            #expect(c?.steps.first { $0.seconds == 30 }?.repeats == 12 * rounds)
            #expect(c?.steps.first { $0.seconds == 10 }?.repeats == 12 * rounds)
            #expect(c?.totalSeconds == 40 * 12 * rounds)
        }
    }
}
