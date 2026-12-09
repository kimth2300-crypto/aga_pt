import Testing
@testable import FitCore

@Suite struct SeededRandomTests {
    @Test func fnvGoldenValues() {
        #expect(SeededRandom.fnv1a64("") == 0xcbf2_9ce4_8422_2325)
        #expect(SeededRandom.fnv1a64("a") == 0xaf63_dc4c_8601_ec8c)
    }

    @Test func splitMixGoldenValue() {
        var r = SplitMix64(seed: 0)
        #expect(r.next() == 0xe220_a839_7b1d_cdaf)
    }

    @Test func shuffleIsDeterministicPermutation() {
        let a = Array(0..<20)
        let s1 = SeededRandom.shuffled(a, seed: 42)
        #expect(s1 == SeededRandom.shuffled(a, seed: 42))
        #expect(s1.sorted() == a)
        #expect(s1 != a)
    }
}

@Suite struct GeneratorTests {
    let lib = Fixtures.library()
    var gen: RoutineGenerator { RoutineGenerator(library: lib) }

    @Test func sameInputsSamePlan() {
        for split in SplitDay.allCases {
            #expect(gen.plan(split: split, rotationIndex: 7) == gen.plan(split: split, rotationIndex: 7))
        }
    }

    @Test func consecutiveSessionsDifferInEverySlot() {
        for split in SplitDay.allCases {
            for k in 0..<40 {
                let a = gen.plan(split: split, rotationIndex: k).exercises.map(\.exerciseId)
                let b = gen.plan(split: split, rotationIndex: k + 1).exercises.map(\.exerciseId)
                #expect(a.count == 6)
                for i in a.indices { #expect(a[i] != b[i], "\(split) k=\(k) slot \(i)") }
            }
        }
    }

    @Test func eachBagCoversAllCandidates() {
        for bag in 0..<5 {
            let ids = (bag * 4..<(bag + 1) * 4).map { gen.plan(split: .push, rotationIndex: $0).exercises[0].exerciseId }
            #expect(Set(ids) == Set(["p1_0", "p1_1", "p1_2", "p1_3"]))
        }
    }

    @Test func twoCandidatesAlternate() {
        let g = RoutineGenerator(library: Fixtures.library(candidatesPerSlot: 2))
        for k in 0..<20 {
            let a = g.plan(split: .legs, rotationIndex: k).exercises[0].exerciseId
            let b = g.plan(split: .legs, rotationIndex: k + 1).exercises[0].exerciseId
            #expect(a != b)
        }
    }

    @Test func equipmentFilterAndFallback() {
        var ex = Fixtures.library().exercises.filter { $0.slot != "p1" }
        ex += (0..<4).map { Fixtures.exercise("rack_\($0)", .push, "p1", equipment: [.barbell, .squatRack]) }
        let base = Fixtures.library()
        let lib = ContentLibrary(exercises: ex, templates: base.templates, cardio: base.cardio, quotes: [])
        let plan = RoutineGenerator(library: lib).plan(split: .push, rotationIndex: 0)
        #expect(plan.exercises[0].exerciseId == "push_bw")
        #expect(plan.exercises[0].isFallback)

        var opts = GeneratorOptions()
        opts.equipment.insert(.squatRack)
        let withRack = RoutineGenerator(library: lib).plan(split: .push, rotationIndex: 0, options: opts)
        #expect(withRack.exercises[0].exerciseId.hasPrefix("rack_"))
    }

    @Test func painTagsAreExcluded() {
        let base = Fixtures.library()
        var ex = base.exercises.filter { $0.slot != "q1" }
        ex.append(Fixtures.exercise("hurts", .pull, "q1", pain: ["shoulder"]))
        ex.append(Fixtures.exercise("ok", .pull, "q1"))
        let lib = ContentLibrary(exercises: ex, templates: base.templates, cardio: base.cardio, quotes: [])
        let opts = GeneratorOptions(excludedPainTags: ["shoulder"])
        for k in 0..<6 {
            #expect(RoutineGenerator(library: lib).plan(split: .pull, rotationIndex: k, options: opts).exercises[0].exerciseId == "ok")
        }
    }

    @Test func swapGivesDifferentExercise() {
        let slot = lib.template(for: .push)!.slots[2]
        let a = gen.pick(split: .push, slot: slot, rotationIndex: 3, options: GeneratorOptions())!.exercise.id
        let b = gen.pick(split: .push, slot: slot, rotationIndex: 3, offset: 1, options: GeneratorOptions())!.exercise.id
        #expect(a != b)
    }

    @Test func strengthFitsBudgetWithoutBreakingMinimums() {
        for split in SplitDay.allCases {
            for k in 0..<12 {
                let plan = gen.plan(split: split, rotationIndex: k)
                #expect(plan.estimatedStrengthSeconds <= 45 * 60)
                for e in plan.exercises { #expect(e.prescription.sets >= e.prescription.minSets) }
                // 우선순위가 가장 높은 첫 복합 운동은 줄이지 않는다
                #expect(plan.exercises[0].prescription.sets == 3)
            }
        }
    }

    @Test func perSideDoublesWorkTime() {
        let a = PlannedExercise(exerciseId: "a", slotId: "x", order: 0, perSide: false,
                                prescription: Prescription(sets: 3, minSets: 2, repsMin: 8, repsMax: 12, restSec: 60, targetRIR: 2, warmupSets: 0),
                                isFallback: false)
        let b = PlannedExercise(exerciseId: "a", slotId: "x", order: 0, perSide: true, prescription: a.prescription, isFallback: false)
        #expect(gen.estimateSeconds([b]) - gen.estimateSeconds([a]) == 3 * 45)
    }

    @Test func cardioRotatesAndRespectsEquipment() {
        #expect(gen.plan(split: .push, rotationIndex: 0).cardioId == "c_bike")
        #expect(gen.plan(split: .push, rotationIndex: 1).cardioId == "c_tread")
        let noBike = GeneratorOptions(equipment: Equipment.defaultOwned.subtracting([.bike]))
        #expect(gen.plan(split: .push, rotationIndex: 0, options: noBike).cardioId == "c_tread")
    }
}
