import Charts
import FitCore
import SwiftData
import SwiftUI

struct DietView: View {
    @Environment(\.modelContext) private var context
    @Bindable var profile: UserProfile
    @Query(sort: \MealEntry.createdAt) private var entries: [MealEntry]
    @Query(sort: \InBodyRecord.date) private var records: [InBodyRecord]
    @Query(sort: \MealPreset.createdAt) private var presets: [MealPreset]
    @Query(sort: \CustomFood.createdAt) private var customFoods: [CustomFood]
    @State private var day = Date()
    @State private var addingMeal: MealType?
    @State private var targetText = ""
    @State private var presetMeal: MealType?
    @State private var presetName = ""
    @State private var toast: String?
    @State private var editingCustom: CustomFood?
    @State private var creatingCustom = false

    typealias Row = (entry: MealEntry, item: LoggedFood)

    private var dayKey: String { DayKey(day).string }
    private var catalog: FoodCatalog { FoodCatalog(custom: customFoods) }

    private func rows(_ key: String, _ cat: FoodCatalog) -> [Row] {
        entries.filter { $0.dayKey == key }.compactMap { e in
            cat.food(e.foodId).map { (e, LoggedFood(food: $0, grams: e.grams)) }
        }
    }

    private var targets: DietTargets? {
        guard profile.dietTargetKcal > 0 else { return nil }
        let ffm = BodyStatus(measurements: records.map(\.measurement), heightCm: profile.heightCm)?.fatFreeMassKg
        return DietTargets(
            kcal: profile.dietTargetKcal,
            proteinRangeG: ffm.map { DietPlanner.proteinRange(fatFreeMassKg: $0) },
            fiberMinG: DietPlanner.fiberAdequateIntakeMale30to49G
        )
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DatePicker("날짜", selection: $day, displayedComponents: .date)
                }
                let cat = catalog
                let today = rows(dayKey, cat)
                if let t = targets {
                    summarySection(today, t)
                    suggestionSection(today, t)
                } else {
                    targetSetupSection
                }
                ForEach(MealType.allCases) { meal in
                    mealSection(meal, today.filter { $0.entry.meal == meal }, cat)
                }
                presetSection(cat)
                customFoodSection
                if targets != nil {
                    weekSection(cat)
                    adviceSection
                }
                sourcesSection
            }
            .readableList()
            .appScreen()
            .navigationTitle("식단")
            .onAppear {
                // 화면 점검용: --add-food breakfast 로 실행하면 음식 추가 화면을 바로 연다
                if addingMeal == nil, let m = LaunchOption.value("--add-food").flatMap(MealType.init(rawValue:)) {
                    addingMeal = m
                }
            }
            .sheet(item: $addingMeal) { meal in
                FoodPickerView(meal: meal, dayKey: dayKey, initialQuery: LaunchOption.value("--food-query") ?? "")
            }
            .sheet(item: $editingCustom) { f in CustomFoodEditor(existing: f) }
            .sheet(isPresented: $creatingCustom) { CustomFoodEditor() }
            .alert("프리셋 이름", isPresented: Binding(get: { presetMeal != nil }, set: { if !$0 { presetMeal = nil } })) {
                TextField("예: 평소 아침", text: $presetName)
                Button("저장") {
                    if let m = presetMeal, let p = DietStore.savePreset(name: presetName, day: dayKey, meal: m, context) {
                        toast = "'\(p.name)' 프리셋을 저장했어요 (\(p.items.count)개 음식)"
                    }
                    presetMeal = nil
                }
                Button("취소", role: .cancel) { presetMeal = nil }
            } message: {
                Text("지금 이 끼니에 기록한 음식과 양을 그대로 저장합니다.")
            }
            .alert(toast ?? "", isPresented: Binding(get: { toast != nil }, set: { if !$0 { toast = nil } })) {
                Button("확인") { toast = nil }
            }
        }
    }

    // MARK: 목표 설정

    private var targetSetupSection: some View {
        Section {
            TextField("하루 목표 칼로리 (kcal)", text: $targetText)
                .numberKeyboard()
                .textFieldStyle(.roundedBorder)
            if let e = NumberField.kcalTarget.parse(targetText).error { Text(e).foregroundStyle(.red) }
            Button("목표 저장") {
                if let v = NumberField.kcalTarget.parse(targetText).value {
                    profile.dietTargetKcal = v
                    try? context.save()
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(NumberField.kcalTarget.parse(targetText).value == nil)
            // ⚠️ 맥의 List 섹션 footer는 한 줄에서 잘린다 → 긴 설명은 본문 행으로 둔다
            Text("참고: 2020 한국인 영양소 섭취기준에서 성인 남자(30–49세)의 에너지 필요추정량은 하루 2,500kcal입니다. 감량하려면 섭취가 소비보다 적어야 합니다. 이후에는 인바디 체중 기록으로 주당 감량 속도(체중의 0.5–1%, Helms 2014)를 보고 목표 조정을 제안합니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("먼저 하루 목표 칼로리를 정해 주세요")
        }
    }

    // MARK: 오늘 합계

    private func summarySection(_ today: [Row], _ t: DietTargets) -> some View {
        Section("\(Fmt.date(day)) 합계") {
            if today.isEmpty {
                Text("아직 기록한 음식이 없습니다. 아래에서 끼니별로 추가하세요.").foregroundStyle(.secondary)
            }
            ForEach(DietAdvisor.checks(items: today.map(\.item), targets: t)) { c in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: c.status.icon).foregroundStyle(c.status.color)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(c.nameKo).bold()
                            Spacer()
                            Text(c.valueText).monospacedDigit()
                        }
                        Text("기준 \(c.targetText)").font(.caption).foregroundStyle(.secondary)
                        if let n = c.noteKo {
                            Text(n).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            if today.contains(where: { $0.item.food.source == .custom }) {
                Text("직접 입력한 음식은 입력한 값 그대로 합산했습니다.").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 제안

    @ViewBuilder private func suggestionSection(_ today: [Row], _ t: DietTargets) -> some View {
        // 제안 음식은 공식 DB만 쓴다 (직접 입력 값은 검증되지 않았으므로)
        let list = DietAdvisor.suggestions(items: today.map(\.item), targets: t, foods: AppContent.library.foods)
        if !list.isEmpty {
            Section("코치 제안") {
                ForEach(list) { s in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(s.titleKo).bold()
                        Text(s.bodyKo).font(.subheadline)
                        ForEach(s.foods, id: \.food.id) { f in
                            Text("• \(f.food.nameKo) \(Fmt.portion(f.grams, f.food)) — \(Int(f.nutrients.kcal.rounded()))kcal · 단백질 \(Fmt.num(f.nutrients.proteinG))g"
                                 + (f.nutrients.fiberG.map { " · 식이섬유 \(Fmt.num($0))g" } ?? "")
                                 + (f.nutrients.sodiumMg.map { " · 나트륨 \(Int($0.rounded()))mg" } ?? ""))
                                .font(.caption)
                        }
                        Text("근거: \(s.sourceKo)").font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    // MARK: 끼니

    private func mealSection(_ meal: MealType, _ items: [Row], _ cat: FoodCatalog) -> some View {
        let total = DietAdvisor.totals(items.map(\.item))
        return Section {
            ForEach(items, id: \.entry.id) { row in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Text(row.item.food.nameKo)
                            if row.item.food.source == .custom {
                                Text("내가 입력").font(.caption2).padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(.quaternary, in: Capsule())
                            }
                        }
                        Text("\(Fmt.portion(row.item.grams, row.item.food)) · 단백질 \(Fmt.num(row.item.nutrients.proteinG))g · 탄수화물 \(Fmt.num(row.item.nutrients.carbsG))g · 지방 \(Fmt.num(row.item.nutrients.fatG))g")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(Int(row.item.nutrients.kcal.rounded())) kcal").monospacedDigit()
                    Button(role: .destructive) {
                        context.delete(row.entry)
                        try? context.save()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("삭제")
                }
            }
            HStack {
                Button("\(meal.nameKo) 음식 추가", systemImage: "plus") { addingMeal = meal }
                Spacer()
                quickMenu(meal, hasItems: !items.isEmpty, cat)
            }
        } header: {
            HStack {
                Text(meal.nameKo)
                Spacer()
                Text("\(Int(total.kcal.rounded())) kcal").monospacedDigit()
            }
        }
    }

    // MARK: 빠른 입력 (프리셋·어제와 같게)

    private func quickMenu(_ meal: MealType, hasItems: Bool, _ cat: FoodCatalog) -> some View {
        let yesterday = DayKey(day).adding(days: -1).string
        let yesterdayCount = DietStore.entries(day: yesterday, meal: meal, context).count
        let forMeal = presets.filter { $0.meal == meal }
        let others = presets.filter { $0.meal != meal }
        return Menu {
            Button("어제 \(meal.nameKo) 그대로 (\(yesterdayCount)개)") {
                let n = DietStore.copy(from: yesterday, to: dayKey, meal: meal, context)
                toast = "어제 \(meal.nameKo) \(n)개를 추가했어요"
            }
            .disabled(yesterdayCount == 0)
            if !forMeal.isEmpty {
                Section("\(meal.nameKo) 프리셋") {
                    ForEach(forMeal) { p in presetButton(p, meal, cat) }
                }
            }
            if !others.isEmpty {
                Section("다른 끼니 프리셋") {
                    ForEach(others) { p in presetButton(p, meal, cat) }
                }
            }
            Divider()
            Button("이 끼니를 프리셋으로 저장…") {
                presetName = ""
                presetMeal = meal
            }
            .disabled(!hasItems)
        } label: {
            Label("빠른 입력", systemImage: "bolt.fill")
        }
        .fixedSize()
    }

    private func presetButton(_ p: MealPreset, _ meal: MealType, _ cat: FoodCatalog) -> some View {
        Button("\(p.name) · \(p.items.count)개 · \(Int(DietStore.presetKcal(p, cat).rounded()))kcal") {
            let n = DietStore.apply(p, day: dayKey, meal: meal, context)
            toast = "'\(p.name)' \(n)개를 \(meal.nameKo)에 추가했어요"
        }
    }

    @ViewBuilder private func presetSection(_ cat: FoodCatalog) -> some View {
        if !presets.isEmpty {
            Section("내 프리셋") {
                ForEach(presets) { p in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(p.name) (\(p.meal.nameKo))").bold()
                            Text(p.items.compactMap { i in cat.food(i.foodId).map { "\($0.nameKo) \(Fmt.portion(i.grams, $0))" } }
                                .joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(Int(DietStore.presetKcal(p, cat).rounded())) kcal").monospacedDigit()
                        Button(role: .destructive) {
                            context.delete(p)
                            try? context.save()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("프리셋 삭제")
                    }
                }
                Text("각 끼니의 '빠른 입력'에서 프리셋을 한 번에 추가할 수 있어요.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: 직접 입력 음식

    private var customFoodSection: some View {
        Section {
            ForEach(customFoods.filter { !$0.isArchived }) { f in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(f.name) (\(f.kind.nameKo))").bold()
                        Text("\(f.perServing ? f.servingLabel + (f.servingGrams.map { " \(Fmt.amount($0))g" } ?? "") : "100g")당 \(Int(f.kcal.rounded()))kcal · 단백질 \(Fmt.amount(f.proteinG))g · 탄수화물 \(Fmt.amount(f.carbsG))g · 지방 \(Fmt.amount(f.fatG))g")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("수정") { editingCustom = f }.buttonStyle(.borderless)
                    Button(role: .destructive) {
                        if DietStore.remove(f, context) { toast = "'\(f.name)'은 기록에 쓰여서 목록에서만 숨겼어요 (과거 합계는 그대로)" }
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("삭제")
                }
            }
            Button("음식 직접 입력 (밀프랩·영양제)", systemImage: "square.and.pencil") { creatingCustom = true }
        } header: {
            Text("직접 입력한 음식")
        }
    }

    // MARK: 최근 7일

    private func weekSection(_ cat: FoodCatalog) -> some View {
        let end = DayKey(day)
        let data: [(day: DayKey, kcal: Double)] = (0..<7).reversed().map { i in
            let d = end.adding(days: -i)
            return (d, DietAdvisor.totals(rows(d.string, cat).map(\.item)).kcal)
        }
        return Section("최근 7일 칼로리") {
            Chart {
                ForEach(data, id: \.day) { d in
                    BarMark(x: .value("날짜", d.day.date(), unit: .day), y: .value("kcal", d.kcal))
                }
                RuleMark(y: .value("목표", profile.dietTargetKcal))
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4]))
            }
            .frame(height: 160)
            Text("빨간 점선: 목표 \(Int(profile.dietTargetKcal)) kcal · 기록하지 않은 날은 0으로 보입니다.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: 목표 조정

    private var adviceSection: some View {
        let cutoff = Date().addingTimeInterval(-28 * 86_400)
        let points = records.filter { $0.date >= cutoff }.map { TrendPoint(date: $0.date, value: $0.weightKg) }
        let advice = DietPlanner.calorieAdvice(currentTargetKcal: profile.dietTargetKcal, weights: points)
        return Section {
            switch advice {
            case .notEnoughData:
                Text("최근 4주 안에 체중 기록이 3번 이상, 14일 이상에 걸쳐 있어야 감량 속도를 판단할 수 있어요. 홈 → 인바디 기록 추가에서 체중을 기록하세요.")
                    .font(.subheadline)
            case .onTrack(let rate):
                Text("주당 체중의 \(Fmt.num(rate))% 감량 — 적정 범위입니다. 지금 목표를 유지하세요.").font(.subheadline)
            case .tooFast(let rate, let k):
                Text("주당 체중의 \(Fmt.num(rate))% 감량 — 권장(0.5–1%)보다 빠릅니다. 근육 손실을 줄이려면 목표를 올리는 것을 제안합니다.")
                    .font(.subheadline)
                Button("목표를 \(Int(k))kcal로 변경") { profile.dietTargetKcal = k; try? context.save() }
            case .tooSlow(let rate, let k):
                Text(rate < 0
                     ? "체중이 주당 \(Fmt.num(-rate))% 늘고 있습니다."
                     : "주당 체중의 \(Fmt.num(rate))% 감량 — 권장(0.5–1%)보다 느립니다.")
                    .font(.subheadline)
                Button("목표를 \(Int(k))kcal로 변경") { profile.dietTargetKcal = k; try? context.save() }
            }
            Button("목표 칼로리 직접 다시 정하기") { profile.dietTargetKcal = 0; try? context.save() }
            Text("근육을 지키려면 주당 체중의 약 0.5–1% 감량이 권장됩니다(Helms et al., 2014). 한 번에 바꾸는 폭 100kcal는 앱이 정한 보수적 단계입니다.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        } header: {
            Text("목표 칼로리 조정 (현재 \(Int(profile.dietTargetKcal)) kcal)")
        }
    }

    // MARK: 출처

    private var sourcesSection: some View {
        Section("영양값 출처") {
            Text("음식 영양값: USDA FoodData Central Foundation Foods(2025-12-18, 공개 자료) \(AppContent.library.foods.filter { $0.source == .usda }.count)개 — 대부분 날것(생) 기준 무게입니다.")
            if AppContent.library.foods.contains(where: { $0.source == .mfds }) {
                Text("한식·가공식품: 식품의약품안전처 식품영양성분 데이터베이스")
            } else {
                Text("한식(찌개·볶음 등)은 식약처 식품영양성분DB를 추가하면 검색됩니다.")
            }
            Text("직접 입력한 음식: 내가 입력한 값 그대로 (코치 제안에는 쓰지 않음)")
            Text("기준치: \(DietPlanner.kdrisSourceKo) · 단백질: Helms et al., 2014")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

extension DietCheck.Status {
    var icon: String {
        switch self {
        case .ok: "checkmark.circle.fill"
        case .low: "arrow.down.circle.fill"
        case .high: "arrow.up.circle.fill"
        case .info: "info.circle"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .ok: .green
        case .low: .orange
        case .high: .red
        case .info: .blue
        case .unknown: .secondary
        }
    }
}

// MARK: - 음식 고르기

struct FoodPickerView: View {
    let meal: MealType
    let dayKey: String
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \MealEntry.createdAt) private var history: [MealEntry]
    @Query(sort: \CustomFood.createdAt) private var customFoods: [CustomFood]
    @State private var query: String
    @State private var selected: FoodItem?
    @State private var amountText = ""
    @State private var byServing = false
    @State private var creatingCustom = false
    @FocusState private var searchFocused: Bool

    init(meal: MealType, dayKey: String, initialQuery: String = "") {
        self.meal = meal
        self.dayKey = dayKey
        _query = State(initialValue: initialQuery)
    }

    private var catalog: FoodCatalog { FoodCatalog(custom: customFoods) }
    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    private func results(_ cat: FoodCatalog) -> [FoodItem] {
        FoodSearch.search(query, in: cat.pickable)
    }

    private var grams: Double? {
        guard let f = selected else { return nil }
        if byServing, let s = f.servingGrams {
            return NumberField.servings.parse(amountText).value.map { $0 * s }
        }
        return NumberField.grams.parse(amountText).value
    }

    var body: some View {
        NavigationStack {
            Group {
                if let f = selected {
                    amountForm(f)
                } else {
                    foodList(catalog)
                }
            }
            .appScreen()
            .navigationTitle("\(meal.nameKo) — 음식 추가")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("직접 입력", systemImage: "square.and.pencil") { creatingCustom = true }
                        .help("밀프랩·영양제 등 영양값을 직접 입력")
                }
            }
            .sheet(isPresented: $creatingCustom) {
                CustomFoodEditor { saved in select(saved.foodItem) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 540, minHeight: 640)
        #endif
    }

    /// ⚠️ macOS 시트에서는 .searchable 검색창이 창 위쪽 막대에 숨어 잘 안 보인다 → 항상 보이는 검색창을 직접 둔다
    private func searchBar(_ cat: FoodCatalog) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("음식 검색 — 예: 닭가슴살, 계란, 현미 생, ㄷㄱㅅ", text: $query)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { if let first = results(cat).first { select(first) } } // Enter = 첫 결과 선택
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("검색어 지우기")
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
        .padding([.horizontal, .top])
        .padding(.bottom, 6)
        .onAppear { searchFocused = true }
    }

    private func foodRow(_ f: FoodItem) -> some View {
        Button {
            select(f)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.nameKo)
                    Text(listDetail(f)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(f.category).font(.caption2).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func foodList(_ cat: FoodCatalog) -> some View {
        VStack(spacing: 0) {
            searchBar(cat)
            if isSearching {
                let found = results(cat)
                List {
                    Section("검색 결과 \(found.count)개 — Enter를 누르면 첫 번째 음식 선택") {
                        ForEach(found) { f in foodRow(f) }
                    }
                    if found.isEmpty {
                        Text("'\(query)'에 맞는 음식이 없습니다. 다른 이름으로 찾거나(예: 계란→달걀), 오른쪽 위 '직접 입력'으로 추가하세요.")
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                browseList(cat)
            }
        }
    }

    private func browseList(_ cat: FoodCatalog) -> some View {
        List {
            let frequent = DietStore.frequent(history, meal: meal, catalog: cat)
            if !frequent.isEmpty {
                Section("자주 먹는 음식") {
                    ForEach(frequent, id: \.foodId) { fr in
                        if let f = cat.food(fr.foodId) {
                            Button {
                                select(f)
                                if f.countUnitKo == nil { byServing = false }
                                amountText = Fmt.amount(fr.lastGrams)
                            } label: {
                                HStack {
                                    Image(systemName: "star.fill").foregroundStyle(.yellow)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.nameKo)
                                        Text("\(fr.count)번 먹음 · 지난번 \(Fmt.portion(fr.lastGrams, f))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            let groups = Dictionary(grouping: cat.pickable, by: \.category)
            // 직접 입력 음식 분류를 먼저 보여 준다
            ForEach(groups.keys.sorted { ($0.hasPrefix("내 음식") ? 0 : 1, $0) < ($1.hasPrefix("내 음식") ? 0 : 1, $1) }, id: \.self) { group in
                Section(group) {
                    ForEach(groups[group] ?? []) { f in foodRow(f) }
                }
            }
        }
    }

    private func listDetail(_ f: FoodItem) -> String {
        if let unit = f.countUnitKo {
            let n = f.per100g.scaled(toGrams: 1)
            return "\(unit)당 \(Int(n.kcal.rounded()))kcal · 단백질 \(Fmt.num(n.proteinG))g · 내가 입력"
        }
        return "100g당 \(Int(f.per100g.kcal.rounded()))kcal · 단백질 \(Fmt.num(f.per100g.proteinG))g" + (f.source == .custom ? " · 내가 입력" : "")
    }

    private func select(_ f: FoodItem) {
        selected = f
        byServing = f.servingGrams != nil
        amountText = byServing ? "1" : "100"
    }

    private func amountForm(_ f: FoodItem) -> some View {
        Form {
            Section {
                Text(f.nameKo).font(.headline)
                if let o = f.nameOriginal { Text(o).font(.caption).foregroundStyle(.secondary) }
                Text("출처: \(f.source.nameKo)" + (f.source == .custom ? "" : " (코드 \(f.sourceCode))"))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Section {
                if let s = f.servingGrams, f.countUnitKo == nil {
                    Picker("단위", selection: $byServing) {
                        Text("\(f.servingLabelKo ?? "1회량") (\(Fmt.num(s, 0))g)").tag(true)
                        Text("g").tag(false)
                    }
                    .pickerStyle(.segmented)
                }
                TextField(byServing ? "몇 회분 (\(f.countUnitKo ?? f.servingLabelKo ?? "1회량"))" : "g", text: $amountText).decimalKeyboard()
                if let e = (byServing ? NumberField.servings : NumberField.grams).parse(amountText).error {
                    Text(e).foregroundStyle(.red)
                }
                if byServing, f.source == .usda, let l = f.servingLabelKo { Text(l).font(.caption).foregroundStyle(.secondary) }
            } header: {
                Text("양")
            } footer: {
                if f.source == .usda { Text("이 자료의 무게는 대부분 날것(생) 기준입니다. 익힌 뒤 무게와 다를 수 있어요.") }
            }
            if let g = grams {
                let n = f.per100g.scaled(toGrams: g)
                Section("\(Fmt.portion(g, f)) 영양") {
                    row("칼로리", "\(Int(n.kcal.rounded())) kcal")
                    row("단백질", "\(Fmt.num(n.proteinG)) g")
                    row("탄수화물", "\(Fmt.num(n.carbsG)) g")
                    row("지방", "\(Fmt.num(n.fatG)) g")
                    row("식이섬유", n.fiberG.map { "\(Fmt.num($0)) g" } ?? "값 없음")
                    row("당류", n.sugarsG.map { "\(Fmt.num($0)) g" } ?? "값 없음")
                    row("나트륨", n.sodiumMg.map { "\(Int($0.rounded())) mg" } ?? "값 없음")
                }
            }
            Section {
                Button("추가") { save(f) }.disabled(grams == nil)
                Button("다른 음식 고르기") { selected = nil }
            }
        }
        .formStyle(.grouped)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
    }

    private func save(_ f: FoodItem) {
        guard let g = grams else { return }
        context.insert(MealEntry(dayKey: dayKey, meal: meal, foodId: f.id, grams: g))
        try? context.save()
        dismiss()
    }
}
