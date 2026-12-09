import FitCore
import SwiftData
import SwiftUI

/// 밀프랩·영양제 등 영양값을 직접 입력한다 (영양성분표·레시피 계산값).
struct CustomFoodEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let existing: CustomFood?
    var onSaved: (CustomFood) -> Void = { _ in }

    @State private var name: String
    @State private var kind: CustomFoodKind
    @State private var perServing: Bool
    @State private var servingLabel: String
    @State private var servingGramsText: String
    @State private var kcalText: String
    @State private var proteinText: String
    @State private var fatText: String
    @State private var carbsText: String
    @State private var fiberText: String
    @State private var sugarsText: String
    @State private var sodiumText: String
    @State private var satFatText: String
    @State private var note: String

    init(existing: CustomFood? = nil, onSaved: @escaping (CustomFood) -> Void = { _ in }) {
        self.existing = existing
        self.onSaved = onSaved
        func t(_ v: Double?) -> String { v.map { Fmt.amount($0) } ?? "" }
        _name = State(initialValue: existing?.name ?? "")
        _kind = State(initialValue: existing?.kind ?? .mealPrep)
        _perServing = State(initialValue: existing?.perServing ?? true)
        _servingLabel = State(initialValue: existing?.servingLabel ?? "1회분")
        _servingGramsText = State(initialValue: t(existing?.servingGrams))
        _kcalText = State(initialValue: t(existing?.kcal))
        _proteinText = State(initialValue: t(existing?.proteinG))
        _fatText = State(initialValue: t(existing?.fatG))
        _carbsText = State(initialValue: t(existing?.carbsG))
        _fiberText = State(initialValue: t(existing?.fiberG))
        _sugarsText = State(initialValue: t(existing?.sugarsG))
        _sodiumText = State(initialValue: t(existing?.sodiumMg))
        _satFatText = State(initialValue: t(existing?.saturatedFatG))
        _note = State(initialValue: existing?.note ?? "")
    }

    private var basis: String { perServing ? "\(servingLabel.isEmpty ? "1회분" : servingLabel)당" : "100g당" }

    private var errors: [String] {
        var e: [String] = []
        if name.trimmingCharacters(in: .whitespaces).isEmpty { e.append("이름을 입력해 주세요") }
        if perServing && servingLabel.trimmingCharacters(in: .whitespaces).isEmpty { e.append("1회분 이름을 입력해 주세요 (예: 1통, 1스쿱, 1정)") }
        e += [
            NumberField.foodKcal.required(kcalText).error,
            named("단백질", NumberField.macroG.required(proteinText).error),
            named("탄수화물", NumberField.macroG.required(carbsText).error),
            named("지방", NumberField.macroG.required(fatText).error),
            named("식이섬유", NumberField.macroG.parse(fiberText).error),
            named("당류", NumberField.macroG.parse(sugarsText).error),
            named("포화지방", NumberField.macroG.parse(satFatText).error),
            NumberField.sodiumMg.parse(sodiumText).error,
            perServing ? NumberField.servingWeight.parse(servingGramsText).error : nil,
        ].compactMap { $0 }
        return e
    }

    private func named(_ label: String, _ error: String?) -> String? {
        error?.replacingOccurrences(of: "영양소", with: label)
    }

    /// 영양성분표 반올림 때문에 약간 차이 나는 건 정상. 25% 넘게 차이 나면 오타일 수 있어 알려 준다(4/4/9 kcal/g 환산).
    private var consistencyWarning: String? {
        guard let k = NumberField.foodKcal.parse(kcalText).value, k > 0,
              let p = NumberField.macroG.parse(proteinText).value,
              let c = NumberField.macroG.parse(carbsText).value,
              let f = NumberField.macroG.parse(fatText).value else { return nil }
        let calc = p * 4 + c * 4 + f * 9
        guard abs(calc - k) / k > 0.25 else { return nil }
        return "탄수화물·단백질·지방으로 계산한 값은 \(Int(calc.rounded()))kcal인데 입력한 칼로리는 \(Int(k.rounded()))kcal입니다. 영양성분표를 다시 확인해 주세요. (식이섬유·당알코올이 많은 제품은 차이가 날 수 있어요.)"
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("이름 (예: 닭가슴살 현미 도시락, 웨이 프로틴)", text: $name)
                    Picker("종류", selection: $kind) {
                        ForEach(CustomFoodKind.allCases) { Text($0.nameKo).tag($0) }
                    }
                    TextField("메모 (예: 제품명, 영양성분표 기준, 레시피)", text: $note)
                }
                Section {
                    Picker("입력 기준", selection: $perServing) {
                        Text("1회분").tag(true)
                        Text("100g").tag(false)
                    }
                    .pickerStyle(.segmented)
                    if perServing {
                        TextField("1회분 이름 (예: 1통, 1스쿱, 1정)", text: $servingLabel)
                        TextField("1회분 무게 g (모르면 비워 두세요)", text: $servingGramsText).decimalKeyboard()
                        Text(servingGramsText.isEmpty
                             ? "무게를 비워 두면 '개수'로만 기록합니다 (예: 영양제 2정)."
                             : "기록할 때 회분 또는 g으로 넣을 수 있어요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("기준")
                }
                Section {
                    field("칼로리 (kcal)", $kcalText)
                    field("단백질 (g)", $proteinText)
                    field("탄수화물 (g)", $carbsText)
                    field("지방 (g)", $fatText)
                } header: {
                    Text("\(basis) 영양 — 필수 (없으면 0)")
                }
                Section {
                    field("식이섬유 (g)", $fiberText)
                    field("당류 (g)", $sugarsText)
                    field("나트륨 (mg)", $sodiumText)
                    field("포화지방 (g)", $satFatText)
                } header: {
                    Text("\(basis) 영양 — 아는 것만")
                }
                if !errors.isEmpty || consistencyWarning != nil {
                    Section {
                        ForEach(errors, id: \.self) { Text($0).foregroundStyle(.red) }
                        if let w = consistencyWarning { Label(w, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
                    }
                }
                Section {
                    Text("직접 입력한 값은 '내가 입력'으로 표시되고 합계 계산에만 쓰입니다. 코치 제안(부족한 영양소 채우기)에는 공식 DB 음식만 씁니다."
                         + (existing != nil ? " 수정하면 이 음식을 쓴 과거 기록의 계산도 함께 바뀝니다." : ""))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .formStyle(.grouped)
            .appScreen()
            .navigationTitle(existing == nil ? "음식 직접 입력" : "직접 입력 음식 수정")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("취소") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("저장", action: save).disabled(!errors.isEmpty) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 680)
        #endif
    }

    private func field(_ title: String, _ text: Binding<String>) -> some View {
        TextField(title, text: text).decimalKeyboard()
    }

    private func save() {
        guard errors.isEmpty else { return }
        let f = existing ?? CustomFood()
        f.name = name.trimmingCharacters(in: .whitespaces)
        f.kind = kind
        f.note = note
        f.perServing = perServing
        f.servingLabel = perServing ? servingLabel.trimmingCharacters(in: .whitespaces) : "100g"
        f.servingGrams = perServing ? NumberField.servingWeight.parse(servingGramsText).value : nil
        f.kcal = NumberField.foodKcal.parse(kcalText).value ?? 0
        f.proteinG = NumberField.macroG.parse(proteinText).value ?? 0
        f.carbsG = NumberField.macroG.parse(carbsText).value ?? 0
        f.fatG = NumberField.macroG.parse(fatText).value ?? 0
        f.fiberG = NumberField.macroG.parse(fiberText).value
        f.sugarsG = NumberField.macroG.parse(sugarsText).value
        f.sodiumMg = NumberField.sodiumMg.parse(sodiumText).value
        f.saturatedFatG = NumberField.macroG.parse(satFatText).value
        if existing == nil { context.insert(f) }
        try? context.save()
        onSaved(f)
        dismiss()
    }
}
