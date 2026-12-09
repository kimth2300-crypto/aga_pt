import Foundation
import Testing
@testable import FitCore

@Suite struct ExerciseFiguresTests {
    @Test func everyBundledExerciseHasAFigure() throws {
        let lib = try ContentLibrary.bundled()
        let missing = lib.exercises.map(\.id).filter { ExerciseFigures.figure(for: $0) == nil }
        #expect(missing.isEmpty, "그림이 없는 운동: \(missing)")
    }

    @Test func mapHasNoUnknownExercises() throws {
        let ids = Set(try ContentLibrary.bundled().exercises.map(\.id))
        let unknown = ExerciseFigures.map.keys.filter { !ids.contains($0) }
        #expect(unknown.isEmpty, "번들에 없는 운동 id: \(unknown)")
    }

    @Test func everyPatternHas2to4FramesAndStaysInView() {
        for p in FigurePattern.allCases {
            let d = ExerciseFigures.definition(p)
            #expect((2...4).contains(d.frames.count), "\(p): \(d.frames.count)장")
            for fr in d.frames {
                for pt in fr.pose.points {
                    #expect(pt.x.isFinite && pt.y.isFinite)
                    // 그림 영역(가로 0–100, 세로 0–125)을 크게 벗어나지 않는지
                    #expect((-12...112).contains(pt.x) && (-12...132).contains(pt.y), "\(p) '\(fr.label)' 좌표 \(pt)")
                }
            }
            #expect(d.frames.contains { [.stretch, .contract, .hold].contains($0.emphasis) }, "\(p): 수축·이완 표시 없음")
        }
    }

    @Test func fixedFeetKeepLimbLengths() {
        // 발을 고정한 자세도 허벅지·정강이 길이가 그대로여야 한다
        let p = SidePose(anchor: .shoulder(V2(24, 32)), torso: 150, ankleTarget: V2(77, 8), rearAnkle: V2(30, 5))
        let j = p.joints()
        func dist(_ a: V2, _ b: V2) -> Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot() }
        #expect(abs(dist(j.hip, j.knee) - SegmentLength.thigh) < 0.05)
        #expect(abs(dist(j.knee, j.ankle) - SegmentLength.shin) < 0.05)
        #expect(j.knee.y > j.hip.y - 1)               // 앞무릎은 위쪽으로 굽음
        #expect(abs(dist(j.hip, j.knee2!) - SegmentLength.thigh) < 0.05)
        #expect(j.ankle == V2(77, 8))
    }

    @Test func standingPoseGeometry() {
        let j = SidePose(anchor: .ankle(V2(50, 6))).joints()
        #expect(abs(j.hip.y - 51) < 1e-9)          // 6 + 22 + 23
        #expect(abs(j.shoulder.y - 81) < 1e-9)
        #expect(abs(j.wrist.y - 50) < 1e-9)        // 81 − 16 − 15
    }
}
