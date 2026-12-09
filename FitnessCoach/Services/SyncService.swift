import FitCore
import Foundation
import Observation
import SwiftData
#if os(iOS)
import UIKit
#endif

// 기기 연동 (맥 ↔ 아이패드)
//
// 두 기기가 iCloud Drive의 같은 폴더를 고르면, 그 안 '핏코치 동기화' 폴더에
// 기기마다 자기 파일(<기기 id>.json) 하나만 쓰고 다른 기기 파일을 읽어 합친다.
// 한 파일을 두 기기가 같이 쓰지 않으므로 iCloud 충돌 사본이 생기지 않는다.
// 기록마다 내용 해시로 이 기기에서 바뀐 것을 찾아 '고친 시각'을 붙이고, 늦게 고친 쪽이 이긴다(FitCore.SyncCore).

// MARK: - 파일 형식

/// 날짜는 기준 시각부터의 초를 그대로 저장한다 — 읽고 다시 써도 값이 바뀌지 않게(내용 해시 비교용)
enum SyncCodec {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .custom { d, enc in
            var c = enc.singleValueContainer()
            try c.encode(d.timeIntervalSinceReferenceDate)
        }
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { dec in
            Date(timeIntervalSinceReferenceDate: try dec.singleValueContainer().decode(Double.self))
        }
        return d
    }()

    static func text<T: Encodable>(_ value: T) -> String {
        (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    static func value<T: Decodable>(_ type: T.Type, _ text: String) throws -> T {
        try decoder.decode(type, from: Data(text.utf8))
    }
}

struct ProfileDTO: Codable {
    var heightCm: Double
    var workoutHour: Int
    var workoutMinute: Int
    var prepMinutesBefore: Int
    var nagIntervalMinutes: Int
    var nagMaxCount: Int
    var quietHour: Int
    var notificationsEnabled: Bool
    var restWeekdays: [Int]
    var equipmentRaw: [String]
    var painTags: [String]
    var disclaimerAcceptedAt: Date?
    var createdAt: Date
    var dietTargetKcal: Double

    init(_ p: UserProfile) {
        heightCm = p.heightCm
        workoutHour = p.workoutHour
        workoutMinute = p.workoutMinute
        prepMinutesBefore = p.prepMinutesBefore
        nagIntervalMinutes = p.nagIntervalMinutes
        nagMaxCount = p.nagMaxCount
        quietHour = p.quietHour
        notificationsEnabled = p.notificationsEnabled
        restWeekdays = p.restWeekdays.sorted()
        equipmentRaw = p.equipmentRaw.sorted()
        painTags = p.painTags.sorted()
        disclaimerAcceptedAt = p.disclaimerAcceptedAt
        createdAt = p.createdAt
        dietTargetKcal = p.dietTargetKcal
    }

    func apply(to p: UserProfile) {
        p.heightCm = heightCm
        p.workoutHour = workoutHour
        p.workoutMinute = workoutMinute
        p.prepMinutesBefore = prepMinutesBefore
        p.nagIntervalMinutes = nagIntervalMinutes
        p.nagMaxCount = nagMaxCount
        p.quietHour = quietHour
        p.notificationsEnabled = notificationsEnabled
        p.restWeekdays = restWeekdays
        p.equipmentRaw = equipmentRaw
        p.painTags = painTags
        p.disclaimerAcceptedAt = disclaimerAcceptedAt
        p.createdAt = createdAt
        p.dietTargetKcal = dietTargetKcal
    }
}

struct InBodyDTO: Codable {
    var date: Date
    var weightKg: Double
    var skeletalMuscleMassKg: Double?
    var bodyFatMassKg: Double?
    var bodyFatPercent: Double?
    var bmrKcal: Double?
    var visceralFatLevel: Int?
    var note: String

    init(_ r: InBodyRecord) {
        date = r.date
        weightKg = r.weightKg
        skeletalMuscleMassKg = r.skeletalMuscleMassKg
        bodyFatMassKg = r.bodyFatMassKg
        bodyFatPercent = r.bodyFatPercent
        bmrKcal = r.bmrKcal
        visceralFatLevel = r.visceralFatLevel
        note = r.note
    }

    func apply(to r: InBodyRecord) {
        r.date = date
        r.weightKg = weightKg
        r.skeletalMuscleMassKg = skeletalMuscleMassKg
        r.bodyFatMassKg = bodyFatMassKg
        r.bodyFatPercent = bodyFatPercent
        r.bmrKcal = bmrKcal
        r.visceralFatLevel = visceralFatLevel
        r.note = note
    }
}

struct SetDTO: Codable {
    var index: Int
    var weightKg: Double?
    var reps: Int?
    var isDone: Bool
    var doneAt: Date?
}

struct ExerciseDTO: Codable {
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
    var swapOffset: Int
    var sets: [SetDTO]
}

struct SessionDTO: Codable {
    var dayKey: String
    var date: Date
    var splitRaw: String
    var rotationIndex: Int
    var generatorVersion: Int
    var cardioId: String?
    var cardioDone: Bool
    var completedAt: Date?
    var exercises: [ExerciseDTO]
    /// 기본값(헬스장·전체 버전)이면 비워 둔다 — 예전 기록의 내용 해시가 바뀌지 않게
    var modeRaw: String?
    var isShort: Bool?
    /// 직접 고친 날 (기본값 false면 비워 둠)
    var edited: Bool?
    var stretchDone: Bool?
    var dayStatusRaw: String?

    init(_ s: WorkoutSession) {
        edited = s.userEdited ? true : nil
        stretchDone = s.stretchDone ? true : nil
        dayStatusRaw = s.dayStatus == .none ? nil : s.dayStatusRaw
        modeRaw = s.modeRaw == WorkoutMode.gym.rawValue ? nil : s.modeRaw
        isShort = s.isShort ? true : nil
        dayKey = s.dayKey
        date = s.date
        splitRaw = s.splitRaw
        rotationIndex = s.rotationIndex
        generatorVersion = s.generatorVersion
        cardioId = s.cardioId
        cardioDone = s.cardioDone
        completedAt = s.completedAt
        exercises = s.sortedExercises.map { e in
            ExerciseDTO(
                exerciseId: e.exerciseId, slotId: e.slotId, order: e.order, repsMin: e.repsMin, repsMax: e.repsMax,
                restSec: e.restSec, targetRIR: e.targetRIR, warmupSets: e.warmupSets, perSide: e.perSide,
                isFallback: e.isFallback, swapOffset: e.swapOffset,
                sets: e.sortedSets.map { SetDTO(index: $0.index, weightKg: $0.weightKg, reps: $0.reps, isDone: $0.isDone, doneAt: $0.doneAt) }
            )
        }
    }

    /// 운동 목록은 통째로 바꾼다 (한 날의 운동은 한 덩어리로 동기화)
    func apply(to s: WorkoutSession, _ ctx: ModelContext) {
        s.date = date
        s.splitRaw = splitRaw
        s.rotationIndex = rotationIndex
        s.generatorVersion = generatorVersion
        s.cardioId = cardioId
        s.cardioDone = cardioDone
        s.completedAt = completedAt
        s.modeRaw = modeRaw ?? WorkoutMode.gym.rawValue
        s.isShort = isShort ?? false
        s.userEdited = edited ?? false
        s.stretchDone = stretchDone ?? false
        s.dayStatusRaw = dayStatusRaw ?? DayStatus.none.rawValue
        for e in s.exercises { ctx.delete(e) }
        s.exercises = []
        for e in exercises {
            let log = ExerciseLog(
                exerciseId: e.exerciseId, slotId: e.slotId, order: e.order, repsMin: e.repsMin, repsMax: e.repsMax,
                restSec: e.restSec, targetRIR: e.targetRIR, warmupSets: e.warmupSets, perSide: e.perSide, isFallback: e.isFallback
            )
            log.swapOffset = e.swapOffset
            ctx.insert(log)
            log.session = s
            for st in e.sets {
                let set = SetLog(index: st.index, weightKg: st.weightKg)
                set.reps = st.reps
                set.isDone = st.isDone
                set.doneAt = st.doneAt
                ctx.insert(set)
                set.exercise = log
            }
        }
    }
}

struct MealDTO: Codable {
    var dayKey: String
    var mealRaw: String
    var foodId: String
    var grams: Double
    var createdAt: Date

    init(_ m: MealEntry) {
        dayKey = m.dayKey
        mealRaw = m.mealRaw
        foodId = m.foodId
        grams = m.grams
        createdAt = m.createdAt
    }

    func apply(to m: MealEntry) {
        m.dayKey = dayKey
        m.mealRaw = mealRaw
        m.foodId = foodId
        m.grams = grams
        m.createdAt = createdAt
    }
}

struct PresetDTO: Codable {
    var name: String
    var mealRaw: String
    var foodIds: [String]
    var grams: [Double]
    var createdAt: Date

    init(_ p: MealPreset) {
        name = p.name
        mealRaw = p.mealRaw
        foodIds = p.foodIds
        grams = p.grams
        createdAt = p.createdAt
    }

    func apply(to p: MealPreset) {
        p.name = name
        p.mealRaw = mealRaw
        p.foodIds = foodIds
        p.grams = grams
        p.createdAt = createdAt
    }
}

struct CustomFoodDTO: Codable {
    var name: String
    var kindRaw: String
    var perServing: Bool
    var servingLabel: String
    var servingGrams: Double?
    var kcal: Double
    var proteinG: Double
    var fatG: Double
    var carbsG: Double
    var fiberG: Double?
    var sugarsG: Double?
    var sodiumMg: Double?
    var saturatedFatG: Double?
    var note: String
    var isArchived: Bool
    var createdAt: Date

    init(_ f: CustomFood) {
        name = f.name
        kindRaw = f.kindRaw
        perServing = f.perServing
        servingLabel = f.servingLabel
        servingGrams = f.servingGrams
        kcal = f.kcal
        proteinG = f.proteinG
        fatG = f.fatG
        carbsG = f.carbsG
        fiberG = f.fiberG
        sugarsG = f.sugarsG
        sodiumMg = f.sodiumMg
        saturatedFatG = f.saturatedFatG
        note = f.note
        isArchived = f.isArchived
        createdAt = f.createdAt
    }

    func apply(to f: CustomFood) {
        f.name = name
        f.kindRaw = kindRaw
        f.perServing = perServing
        f.servingLabel = servingLabel
        f.servingGrams = servingGrams
        f.kcal = kcal
        f.proteinG = proteinG
        f.fatG = fatG
        f.carbsG = carbsG
        f.fiberG = fiberG
        f.sugarsG = sugarsG
        f.sodiumMg = sodiumMg
        f.saturatedFatG = saturatedFatG
        f.note = note
        f.isArchived = isArchived
        f.createdAt = createdAt
    }
}

struct SyncPeer: Identifiable, Hashable {
    let id: String
    let name: String
    let exportedAt: Date
    var appExpiresAt: Date? = nil
}

/// 이 기기에 설치된 앱의 사용 기한
enum AppSigning {
    /// 아이패드: 설치 파일 속 프로비저닝 프로파일의 만료 시각. 맥 앱·시뮬레이터는 기한이 없어 nil
    static let expiresAt: Date? = {
        // 화면 점검용: --preview-expiry 2026-09-22T09:57:40Z (시뮬레이터에서 기한 카드 보기)
        if let v = LaunchOption.value("--preview-expiry"), let d = ISO8601DateFormatter().date(from: v) { return d }
        #if os(iOS) && !targetEnvironment(simulator)
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return AppExpiry.expirationDate(provisionData: data)
        #else
        return nil
        #endif
    }()
}

// MARK: - 동기화 엔진 (화면과 무관 — 점검에서 임시 폴더로 직접 부른다)

@MainActor
enum SyncEngine {
    nonisolated static let folderName = "핏코치 동기화"
    nonisolated static let schema = 1

    enum Kind: String {
        case profile, inbody, session, meal, preset, customFood
    }

    enum SyncError: Error {
        case unknownKind(String)
    }

    struct Prepared {
        var states: [SyncKey: SyncRecordState]
        var payloads: [SyncKey: String]
        /// 이번에 다른 기기에서 받아 반영한 기록
        var applied: Set<SyncKey> = []
    }

    struct Outcome {
        var applied = 0
        var deleted = 0
        var exported = 0
        var peers: [SyncPeer] = []
        var waitingDownloads = 0
    }

    static func key(_ kind: Kind, _ id: String) -> SyncKey { SyncKey(kind: kind.rawValue, key: id) }

    /// 예전 기록(연동 기능 전에 만든 것)에는 연동용 id가 없으므로 붙인다
    static func assignMissingIds(_ ctx: ModelContext) {
        var changed = false
        for r in (try? ctx.fetch(FetchDescriptor<InBodyRecord>())) ?? [] where r.syncId == nil {
            r.syncId = UUID().uuidString
            changed = true
        }
        for m in (try? ctx.fetch(FetchDescriptor<MealEntry>())) ?? [] where m.syncId == nil {
            m.syncId = UUID().uuidString
            changed = true
        }
        for p in (try? ctx.fetch(FetchDescriptor<MealPreset>())) ?? [] where p.syncId == nil {
            p.syncId = UUID().uuidString
            changed = true
        }
        if changed { try? ctx.save() }
    }

    /// 기록이 쌓인 기기인지 — 처음 연동하는 '새 기기'의 기본 프로필이 기존 기기 설정을 덮지 않게 판단
    static func hasHistory(_ ctx: ModelContext) -> Bool {
        ((try? ctx.fetchCount(FetchDescriptor<InBodyRecord>())) ?? 0) > 0
            || ((try? ctx.fetchCount(FetchDescriptor<MealEntry>())) ?? 0) > 0
            || WorkoutStore.allSessions(ctx).contains(where: \.isStarted)
    }

    static func snapshot(_ ctx: ModelContext, freshDevice: Bool) -> [SyncKey: (payload: String, placeholder: Bool)] {
        assignMissingIds(ctx)
        var out: [SyncKey: (payload: String, placeholder: Bool)] = [:]
        if let p = ((try? ctx.fetch(FetchDescriptor<UserProfile>())) ?? []).first {
            out[key(.profile, "me")] = (SyncCodec.text(ProfileDTO(p)), freshDevice)
        }
        for r in (try? ctx.fetch(FetchDescriptor<InBodyRecord>())) ?? [] {
            if let id = r.syncId { out[key(.inbody, id)] = (SyncCodec.text(InBodyDTO(r)), false) }
        }
        // 열어 보기만 한 날(체크도, 직접 고친 것도 없음)은 '변경'으로 치지 않는다 → 다른 기기의 실제 기록이 이긴다.
        // 체크를 모두 해제했거나 맨몸·짧은 버전으로 바꾼 날은 직접 고친 것이므로 정상적으로 전달한다.
        for s in WorkoutStore.allSessions(ctx) {
            out[key(.session, s.dayKey)] = (SyncCodec.text(SessionDTO(s)), !s.isStarted && !s.userEdited)
        }
        for m in (try? ctx.fetch(FetchDescriptor<MealEntry>())) ?? [] {
            if let id = m.syncId { out[key(.meal, id)] = (SyncCodec.text(MealDTO(m)), false) }
        }
        for p in (try? ctx.fetch(FetchDescriptor<MealPreset>())) ?? [] {
            if let id = p.syncId { out[key(.preset, id)] = (SyncCodec.text(PresetDTO(p)), false) }
        }
        for f in (try? ctx.fetch(FetchDescriptor<CustomFood>())) ?? [] {
            out[key(.customFood, f.uid)] = (SyncCodec.text(CustomFoodDTO(f)), false)
        }
        return out
    }

    /// 1단계: 지금 기록을 찍고, 지난번 이후 이 기기에서 바뀐 것에 고친 시각을 붙인다
    static func prepare(_ ctx: ModelContext, stateURL: URL, now: Date) -> Prepared {
        let previous = loadState(stateURL)
        let snap = snapshot(ctx, freshDevice: previous.isEmpty && !hasHistory(ctx))
        let states = SyncCore.detectLocalChanges(
            current: snap.mapValues { (hash: SyncCore.hash($0.payload), isPlaceholder: $0.placeholder) },
            previous: previous, now: now
        )
        return Prepared(states: states, payloads: snap.mapValues { $0.payload })
    }

    /// 2단계: 다른 기기 기록 중 더 늦게 고친 것을 반영한다
    static func merge(_ p: inout Prepared, peers: [SyncEnvelope], _ ctx: ModelContext) -> (applied: Int, deleted: Int) {
        var applied = 0
        var deleted = 0
        for env in peers.sorted(by: { $0.exportedAt < $1.exportedAt }) {
            for r in env.records {
                let k = SyncKey(kind: r.kind, key: r.key)
                let remote = SyncRecordState(hash: r.payload.map(SyncCore.hash) ?? "", modifiedAt: r.modifiedAt, deleted: r.deleted)
                guard SyncCore.remoteWins(local: p.states[k], remote: remote) else { continue }
                do {
                    if r.deleted {
                        if try delete(k, ctx) { deleted += 1 }
                    } else if let payload = r.payload {
                        try upsert(k, payload, ctx)
                        applied += 1
                    } else {
                        continue
                    }
                    p.states[k] = remote
                    p.applied.insert(k)
                } catch {
                    continue // 모르는 형식(새 버전 앱이 쓴 기록 등)은 건너뛴다
                }
            }
        }
        try? ctx.save()
        return (applied, deleted)
    }

    /// 3단계: 반영 후 기록을 다시 찍어 내보낼 내용을 맞춘다. 동기화하는 사이에 이 기기에서 고친 것도 변경으로 기록.
    static func finalize(_ p: inout Prepared, _ ctx: ModelContext, now: Date) {
        let after = snapshot(ctx, freshDevice: false)
        for (k, v) in after {
            let h = SyncCore.hash(v.payload)
            p.payloads[k] = v.payload
            if var s = p.states[k], !s.deleted {
                guard s.hash != h else { continue }
                s.hash = h
                if !p.applied.contains(k) { s.modifiedAt = v.placeholder ? .distantPast : now }
                p.states[k] = s
            } else if !p.applied.contains(k) {
                p.states[k] = SyncRecordState(hash: h, modifiedAt: v.placeholder ? .distantPast : now, deleted: false)
            }
        }
        for (k, s) in p.states where !s.deleted && after[k] == nil && !p.applied.contains(k) {
            p.states[k] = SyncRecordState(hash: "", modifiedAt: now, deleted: true)
            p.payloads[k] = nil
        }
    }

    static func envelope(_ p: Prepared, deviceId: String, deviceName: String, now: Date) -> SyncEnvelope {
        let records = p.states.keys.sorted().compactMap { k -> SyncRecord? in
            guard let s = p.states[k] else { return nil }
            if s.deleted { return SyncRecord(kind: k.kind, key: k.key, modifiedAt: s.modifiedAt, deleted: true, payload: nil) }
            guard let payload = p.payloads[k] else { return nil }
            return SyncRecord(kind: k.kind, key: k.key, modifiedAt: s.modifiedAt, deleted: false, payload: payload)
        }
        return SyncEnvelope(schema: schema, deviceId: deviceId, deviceName: deviceName, exportedAt: now, records: records,
                            appExpiresAt: AppSigning.expiresAt)
    }

    // MARK: 기록 반영

    static func upsert(_ k: SyncKey, _ payload: String, _ ctx: ModelContext) throws {
        let id = k.key
        let oid: String? = id
        switch Kind(rawValue: k.kind) {
        case .profile:
            let dto = try SyncCodec.value(ProfileDTO.self, payload)
            let p = ((try? ctx.fetch(FetchDescriptor<UserProfile>())) ?? []).first ?? {
                let n = UserProfile()
                ctx.insert(n)
                return n
            }()
            dto.apply(to: p)
        case .inbody:
            let dto = try SyncCodec.value(InBodyDTO.self, payload)
            let r = try ctx.fetch(FetchDescriptor<InBodyRecord>(predicate: #Predicate { $0.syncId == oid })).first ?? {
                let n = InBodyRecord(date: dto.date, weightKg: dto.weightKg)
                n.syncId = id
                ctx.insert(n)
                return n
            }()
            dto.apply(to: r)
        case .session:
            let dto = try SyncCodec.value(SessionDTO.self, payload)
            let s = try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.dayKey == id })).first ?? {
                let n = WorkoutSession(dayKey: dto.dayKey, date: dto.date, split: SplitDay(rawValue: dto.splitRaw) ?? .push,
                                       rotationIndex: dto.rotationIndex, generatorVersion: dto.generatorVersion, cardioId: dto.cardioId)
                ctx.insert(n)
                return n
            }()
            dto.apply(to: s, ctx)
        case .meal:
            let dto = try SyncCodec.value(MealDTO.self, payload)
            let m = try ctx.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.syncId == oid })).first ?? {
                let n = MealEntry(dayKey: dto.dayKey, meal: MealType(rawValue: dto.mealRaw) ?? .snack, foodId: dto.foodId, grams: dto.grams)
                n.syncId = id
                ctx.insert(n)
                return n
            }()
            dto.apply(to: m)
        case .preset:
            let dto = try SyncCodec.value(PresetDTO.self, payload)
            let p = try ctx.fetch(FetchDescriptor<MealPreset>(predicate: #Predicate { $0.syncId == oid })).first ?? {
                let n = MealPreset(name: dto.name, meal: MealType(rawValue: dto.mealRaw) ?? .snack, items: [])
                n.syncId = id
                ctx.insert(n)
                return n
            }()
            dto.apply(to: p)
        case .customFood:
            let dto = try SyncCodec.value(CustomFoodDTO.self, payload)
            let f = try ctx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.uid == id })).first ?? {
                let n = CustomFood()
                n.uid = id
                ctx.insert(n)
                return n
            }()
            dto.apply(to: f)
        case nil:
            throw SyncError.unknownKind(k.kind)
        }
    }

    /// 지웠으면 true
    static func delete(_ k: SyncKey, _ ctx: ModelContext) throws -> Bool {
        let id = k.key
        let oid: String? = id
        func remove<T: PersistentModel>(_ items: [T]) -> Bool {
            items.forEach(ctx.delete)
            return !items.isEmpty
        }
        switch Kind(rawValue: k.kind) {
        case .profile: return false // 프로필은 지우지 않는다
        case .inbody: return remove(try ctx.fetch(FetchDescriptor<InBodyRecord>(predicate: #Predicate { $0.syncId == oid })))
        case .session: return remove(try ctx.fetch(FetchDescriptor<WorkoutSession>(predicate: #Predicate { $0.dayKey == id })))
        case .meal: return remove(try ctx.fetch(FetchDescriptor<MealEntry>(predicate: #Predicate { $0.syncId == oid })))
        case .preset: return remove(try ctx.fetch(FetchDescriptor<MealPreset>(predicate: #Predicate { $0.syncId == oid })))
        case .customFood: return remove(try ctx.fetch(FetchDescriptor<CustomFood>(predicate: #Predicate { $0.uid == id })))
        case nil: throw SyncError.unknownKind(k.kind)
        }
    }

    // MARK: 상태·파일

    static func loadState(_ url: URL) -> [SyncKey: SyncRecordState] {
        guard let data = try? Data(contentsOf: url),
              let raw = try? SyncCodec.decoder.decode([String: SyncRecordState].self, from: data) else { return [:] }
        return Dictionary(raw.compactMap { k, v in SyncKey(id: k).map { ($0, v) } }, uniquingKeysWith: { a, _ in a })
    }

    static func saveState(_ states: [SyncKey: SyncRecordState], _ url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let raw = Dictionary(states.map { ($0.key.id, $0.value) }, uniquingKeysWith: { a, _ in a })
        try? SyncCodec.encoder.encode(raw).write(to: url, options: .atomic)
    }

    /// 다른 기기 파일 읽기. 아직 내려받지 않은 iCloud 파일(.이름.json.icloud)은 내려받기를 요청하고 다음에 읽는다.
    /// 고른 폴더 → 기기 파일을 두는 '핏코치 동기화' 폴더.
    /// '핏코치 동기화' 폴더 자체를 골랐으면 그 폴더를 그대로 쓴다.
    /// (예전에는 그 안에 '핏코치 동기화'를 또 만들어, 한 기기는 '핏코치'를, 다른 기기는 '핏코치 동기화'를 고르면 서로의 파일을 못 봤다)
    nonisolated static func syncFolder(forChosen root: URL) -> URL {
        root.lastPathComponent == folderName ? root : root.appending(path: folderName, directoryHint: .isDirectory)
    }

    /// 예전 버전이 잘못 만든 '핏코치 동기화/핏코치 동기화' 폴더
    nonisolated static func legacyNestedFolder(_ folder: URL) -> URL {
        folder.appending(path: folderName, directoryHint: .isDirectory)
    }

    /// 제자리와 예전 잘못된 자리의 다른 기기 파일을 모두 읽는다 (같은 기기는 더 최근 것). 예전 자리의 이 기기 파일은 지운다.
    nonisolated static func readAllPeers(folder: URL, excluding deviceId: String) -> (envelopes: [SyncEnvelope], waiting: Int) {
        let nested = legacyNestedFolder(folder)
        let a = readPeers(folder: folder, excluding: deviceId)
        let b = readPeers(folder: nested, excluding: deviceId)
        var latest: [String: SyncEnvelope] = [:]
        for e in a.envelopes + b.envelopes where (latest[e.deviceId]?.exportedAt ?? .distantPast) < e.exportedAt {
            latest[e.deviceId] = e
        }
        let fm = FileManager.default
        let ownOld = nested.appending(path: "\(deviceId).json")
        if fm.fileExists(atPath: ownOld.path) {
            try? fm.removeItem(at: ownOld)
            if let rest = try? fm.contentsOfDirectory(atPath: nested.path), rest.allSatisfy({ $0.hasPrefix(".") }) {
                try? fm.removeItem(at: nested)
            }
        }
        return (Array(latest.values), a.waiting + b.waiting)
    }

    nonisolated static func readPeers(folder: URL, excluding deviceId: String) -> (envelopes: [SyncEnvelope], waiting: Int) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return ([], 0) }
        var out: [SyncEnvelope] = []
        var waiting = 0
        let own = "\(deviceId).json"
        for n in names {
            if n.hasPrefix("."), n.hasSuffix(".icloud") {
                let real = String(n.dropFirst().dropLast(".icloud".count))
                if real.hasSuffix(".json"), real != own {
                    try? fm.startDownloadingUbiquitousItem(at: folder.appending(path: real))
                    waiting += 1
                }
                continue
            }
            guard n.hasSuffix(".json"), n != own else { continue }
            let fileURL = folder.appending(path: n)
            // 받아 둔 파일이 iCloud의 최신 판이 아니면(다른 기기가 방금 고침) 최신 판 내려받기를 요청한다.
            // 이번에는 가지고 있는 판을 읽고, 내려받기가 끝나면 다음 동기화에서 새 내용을 반영한다.
            if let status = try? fileURL.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus,
               status != .current {
                try? fm.startDownloadingUbiquitousItem(at: fileURL)
                waiting += 1
            }
            guard let data = try? coordinatedRead(fileURL),
                  let env = try? SyncCodec.decoder.decode(SyncEnvelope.self, from: data),
                  env.deviceId != deviceId, env.schema <= schema else { continue }
            out.append(env)
        }
        return (out, waiting)
    }

    nonisolated static func coordinatedRead(_ url: URL) throws -> Data {
        var coordError: NSError?
        var result: Result<Data, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            result = Result { try Data(contentsOf: u) }
        }
        if let coordError { throw coordError }
        return try result.get()
    }

    nonisolated static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordError: NSError?
        var result: Result<Void, Error> = .success(())
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { u in
            result = Result { try data.write(to: u, options: .atomic) }
        }
        if let coordError { throw coordError }
        try result.get()
    }

    /// 한 번에 전부 (점검용 — 파일 읽기·쓰기도 이 스레드에서)
    @discardableResult
    static func runBlocking(_ ctx: ModelContext, folder: URL, deviceId: String, deviceName: String,
                            stateURL: URL, now: Date = Date()) throws -> Outcome {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var p = prepare(ctx, stateURL: stateURL, now: now)
        let found = readAllPeers(folder: folder, excluding: deviceId)
        let (a, d) = merge(&p, peers: found.envelopes, ctx)
        finalize(&p, ctx, now: now)
        let env = envelope(p, deviceId: deviceId, deviceName: deviceName, now: now)
        try coordinatedWrite(try SyncCodec.encoder.encode(env), to: folder.appending(path: "\(deviceId).json"))
        saveState(p.states, stateURL)
        return Outcome(applied: a, deleted: d, exported: env.records.count,
                       peers: found.envelopes.map { SyncPeer(id: $0.deviceId, name: $0.deviceName, exportedAt: $0.exportedAt, appExpiresAt: $0.appExpiresAt) },
                       waitingDownloads: found.waiting)
    }
}

// MARK: - 앱에서 쓰는 연동 (폴더 기억·언제 동기화할지·상태 표시)

@MainActor
@Observable
final class SyncService {
    static let shared = SyncService()

    private(set) var isSyncing = false
    private(set) var lastSyncAt: Date?
    private(set) var peers: [SyncPeer] = []
    private(set) var folderName: String?
    var status = ""
    private var lastAutoSync = Date.distantPast

    private let bookmarkKey = "syncFolderBookmark"
    private let folderNameKey = "syncFolderName"
    private let deviceIdKey = "syncDeviceId"
    private let lastSyncKey = "syncLastAt"

    private init() {
        folderName = UserDefaults.standard.string(forKey: folderNameKey)
        lastSyncAt = UserDefaults.standard.object(forKey: lastSyncKey) as? Date
    }

    var isConnected: Bool { folderName != nil }

    var deviceId: String {
        if let id = UserDefaults.standard.string(forKey: deviceIdKey) { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: deviceIdKey)
        return id
    }

    var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    static var stateURL: URL {
        URL.applicationSupportDirectory.appending(path: "FitCoach/sync-state.json")
    }

    /// 폴더 고르기 결과를 기억한다 (앱을 다시 켜도 쓸 수 있게 북마크로)
    func connect(folder url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let data = try url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        UserDefaults.standard.set(data, forKey: bookmarkKey)
        UserDefaults.standard.set(url.lastPathComponent, forKey: folderNameKey)
        folderName = url.lastPathComponent
        lastAutoSync = .distantPast
        status = "폴더를 연결했습니다."
    }

    func disconnect() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: folderNameKey)
        folderName = nil
        peers = []
        status = "연동을 끊었습니다. 이 기기의 기록은 그대로 남아 있어요."
    }

    private func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            status = "동기화 폴더를 찾을 수 없어요. 폴더를 다시 골라 주세요."
            return nil
        }
        if stale {
            let access = url.startAccessingSecurityScopedResource()
            if let fresh = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: bookmarkKey)
            }
            if access { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    /// manual이 아니면 20초 안에 다시 부른 것은 건너뛴다. leaving이면 동기화 뒤 iCloud 백업도 한다.
    func sync(_ ctx: ModelContext, manual: Bool = false, leaving: Bool = false) async {
        guard !isSyncing, isConnected else { return }
        if !manual, Date().timeIntervalSince(lastAutoSync) < 20 { return }
        guard let root = resolveFolder() else { return }
        lastAutoSync = Date()
        isSyncing = true
        defer { isSyncing = false }
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let folder = SyncEngine.syncFolder(forChosen: root)
        let id = deviceId
        let name = deviceName
        let now = Date()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var p = SyncEngine.prepare(ctx, stateURL: Self.stateURL, now: now)
            // 파일 읽기·쓰기는 iCloud 내려받기로 오래 걸릴 수 있어 화면 스레드 밖에서
            let found = await Task.detached { SyncEngine.readAllPeers(folder: folder, excluding: id) }.value
            let (a, d) = SyncEngine.merge(&p, peers: found.envelopes, ctx)
            SyncEngine.finalize(&p, ctx, now: now)
            let env = SyncEngine.envelope(p, deviceId: id, deviceName: name, now: now)
            // 바뀐 기록이 없으면 파일을 다시 쓰지 않는다 — iCloud 업로드가 쌓여 다른 기기로 가는 변경이 늦어지는 것을 막는다
            let signature = "\(env.appExpiresAt?.timeIntervalSinceReferenceDate ?? 0)|" + SyncCore.hash(env.records.map { "\($0.kind)|\($0.key)|\($0.modifiedAt.timeIntervalSinceReferenceDate)|\($0.deleted)|\($0.payload ?? "")" }.joined(separator: "\n"))
            let ownFile = folder.appending(path: "\(id).json")
            if signature != lastWrittenSignature || !FileManager.default.fileExists(atPath: ownFile.path) {
                let data = try SyncCodec.encoder.encode(env)
                try await Task.detached { try SyncEngine.coordinatedWrite(data, to: ownFile) }.value
                lastWrittenSignature = signature
            }
            SyncEngine.saveState(p.states, Self.stateURL)
            peers = found.envelopes.map { SyncPeer(id: $0.deviceId, name: $0.deviceName, exportedAt: $0.exportedAt, appExpiresAt: $0.appExpiresAt) }
                .sorted { $0.exportedAt > $1.exportedAt }
            lastSyncAt = now
            UserDefaults.standard.set(now, forKey: lastSyncKey)
            status = a + d > 0 ? "다른 기기 기록 \(a)건을 받고 \(d)건의 삭제를 반영했어요." : "최신 상태예요."
            if found.waiting > 0 {
                status += " 다른 기기의 새 기록 \(found.waiting)개를 iCloud에서 내려받는 중이에요(곧 자동으로 다시 동기화)."
                scheduleFollowUp(ctx, after: 8)
            }
            if found.envelopes.isEmpty, found.waiting == 0 {
                status += " 아직 다른 기기 파일이 없어요 — 다른 기기에서도 iCloud Drive의 ‘핏코치’ 폴더를 골랐는지 확인하세요."
            }
            if a + d > 0, let profile = ((try? ctx.fetch(FetchDescriptor<UserProfile>())) ?? []).first {
                NotificationScheduler.refresh(profile: profile, ctx) // 알림 설정이 바뀌었을 수 있다
                // 다른 기기에서 한 운동이 들어왔으면, 아직 시작하지 않은 오늘 루틴의 분할 순서를 다시 맞춘다
                if let today = WorkoutStore.session(for: DayKey(Date()), ctx) {
                    WorkoutStore.refreshIfStale(today, profile: profile, ctx)
                }
            }
        } catch {
            status = "동기화하지 못했어요: \(error.localizedDescription)"
        }
        if leaving { await backupToCloud(ctx, root: root) }
    }

    // MARK: iCloud Drive 백업

    nonisolated static let cloudBackupFolderName = "핏코치 백업"
    nonisolated static let cloudBackupKeep = 20
    private let cloudBackupKey = "cloudBackupLastAt"
    /// 앱을 떠날 때마다 올리되, 너무 자주 쌓이지 않게 이 간격 안에서는 한 번만
    static let cloudBackupInterval: TimeInterval = 30 * 60
    private(set) var lastCloudBackup: (date: Date, name: String)?

    /// '핏코치' 폴더 안 '핏코치 백업/<기기 이름>' — '핏코치 동기화'를 골랐으면(맥) 한 단계 위 '핏코치' 폴더에 둔다
    nonisolated static func cloudBackupFolder(forChosen root: URL, deviceName: String, deviceId: String) -> URL {
        var base = root
        #if os(macOS)
        if root.lastPathComponent == SyncEngine.folderName { base = root.deletingLastPathComponent() }
        #endif
        let safe = deviceName.replacingOccurrences(of: "/", with: "-")
        return base.appending(path: cloudBackupFolderName, directoryHint: .isDirectory)
            .appending(path: "\(safe) (\(deviceId.prefix(4)))", directoryHint: .isDirectory)
    }

    var cloudBackupPath: String? {
        guard let name = folderName else { return nil }
        #if os(macOS)
        let base = name == SyncEngine.folderName ? "핏코치" : name
        #else
        let base = name
        #endif
        return "iCloud Drive › \(base) › \(Self.cloudBackupFolderName) › \(deviceName)"
    }

    /// 기록 파일 한 개짜리 사본(VACUUM INTO)을 iCloud 폴더에 올리고 최근 20개만 남긴다.
    nonisolated static func writeCloudBackup(store: URL, to dir: URL, now: Date) throws -> URL {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appending(path: "FitCoach-cloud-\(UUID().uuidString).store")
        defer { try? fm.removeItem(at: tmp) }
        try BackupService.snapshot(of: store, to: tmp)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        let dest = dir.appending(path: "FitCoach-\(f.string(from: now))-cloud.store")
        try SyncEngine.coordinatedWrite(try Data(contentsOf: tmp), to: dest)
        let old = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("FitCoach-") && $0.hasSuffix(".store") }
            .sorted(by: >)
            .dropFirst(cloudBackupKeep)
        for n in old { try? fm.removeItem(at: dir.appending(path: n)) }
        return dest
    }

    private func backupToCloud(_ ctx: ModelContext, root: URL, force: Bool = false) async {
        let last = UserDefaults.standard.object(forKey: cloudBackupKey) as? Date ?? .distantPast
        guard force || Date().timeIntervalSince(last) >= Self.cloudBackupInterval,
              let store = DataStore.storeURL ?? ctx.container.configurations.first?.url else { return }
        try? ctx.save()
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let dir = Self.cloudBackupFolder(forChosen: root, deviceName: deviceName, deviceId: deviceId)
        let now = Date()
        do {
            let url = try await Task.detached { try Self.writeCloudBackup(store: store, to: dir, now: now) }.value
            UserDefaults.standard.set(now, forKey: cloudBackupKey)
            lastCloudBackup = (now, url.lastPathComponent)
        } catch {
            status += " iCloud 백업 실패: \(error.localizedDescription)"
        }
    }

    struct CloudBackup: Identifiable, Hashable {
        let url: URL
        let device: String
        let date: Date
        var id: URL { url }
    }

    /// '핏코치 백업' 안의 모든 기기 백업 (최근 것 먼저)
    func cloudBackups() -> [CloudBackup] {
        guard let root = resolveFolder() else { return [] }
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        let base = Self.cloudBackupFolder(forChosen: root, deviceName: "x", deviceId: "x").deletingLastPathComponent()
        let fm = FileManager.default
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        var out: [CloudBackup] = []
        for device in (try? fm.contentsOfDirectory(atPath: base.path)) ?? [] where !device.hasPrefix(".") {
            for n in (try? fm.contentsOfDirectory(atPath: base.appending(path: device).path)) ?? [] {
                // 아직 내려받지 않은 파일은 .FitCoach-….store.icloud
                let name = n.hasPrefix(".") && n.hasSuffix(".icloud") ? String(n.dropFirst().dropLast(".icloud".count)) : n
                guard name.hasPrefix("FitCoach-"), name.hasSuffix("-cloud.store"),
                      let d = f.date(from: String(name.dropFirst("FitCoach-".count).prefix(15))) else { continue }
                out.append(CloudBackup(url: base.appending(path: device).appending(path: name), device: device, date: d))
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    /// 설정 화면 '지금 iCloud에 백업'
    func backupToCloudNow(_ ctx: ModelContext) async {
        guard let root = resolveFolder() else { return }
        await backupToCloud(ctx, root: root, force: true)
        if let b = lastCloudBackup { status = "iCloud Drive에 백업했어요: \(b.name)" }
    }

    #if os(macOS)
    /// 맥에서 앱을 끝낼 때: 기다릴 수 없으므로 이 자리에서 바로 동기화하고 iCloud에 백업한다.
    func finishOnQuit(_ ctx: ModelContext) {
        guard isConnected, let root = resolveFolder() else { return }
        let access = root.startAccessingSecurityScopedResource()
        defer { if access { root.stopAccessingSecurityScopedResource() } }
        try? ctx.save()
        _ = try? SyncEngine.runBlocking(ctx, folder: SyncEngine.syncFolder(forChosen: root), deviceId: deviceId,
                                        deviceName: deviceName, stateURL: Self.stateURL)
        let last = UserDefaults.standard.object(forKey: cloudBackupKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(last) >= Self.cloudBackupInterval, let store = DataStore.storeURL else { return }
        let dir = Self.cloudBackupFolder(forChosen: root, deviceName: deviceName, deviceId: deviceId)
        if (try? Self.writeCloudBackup(store: store, to: dir, now: Date())) != nil {
            UserDefaults.standard.set(Date(), forKey: cloudBackupKey)
        }
    }
    #endif

    private var lastWrittenSignature: String?
    private var followUp: Task<Void, Never>?
    private var pushSoon: Task<Void, Never>?
    private var saveObserver: NSObjectProtocol?

    private func scheduleFollowUp(_ ctx: ModelContext, after seconds: Double) {
        followUp?.cancel()
        followUp = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            await self?.sync(ctx, manual: true)
        }
    }

    /// 이 기기에서 기록을 저장하면(세트 체크·식단 입력 등) 몇 초 뒤 바로 올린다 — 2분을 기다리지 않게
    func watchLocalChanges(_ ctx: ModelContext) {
        guard saveObserver == nil else { return }
        saveObserver = NotificationCenter.default.addObserver(forName: ModelContext.didSave, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isConnected, !self.isSyncing else { return } // 동기화가 스스로 저장한 것은 무시
                self.pushSoon?.cancel()
                self.pushSoon = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    guard !Task.isCancelled else { return }
                    await self?.sync(ctx, manual: true)
                }
            }
        }
    }

    /// 앱을 떠날 때 올린다. 아이패드는 백그라운드로 가도 몇 초 더 일할 수 있게 시스템에 요청한다.
    func syncOnLeave(_ ctx: ModelContext) {
        guard isConnected else { return }
        #if os(iOS)
        let app = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        task = app.beginBackgroundTask(withName: "핏코치 동기화") {
            app.endBackgroundTask(task)
            task = .invalid
        }
        Task {
            await sync(ctx, manual: true, leaving: true)
            if task != .invalid { app.endBackgroundTask(task) }
        }
        #else
        Task { await sync(ctx, manual: true, leaving: true) }
        #endif
    }
}
