import FitCore
import Foundation
import SwiftData

/// 기록을 CSV로 내보낸다. 엑셀·넘버스에서 한글이 깨지지 않도록 UTF-8 BOM을 붙인다.
@MainActor
enum ExportService {
    static let bom = "\u{FEFF}"

    static func line(_ fields: [String]) -> String {
        fields.map { f in
            f.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"\(f.replacingOccurrences(of: "\"", with: "\"\""))\"" : f
        }
        .joined(separator: ",")
    }

    private static func num(_ v: Double?) -> String { v.map { Fmt.amount(($0 * 10).rounded() / 10) } ?? "" }

    static func workoutsCSV(_ ctx: ModelContext) -> String {
        var rows = [line(["날짜", "분할", "루틴", "회차", "운동", "세트", "무게(kg)", "횟수(버티기는 초)", "완료"])]
        for s in WorkoutStore.allSessions(ctx) {
            let kind = s.mode.nameKo + (s.isShort ? " 짧은 버전" : "")
            for log in s.sortedExercises {
                let name = AppContent.exercise(log.exerciseId)?.nameKo ?? log.exerciseId
                for set in log.sortedSets {
                    rows.append(line([s.dayKey, s.split.shortKo, kind, "\(s.rotationIndex + 1)", name, "\(set.index + 1)",
                                      num(set.weightKg), set.reps.map(String.init) ?? "", set.isDone ? "O" : ""]))
                }
            }
            if let id = s.cardioId, let c = AppContent.library.cardio(id: id) {
                rows.append(line([s.dayKey, s.split.shortKo, kind, "\(s.rotationIndex + 1)", "유산소: \(c.nameKo)", "", "", "", s.cardioDone ? "O" : ""]))
            }
        }
        return bom + rows.joined(separator: "\n") + "\n"
    }

    static func inbodyCSV(_ ctx: ModelContext) -> String {
        let records = (try? ctx.fetch(FetchDescriptor<InBodyRecord>(sortBy: [SortDescriptor(\.date)]))) ?? []
        var rows = [line(["날짜", "체중(kg)", "골격근량(kg)", "체지방량(kg)", "체지방률(%)", "기초대사량(kcal)", "내장지방 레벨", "메모"])]
        for r in records {
            rows.append(line([DayKey(r.date).string, num(r.weightKg), num(r.skeletalMuscleMassKg), num(r.bodyFatMassKg),
                              num(r.bodyFatPercent), num(r.bmrKcal), r.visceralFatLevel.map(String.init) ?? "", r.note]))
        }
        return bom + rows.joined(separator: "\n") + "\n"
    }

    static func mealsCSV(_ ctx: ModelContext) -> String {
        let entries = (try? ctx.fetch(FetchDescriptor<MealEntry>(sortBy: [SortDescriptor(\.dayKey), SortDescriptor(\.createdAt)]))) ?? []
        let cat = DietStore.catalog(ctx)
        var rows = [line(["날짜", "끼니", "음식", "양", "칼로리(kcal)", "단백질(g)", "지방(g)", "탄수화물(g)", "출처"])]
        for e in entries {
            guard let f = cat.food(e.foodId) else {
                rows.append(line([e.dayKey, e.meal.nameKo, e.foodId, num(e.grams), "", "", "", "", "음식 정보 없음"]))
                continue
            }
            let n = f.per100g.scaled(toGrams: e.grams)
            rows.append(line([e.dayKey, e.meal.nameKo, f.nameKo, Fmt.portion(e.grams, f),
                              num(n.kcal), num(n.proteinG), num(n.fatG), num(n.carbsG), f.source.nameKo]))
        }
        return bom + rows.joined(separator: "\n") + "\n"
    }

    /// 폴더에 CSV 3개를 쓴다
    static func write(to folder: URL, _ ctx: ModelContext, now: Date = Date()) throws -> [URL] {
        let d = DayKey(now).string.replacingOccurrences(of: "-", with: "")
        let files = [("운동기록", workoutsCSV(ctx)), ("인바디", inbodyCSV(ctx)), ("식단", mealsCSV(ctx))]
        return try files.map { name, text in
            let url = folder.appending(path: "핏코치-\(name)-\(d).csv")
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
    }
}
