import Foundation

/// 번들 콘텐츠 규칙 검사. 문제 목록이 비어 있어야 배포할 수 있다.
public enum ContentValidator {
    public static let fallbackSlot = "fallback"
    /// 맨몸 루틴(templates_home)에서만 쓰는 운동
    public static let homeSlot = "home"

    public static func validate(
        _ lib: ContentLibrary, minCandidatesPerSlot: Int = 4, requireVerified: Bool = true
    ) -> [String] {
        var issues: [String] = []

        func checkURL(_ s: String?, _ ctx: String) {
            guard let s else { return }
            if !s.hasPrefix("https://") || URL(string: s) == nil { issues.append("\(ctx): https 주소가 아님 — \(s)") }
        }
        func checkSources(_ ss: [SourceRef], _ ctx: String) {
            if ss.isEmpty { issues.append("\(ctx): 출처 없음") }
            for s in ss { checkURL(s.url, ctx) }
        }

        // 운동
        var seen = Set<String>()
        for e in lib.exercises {
            let ctx = "운동 \(e.id)"
            if !seen.insert(e.id).inserted { issues.append("\(ctx): id 중복") }
            guard let t = lib.template(for: e.split) else { issues.append("\(ctx): 분할 템플릿 없음"); continue }
            if e.slot == fallbackSlot || e.slot == homeSlot {
                if !e.isBodyweightOnly { issues.append("\(ctx): 대체·맨몸 전용 운동인데 맨몸 운동이 아님") }
            } else if !t.slots.contains(where: { $0.id == e.slot }) {
                issues.append("\(ctx): 슬롯 \(e.slot) 이 \(e.split) 템플릿에 없음")
            }
            if e.nameKo.isEmpty || e.nameEn.isEmpty { issues.append("\(ctx): 이름 없음") }
            if e.primaryMuscles.isEmpty { issues.append("\(ctx): 주동근 없음") }
            if e.feelItKo.isEmpty { issues.append("\(ctx): 자극 부위 설명 없음") }
            if e.stepsKo.count < 2 { issues.append("\(ctx): 동작 단계가 2개 미만") }
            if e.mistakesKo.isEmpty { issues.append("\(ctx): 흔한 실수 없음") }
            let g = e.grip
            if [g.typeKo, g.thumbKo, g.widthKo, g.wristKo, g.fingersKo].contains(where: \.isEmpty) {
                issues.append("\(ctx): 손·손가락 가이드 항목 누락")
            }
            if e.media.isEmpty { issues.append("\(ctx): 영상/자료 링크 없음") }
            for m in e.media {
                checkURL(m.url, ctx)
                if m.url == nil && (m.searchQuery ?? "").isEmpty { issues.append("\(ctx): 링크도 검색어도 없음") }
                if m.url != nil && requireVerified && m.verifiedAt == nil { issues.append("\(ctx): 링크 미검증 — \(m.url!)") }
            }
            checkSources(e.sources, ctx)
            if requireVerified && e.verifiedAt == nil { issues.append("\(ctx): 내용 미검증") }
            if let h = e.hold, h.minSeconds <= 0 || h.maxSeconds < h.minSeconds { issues.append("\(ctx): 버티기 시간 범위 오류") }
        }

        // 템플릿
        for t in lib.templates.splits {
            for s in t.slots {
                let ctx = "\(t.split.rawValue)/\(s.id)"
                let all = lib.exercises.filter { $0.split == t.split && $0.slot == s.id }
                if all.count < minCandidatesPerSlot { issues.append("\(ctx): 후보 \(all.count)개 (최소 \(minCandidatesPerSlot))") }
                let owned = all.filter { $0.equipment.allSatisfy { Equipment.defaultOwned.contains($0) } }
                if owned.count < 2 { issues.append("\(ctx): 기본 장비로 가능한 후보 \(owned.count)개 (최소 2)") }
                if let f = s.fallbackExerciseId {
                    if let fe = lib.exercise(id: f) {
                        if !fe.isBodyweightOnly { issues.append("\(ctx): 대체 운동 \(f) 이 맨몸 운동이 아님") }
                    } else {
                        issues.append("\(ctx): 대체 운동 \(f) 없음")
                    }
                } else {
                    issues.append("\(ctx): 대체 운동 없음")
                }
                let p = s.prescription
                if p.minSets > p.sets || p.repsMin > p.repsMax { issues.append("\(ctx): 처방 범위 오류") }
            }
            for c in t.cardioRotation where lib.cardio(id: c) == nil {
                issues.append("\(t.split.rawValue): 유산소 \(c) 없음")
            }
            if t.cardioRotation.isEmpty { issues.append("\(t.split.rawValue): 유산소 순환 비어 있음") }
        }
        checkSources(lib.templates.sources, "템플릿")

        // 맨몸 루틴 (헬스장에 못 가는 날)
        if !lib.homeTemplates.splits.isEmpty {
            if Set(lib.homeTemplates.splits.map(\.split)) != Set(SplitDay.allCases) {
                issues.append("맨몸 템플릿: 밀기·당기기·하체가 모두 있어야 함")
            }
            for t in lib.homeTemplates.splits {
                var usedToday = Set<String>()
                for s in t.slots {
                    let ctx = "맨몸 \(t.split.rawValue)/\(s.id)"
                    let ids = s.candidateIds ?? []
                    if ids.isEmpty { issues.append("\(ctx): 후보 운동 없음") }
                    for id in ids {
                        guard let e = lib.exercise(id: id) else { issues.append("\(ctx): 운동 \(id) 없음"); continue }
                        if !e.isBodyweightOnly { issues.append("\(ctx): \(id) 가 맨몸 운동이 아님") }
                        if !usedToday.insert(id).inserted { issues.append("\(ctx): \(id) 가 같은 날 다른 슬롯에도 있음") }
                    }
                    let p = s.prescription
                    if p.minSets > p.sets || p.repsMin > p.repsMax { issues.append("\(ctx): 처방 범위 오류") }
                }
                if t.cardioRotation.isEmpty { issues.append("맨몸 \(t.split.rawValue): 유산소 순환 비어 있음") }
                for c in t.cardioRotation + (t.shortCardioRotation ?? []) where lib.cardio(id: c) == nil {
                    issues.append("맨몸 \(t.split.rawValue): 유산소 \(c) 없음")
                }
            }
            checkSources(lib.homeTemplates.sources, "맨몸 템플릿")
        }

        // 유산소
        var cseen = Set<String>()
        for c in lib.cardio {
            let ctx = "유산소 \(c.id)"
            if !cseen.insert(c.id).inserted { issues.append("\(ctx): id 중복") }
            if c.totalSeconds > 16 * 60 { issues.append("\(ctx): 총 \(c.totalSeconds / 60)분 — 15분 루틴 초과") }
            if c.steps.isEmpty || c.howToKo.isEmpty { issues.append("\(ctx): 단계/방법 없음") }
            checkSources(c.sources, ctx)
            if requireVerified && c.verifiedAt == nil { issues.append("\(ctx): 미검증") }
        }

        // 명언
        var qseen = Set<String>()
        for q in lib.quotes {
            let ctx = "명언 \(q.id)"
            if !qseen.insert(q.id).inserted { issues.append("\(ctx): id 중복") }
            if q.textKo.isEmpty { issues.append("\(ctx): 문구 없음") }
            if q.attribution == .verified {
                if q.author == nil || q.sourceName == nil { issues.append("\(ctx): 확인된 인용인데 인물/출처 없음") }
                if q.sourceUrl == nil { issues.append("\(ctx): 출처 주소 없음") }
                checkURL(q.sourceUrl, ctx)
                if requireVerified && q.verifiedAt == nil { issues.append("\(ctx): 미검증") }
            }
        }
        if lib.quotes.count < 30 { issues.append("명언 \(lib.quotes.count)개 (최소 30)") }

        // 마무리 스트레칭
        let st = lib.stretching
        if !st.stretches.isEmpty {
            var sseen = Set<String>()
            for s in st.stretches {
                let ctx = "스트레칭 \(s.id)"
                if !sseen.insert(s.id).inserted { issues.append("\(ctx): id 중복") }
                if s.stepsKo.isEmpty { issues.append("\(ctx): 단계 없음") }
                if s.holdSecondsMin < 10 || s.holdSecondsMin > s.holdSecondsMax {
                    issues.append("\(ctx): 유지 시간 \(s.holdSecondsMin)–\(s.holdSecondsMax)초")
                }
                if s.repsMin < 1 || s.repsMin > s.repsMax { issues.append("\(ctx): 반복 \(s.repsMin)–\(s.repsMax)회") }
                checkSources([s.source], ctx)
                if requireVerified && s.verifiedAt.isEmpty { issues.append("\(ctx): 미검증") }
            }
            for split in SplitDay.allCases {
                let ctx = "스트레칭 \(split.rawValue)"
                guard let group = st.split(split) else {
                    issues.append("\(ctx): 분할 없음")
                    continue
                }
                if group.stretchIds.count < 3 { issues.append("\(ctx): 동작 \(group.stretchIds.count)개 (최소 3)") }
                for id in group.stretchIds where st.stretch(id: id) == nil {
                    issues.append("\(ctx): 없는 동작 \(id)")
                }
                if Set(group.stretchIds).count != group.stretchIds.count { issues.append("\(ctx): 같은 동작 중복") }
            }
            if st.weeklyTargetDays < 2 { issues.append("스트레칭: 주당 목표 \(st.weeklyTargetDays)일 (ACSM 권고 2–3일 이상)") }
            checkSources(st.sources, "스트레칭 안내")
        }

        return issues
    }
}
