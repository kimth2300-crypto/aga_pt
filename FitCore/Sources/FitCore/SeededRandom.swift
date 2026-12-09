/// 날짜 기반 추천이 기기·Swift 버전이 바뀌어도 똑같이 나오도록 직접 구현한 난수.
/// ⚠️ `hashValue`/`Hasher`는 실행마다 값이 바뀌고, 표준 `shuffled(using:)`은 구현이
/// 버전마다 달라질 수 있어서 쓰지 않는다. 여기를 바꾸면 모든 추천이 바뀐다.
public enum SeededRandom {
    /// FNV-1a 64비트
    public static func fnv1a64(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 {
            h ^= UInt64(b)
            h &*= 0x0000_0100_0000_01b3
        }
        return h
    }

    /// Fisher–Yates
    public static func shuffled<T>(_ items: [T], seed: UInt64) -> [T] {
        var a = items
        guard a.count > 1 else { return a }
        var rng = SplitMix64(seed: seed)
        for i in stride(from: a.count - 1, to: 0, by: -1) {
            let j = Int(rng.next() % UInt64(i + 1))
            a.swapAt(i, j)
        }
        return a
    }
}

public struct SplitMix64: Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
