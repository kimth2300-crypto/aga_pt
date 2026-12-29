import FitCore
import SwiftUI

/// 운동 동작 도식 여러 장을 가로로 보여 준다 (수축 = 빨강, 이완 = 파랑).
struct ExerciseFigureStrip: View {
    let figure: ExerciseFigure
    var frameHeight: CGFloat = 132
    var showNote = true

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 6) {
                ForEach(Array(figure.frames.enumerated()), id: \.offset) { _, frame in
                    VStack(spacing: 3) {
                        FigureCanvas(frame: frame, figure: figure)
                            .frame(height: frameHeight)
                            .background(frameBackground(frame.emphasis), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Text(frame.label)
                            .font(.caption2)
                            .foregroundStyle(frame.emphasis == .wrong ? .red : .secondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            if showNote {
                HStack(spacing: 10) {
                    legend(FigureRenderer.stretchColor, "이완(늘어남)")
                    legend(FigureRenderer.contractColor, "수축")
                    Text("· \(figure.muscle.nameKo) · \(figure.noteKo)").lineLimit(1)
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("동작 그림: " + figure.frames.map(\.label).joined(separator: ", "))
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 3) {
            Circle().fill(c).frame(width: 7, height: 7)
            Text(t)
        }
    }

    private func frameBackground(_ e: FigureEmphasis) -> some ShapeStyle {
        switch e {
        case .wrong: AnyShapeStyle(Color.red.opacity(0.08))
        default: AnyShapeStyle(Theme.tint)
        }
    }
}

/// 한 장의 도식
struct FigureCanvas: View {
    let frame: FigureFrame
    let figure: ExerciseFigure

    var body: some View {
        Canvas { ctx, size in
            FigureRenderer(ctx: ctx, size: size, figure: figure, frame: frame).draw()
        }
    }
}

// MARK: - 근육형 인체 그리기

/// 관절 위치(FitCore)를 받아 근육이 있는 사람 모양으로 그린다.
/// 팔·다리·몸통은 관절 사이를 잇는 굵기 프로필(앞쪽·뒤쪽 두께)로 윤곽을 만들고 명암을 넣는다.
private struct FigureRenderer {
    static let stretchColor = Color(red: 0.20, green: 0.52, blue: 1.0)
    static let contractColor = Color(red: 0.96, green: 0.26, blue: 0.21)

    enum Palette {
        static let skin = Color(red: 0.90, green: 0.70, blue: 0.54)
        static let skinLight = Color(red: 0.99, green: 0.86, blue: 0.73)
        static let skinMid = Color(red: 0.86, green: 0.64, blue: 0.48)
        static let skinShade = Color(red: 0.66, green: 0.45, blue: 0.32)
        static let skinDeep = Color(red: 0.52, green: 0.34, blue: 0.24)
        static let farSkin = Color(red: 0.74, green: 0.54, blue: 0.40)
        static let farShade = Color(red: 0.58, green: 0.40, blue: 0.29)
        static let outline = Color(red: 0.40, green: 0.26, blue: 0.18)
        static let hair = Color(red: 0.15, green: 0.11, blue: 0.09)
        static let shorts = Color(red: 0.14, green: 0.20, blue: 0.34)
        static let shortsLight = Color(red: 0.25, green: 0.34, blue: 0.54)
        static let shoe = Color(white: 0.16)
        static let shoeLight = Color(white: 0.42)
        static let metal = Color(white: 0.62)
        static let plate = Color(white: 0.20)
        static let pad = Color(white: 0.30)
        static let floor = Color.gray.opacity(0.5)
    }

    /// 굵기 프로필: 관절 사이 위치 t(0–1)에서 앞쪽(f)·뒤쪽(b) 두께
    typealias Profile = [(t: Double, f: Double, b: Double)]

    enum Shape {
        // 허리는 잘록하게, 어깨·가슴은 두껍게 — 운동한 몸의 V 실루엣
        static let torso: Profile = [(0, 4.7, 5.9), (0.3, 3.8, 4.2), (0.55, 4.7, 5.4), (0.78, 7.1, 6.8), (0.95, 5.6, 5.3), (1, 4.4, 4.6)]
        static let upperArm: Profile = [(0, 3.4, 3.4), (0.40, 4.2, 3.9), (0.78, 2.9, 2.9), (1, 2.1, 2.1)]
        static let forearm: Profile = [(0, 2.5, 2.4), (0.26, 3.1, 2.9), (1, 1.6, 1.6)]
        static let thigh: Profile = [(0, 5.0, 5.5), (0.35, 5.6, 5.0), (0.8, 3.9, 3.6), (1, 2.9, 2.9)]
        static let shin: Profile = [(0, 3.0, 3.0), (0.3, 2.5, 4.2), (0.7, 2.0, 2.3), (1, 1.6, 1.6)]
        static let neck: Profile = [(0, 2.9, 2.9), (1, 2.5, 2.5)]
        static let shoe: Profile = [(0, 1.9, 1.9), (0.6, 1.7, 1.6), (1, 1.3, 1.1)]
    }

    enum Side { case both, front, back }

    let ctx: GraphicsContext
    let s: Double
    let ox: Double
    let oy: Double
    /// 보이는 영역 (도식 좌표)
    let view: (minX: Double, maxX: Double, minY: Double, maxY: Double)
    let figure: ExerciseFigure
    let frame: FigureFrame

    init(ctx: GraphicsContext, size: CGSize, figure: ExerciseFigure, frame: FigureFrame) {
        self.ctx = ctx
        self.figure = figure
        self.frame = frame
        let v = Self.viewport(figure)
        view = v
        let w = v.maxX - v.minX, h = v.maxY - v.minY
        s = min(size.width / w, size.height / h)
        ox = (size.width - w * s) / 2
        oy = (size.height - h * s) / 2
    }

    /// 한 운동의 모든 장면에서 몸·기구가 차지하는 범위. 같은 운동의 그림들은 같은 배율로 보이도록 장면 전체를 합친다.
    static func viewport(_ f: ExerciseFigure) -> (minX: Double, maxX: Double, minY: Double, maxY: Double) {
        let pts = f.frames.flatMap(\.pose.points)
        var minX = (pts.map(\.x).min() ?? 0) - 8, maxX = (pts.map(\.x).max() ?? 100) + 8
        var minY = min((pts.map(\.y).min() ?? 0) - 5, 1), maxY = (pts.map(\.y).max() ?? 125) + 8
        func include(_ p: V2, _ m: Double = 2) {
            minX = min(minX, p.x - m)
            maxX = max(maxX, p.x + m)
            minY = min(minY, p.y - m)
            maxY = max(maxY, p.y + m)
        }
        for pr in f.props {
            switch pr {
            case .benchFlat: include(V2(14, 29)); include(V2(74, 29))
            case .benchIncline(let d): include(V2(75, 29)); include(V2(50, 29) + V2.dir(180 - d) * 42)
            case .benchUpright: include(V2(28, 29)); include(V2(57, 29)); include(V2(30, 71))
            case .bar(let y): maxY = max(maxY, y + 3)
            case .cable(let a): include(a, 3)
            case .box(let x0, let x1, let h): include(V2(x0, h)); include(V2(x1, h))
            case .line(let a, let b): include(a); include(b)
            case .floor, .legPressPlate: break
            }
        }
        // 너무 작은 영역을 과하게 확대하지 않도록 최소 크기를 둔다
        let minW = 46.0, minH = 56.0
        if maxX - minX < minW { let c = (maxX + minX) / 2; minX = c - minW / 2; maxX = c + minW / 2 }
        if maxY - minY < minH { maxY = minY + minH }
        return (minX, maxX, minY, maxY)
    }

    var accent: Color? {
        switch frame.emphasis {
        case .stretch: Self.stretchColor
        case .contract, .hold: Self.contractColor
        default: nil
        }
    }

    func draw() {
        drawProps()
        switch frame.pose {
        case .side(let p): drawSide(p)
        case .front(let p): drawFront(p)
        }
        if frame.emphasis == .wrong {
            let k = V2(view.maxX - 8, view.maxY - 7)
            line(k + V2(-4, 4), k + V2(4, -4), .red, 1.6)
            line(k + V2(-4, -4), k + V2(4, 4), .red, 1.6)
        }
    }

    // MARK: 기본 도구

    func pt(_ v: V2) -> CGPoint { CGPoint(x: ox + (v.x - view.minX) * s, y: oy + (view.maxY - v.y) * s) }

    func deg(_ a: V2, _ b: V2) -> Double { atan2(b.y - a.y, b.x - a.x) * 180 / .pi }

    func unit(_ v: V2) -> V2 {
        let l = max((v.x * v.x + v.y * v.y).squareRoot(), 1e-6)
        return v * (1 / l)
    }

    func line(_ a: V2, _ b: V2, _ color: Color, _ width: Double, dash: [CGFloat] = []) {
        var p = Path()
        p.move(to: pt(a))
        p.addLine(to: pt(b))
        ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: width * s, lineCap: .round, dash: dash))
    }

    /// 점들을 부드럽게 잇는 닫힌 곡선
    func smooth(_ v: [V2]) -> Path {
        var p = Path()
        guard v.count > 2 else { return p }
        func mid(_ a: V2, _ b: V2) -> CGPoint { pt((a + b) * 0.5) }
        p.move(to: mid(v[v.count - 1], v[0]))
        for i in 0..<v.count {
            p.addQuadCurve(to: mid(v[i], v[(i + 1) % v.count]), control: pt(v[i]))
        }
        p.closeSubpath()
        return p
    }

    func circle(_ c: V2, _ r: Double) -> Path {
        let q = pt(c)
        return Path(ellipseIn: CGRect(x: q.x - r * s, y: q.y - r * s, width: 2 * r * s, height: 2 * r * s))
    }

    func ellipsePoints(_ c: V2, axis: V2, _ rx: Double, _ ry: Double, n: Int = 20) -> [V2] {
        let u = unit(axis), v = V2(-u.y, u.x)
        return (0..<n).map { i in
            let a = Double(i) / Double(n) * 2 * .pi
            return c + u * (cos(a) * rx) + v * (sin(a) * ry)
        }
    }

    func widths(_ p: Profile, _ t: Double) -> (Double, Double) {
        guard let i = p.firstIndex(where: { $0.t >= t }) else { return (p[p.count - 1].f, p[p.count - 1].b) }
        if i == 0 { return (p[0].f, p[0].b) }
        let a = p[i - 1], b = p[i]
        let k = (t - a.t) / max(b.t - a.t, 1e-6)
        return (a.f + (b.f - a.f) * k, a.b + (b.b - a.b) * k)
    }

    /// 관절 a→b 사이의 윤곽 점. nf = 앞쪽 방향 단위벡터
    func limbPoints(_ a: V2, _ b: V2, _ nf: V2, _ prof: Profile, from t0: Double = 0, to t1: Double = 1,
                    pad: Double = 0, side: Side = .both, caps: Bool = true) -> [V2] {
        let d = b - a
        let u = unit(d)
        let ts = [t0] + prof.map(\.t).filter { $0 > t0 && $0 < t1 } + [t1]
        var front: [V2] = [], back: [V2] = []
        for t in ts {
            var (wf, wb) = widths(prof, t)
            wf += pad
            wb += pad
            switch side {
            case .front: wb = -0.3
            case .back: wf = -0.3
            case .both: break
            }
            let c = a + d * t
            front.append(c + nf * wf)
            back.append(c - nf * wb)
        }
        var pts = front
        if caps && t1 >= 1 {
            let (wf, wb) = widths(prof, 1)
            pts.append(b + nf * ((wf - wb) / 2) + u * ((wf + wb) * 0.42))
        }
        pts += back.reversed()
        if caps && t0 <= 0 {
            let (wf, wb) = widths(prof, 0)
            pts.append(a + nf * ((wf - wb) / 2) - u * ((wf + wb) * 0.42))
        }
        return pts
    }

    /// 앞쪽이 밝고 뒤쪽이 어두운 입체 명암으로 채운다
    func fillShape(_ pts: [V2], _ colors: [Color], light: V2, dark: V2, outline: Bool = true) {
        let path = smooth(pts)
        ctx.fill(path, with: .linearGradient(Gradient(colors: colors), startPoint: pt(light), endPoint: pt(dark)))
        if outline {
            ctx.stroke(path, with: .color(Palette.outline.opacity(0.75)), lineWidth: 0.45 * s)
        }
    }

    func skinColors(far: Bool) -> [Color] {
        far ? [Palette.farSkin, Palette.farShade]
            : [Palette.skinLight, Palette.skin, Palette.skinMid, Palette.skinShade, Palette.skinDeep]
    }

    func drawLimb(_ a: V2, _ b: V2, _ nf: V2, _ prof: Profile, far: Bool = false, colors: [Color]? = nil) {
        let w = prof.map { max($0.f, $0.b) }.max() ?? 3
        let m = a + (b - a) * 0.4
        fillShape(limbPoints(a, b, nf, prof), colors ?? skinColors(far: far), light: m + nf * w, dark: m - nf * w)
        if !far { limbDefinition(a, b, nf, prof) }
    }

    /// 팔·다리 가운데를 따라가는 옅은 근육 결 (이두·삼두, 대퇴사두 경계)
    func limbDefinition(_ a: V2, _ b: V2, _ nf: V2, _ prof: Profile) {
        guard let peak = prof.max(by: { max($0.f, $0.b) < max($1.f, $1.b) }), max(peak.f, peak.b) > 2.6 else { return }
        let d = b - a
        var p = Path()
        p.move(to: pt(a + d * 0.18 + nf * (peak.f * 0.15)))
        p.addQuadCurve(to: pt(a + d * 0.74 + nf * (peak.f * 0.1)),
                       control: pt(a + d * peak.t + nf * (peak.f * 0.52)))
        ctx.stroke(p, with: .color(Palette.skinShade.opacity(0.32)), lineWidth: 0.38 * s)
    }

    func overlay(_ pts: [V2]) {
        guard let c = accent else { return }
        ctx.fill(smooth(pts), with: .color(c.opacity(0.55)))
    }

    // MARK: 옆모습

    func drawSide(_ p: SidePose) {
        let j = p.joints()
        let sgn: Double = p.prone ? -1 : 1
        /// 팔·다리의 앞쪽(이두·대퇴사두·정강이 쪽)
        func limbFront(_ a: V2, _ b: V2) -> V2 { V2.dir(deg(a, b) + 90 * sgn) }
        let torsoFront = V2.dir(deg(j.hip, j.shoulder) - 90 * sgn)
        let up = unit(j.shoulder - j.hip)

        // 반대쪽 다리 (뒤에 있어 어둡게)
        if let k2 = j.knee2, let a2 = j.ankle2, let t2 = j.toe2 {
            let f1 = limbFront(j.hip, k2), f2 = limbFront(k2, a2)
            drawLimb(k2, a2, f2, Shape.shin, far: true)
            drawShoe(a2, t2, far: true)
            drawLimb(j.hip, k2, f1, Shape.thigh, far: true)
            fillShape(limbPoints(j.hip, k2, f1, Shape.thigh, to: 0.42, pad: 0.35, caps: false),
                      [Palette.shorts, Palette.shorts], light: j.hip, dark: k2)
        }

        // 몸통
        drawLimb(j.hip, j.shoulder, torsoFront, Shape.torso)
        definitionSide(j, torsoFront)
        fillShape(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, to: 0.2, pad: 0.35),
                  [Palette.shortsLight, Palette.shorts], light: j.hip + torsoFront * 5, dark: j.hip - torsoFront * 5)

        // 가까운 다리
        let thighF = limbFront(j.hip, j.knee), shinF = limbFront(j.knee, j.ankle)
        drawLimb(j.knee, j.ankle, shinF, Shape.shin)
        drawShoe(j.ankle, j.toe, far: false)
        drawLimb(j.hip, j.knee, thighF, Shape.thigh)
        fillShape(limbPoints(j.hip, j.knee, thighF, Shape.thigh, to: 0.42, pad: 0.35, caps: false),
                  [Palette.shortsLight, Palette.shorts], light: j.hip + thighF * 5, dark: j.hip - thighF * 5)

        // 몸통·다리 근육 강조
        switch figure.muscle {
        case .chest: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.62, to: 0.97, side: .front, caps: false))
        case .abs: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.14, to: 0.6, side: .front, caps: false))
        case .obliques: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.14, to: 0.62, pad: -0.8, caps: false))
        case .lats: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.38, to: 0.9, side: .back, caps: false))
        case .upperBack: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.7, to: 1, side: .back, caps: false))
        case .lowerBack: overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0.1, to: 0.42, side: .back, caps: false))
        case .glutes:
            overlay(limbPoints(j.hip, j.shoulder, torsoFront, Shape.torso, from: 0, to: 0.2, side: .back, caps: false))
            overlay(limbPoints(j.hip, j.knee, thighF, Shape.thigh, from: 0, to: 0.3, side: .back, caps: false))
        case .quads: overlay(limbPoints(j.hip, j.knee, thighF, Shape.thigh, from: 0.1, to: 0.9, side: .front, caps: false))
        case .hamstrings: overlay(limbPoints(j.hip, j.knee, thighF, Shape.thigh, from: 0.12, to: 0.92, side: .back, caps: false))
        case .calves: overlay(limbPoints(j.knee, j.ankle, shinF, Shape.shin, from: 0.08, to: 0.72, side: .back, caps: false))
        default: break
        }

        // 목·머리
        let neckTop = j.neck + up * 1.5
        drawLimb(j.shoulder, neckTop, torsoFront, Shape.neck)
        drawHead(center: j.head, up: unit(j.head - j.neck), front: torsoFront, side: true)

        // 팔
        let uaF = limbFront(j.shoulder, j.elbow), faF = limbFront(j.elbow, j.wrist)
        // 짧아 보이는 팔(armScale < 1)도 굵기는 그대로 둔다 — 길이만 줄어든 것
        let ua = Shape.upperArm, fa = Shape.forearm
        drawLimb(j.elbow, j.wrist, faF, fa)
        drawLimb(j.shoulder, j.elbow, uaF, ua)
        fillShape(ellipsePoints(j.wrist + unit(j.wrist - j.elbow) * 1.2, axis: j.wrist - j.elbow, 2.1, 1.7, n: 12),
                  skinColors(far: false), light: j.wrist + faF * 2, dark: j.wrist - faF * 2)
        // 어깨(삼각근)
        let uaDir = unit(j.elbow - j.shoulder)
        let delt = ellipsePoints(j.shoulder + uaDir * 2.0, axis: uaDir, 4.9, 4.0)
        fillShape(delt, skinColors(far: false), light: j.shoulder + up * 4 + torsoFront * 2, dark: j.shoulder - up * 3)

        switch figure.muscle {
        case .biceps: overlay(limbPoints(j.shoulder, j.elbow, uaF, ua, from: 0.18, to: 0.9, side: .front, caps: false))
        case .triceps: overlay(limbPoints(j.shoulder, j.elbow, uaF, ua, from: 0.12, to: 0.9, side: .back, caps: false))
        case .forearms: overlay(limbPoints(j.elbow, j.wrist, faF, fa, from: 0.05, to: 0.7, caps: false))
        case .shoulderFront: overlay(ellipsePoints(j.shoulder + uaDir * 2 + torsoFront * 1.6, axis: uaDir, 4.0, 2.8))
        case .shoulderSide: overlay(ellipsePoints(j.shoulder + uaDir * 2, axis: uaDir, 4.2, 3.2))
        case .shoulderRear: overlay(ellipsePoints(j.shoulder + uaDir * 2 - torsoFront * 1.6, axis: uaDir, 4.0, 2.8))
        default: break
        }

        drawLoad(at: loadPoint(j, front: torsoFront, up: up), forearmDir: unit(j.wrist - j.elbow))
    }

    /// 가슴 아래선·복근 결 (옆모습)
    func definitionSide(_ j: SidePose.Joints, _ nf: V2) {
        let d = j.shoulder - j.hip
        func at(_ t: Double, _ w: Double) -> V2 { j.hip + d * t + nf * w }
        let c = Palette.skinShade.opacity(0.7)
        let soft = Palette.skinShade.opacity(0.42)
        // 가슴 아래 경계
        var pec = Path()
        pec.move(to: pt(at(0.62, 5.6)))
        pec.addQuadCurve(to: pt(at(0.72, 0.8)), control: pt(at(0.64, 2.4)))
        ctx.stroke(pec, with: .color(c), lineWidth: 0.55 * s)
        // 복직근 가로 분할
        for t in [0.30, 0.39, 0.48, 0.56] {
            line(at(t, 4.3), at(t + 0.008, 2.6), soft, 0.38)
        }
        // 옆구리(복사근) 결
        var ob = Path()
        ob.move(to: pt(at(0.22, 4.2)))
        ob.addQuadCurve(to: pt(at(0.46, 4.9)), control: pt(at(0.34, 5.0)))
        ctx.stroke(ob, with: .color(soft), lineWidth: 0.4 * s)
        // 등 쪽 광배 경계
        var lat = Path()
        lat.move(to: pt(at(0.72, -5.2)))
        lat.addQuadCurve(to: pt(at(0.34, -4.0)), control: pt(at(0.52, -5.6)))
        ctx.stroke(lat, with: .color(soft), lineWidth: 0.45 * s)
    }

    /// 바닥에 드리우는 그림자 (발·손이 닿는 지점 아래로 흐릿한 타원)
    func groundShadow() {
        let pts = frame.pose.points.filter { $0.y < 14 }
        guard !pts.isEmpty else { return }
        let minX = pts.map(\.x).min() ?? 0, maxX = pts.map(\.x).max() ?? 0
        let cx = (minX + maxX) / 2
        let rx = max(6, (maxX - minX) / 2 + 3)
        for i in 0..<3 {
            let k = [1.0, 0.72, 0.45][i]
            let r = rx * (1 - Double(i) * 0.22)
            ctx.fill(smooth(ellipsePoints(V2(cx, 3.4), axis: V2(1, 0), r, 1.5 * (1 - Double(i) * 0.2), n: 24)),
                     with: .color(.black.opacity(0.06 * k)))
        }
    }

    func drawShoe(_ ankle: V2, _ toe: V2, far: Bool) {
        let dir = unit(toe - ankle)
        let nf = V2(-dir.y, dir.x)
        let tip = toe + dir * 1.2
        let pts = limbPoints(ankle - dir * 1.2, tip, nf, Shape.shoe)
        fillShape(pts, far ? [Palette.shoe, Palette.shoe] : [Palette.shoeLight, Palette.shoe], light: ankle + nf * 2, dark: ankle - nf * 2,
                  outline: false)
    }

    func drawHead(center c: V2, up: V2, front: V2, side: Bool) {
        let r = SegmentLength.headRadius
        // 얼굴 방향으로 턱을 조금 내민 머리 모양
        let headPts = ellipsePoints(c + front * 0.3, axis: up, r * 1.05, r * 0.95, n: 24)
        fillShape(headPts, skinColors(far: false), light: c + front * r + up * r, dark: c - front * r)
        // 머리카락: 위·뒤쪽
        let back = front * -1
        let n = 40
        let ring = (0..<n).map { i -> (V2, Bool) in
            let a = Double(i) / Double(n) * 2 * .pi
            let d = V2(cos(a), sin(a))
            let score = (d.x * up.x + d.y * up.y) + (side ? 0.6 : 0) * (d.x * back.x + d.y * back.y)
            return (c + d * (r * 1.08), score > (side ? 0.1 : 0.35))
        }
        if let start = (0..<n).first(where: { ring[$0].1 && !ring[($0 + n - 1) % n].1 }) {
            var arc: [V2] = []
            var i = start
            while ring[i].1 && arc.count < n {
                arc.append(ring[i].0)
                i = (i + 1) % n
            }
            if arc.count > 2 {
                // 머리선은 안쪽으로 살짝 들어가게
                let inner = arc.reversed().map { c + ($0 - c) * 0.72 + up * 0.8 }
                ctx.fill(smooth(arc + inner), with: .color(Palette.hair))
            }
        }
        if side {
            // 턱 아래 그늘
            ctx.fill(smooth(ellipsePoints(c - up * (r * 0.72) + front * 0.6, axis: up, r * 0.5, r * 0.22, n: 16)),
                     with: .color(Palette.skinShade.opacity(0.35)))
            // 눈썹·눈
            line(c + front * 2.6 + up * 1.7, c + front * 3.6 + up * 1.5, Palette.hair.opacity(0.75), 0.42)
            ctx.fill(circle(c + front * 3.2 + up * 0.7, 0.55), with: .color(Palette.hair))
            // 귀
            ctx.fill(circle(c - front * 0.6 - up * 0.2, 1.1), with: .color(Palette.skinMid))
            ctx.stroke(circle(c - front * 0.6 - up * 0.2, 1.1), with: .color(Palette.outline.opacity(0.5)), lineWidth: 0.3 * s)
        }
    }

    func loadPoint(_ j: SidePose.Joints, front: V2, up: V2) -> V2 {
        switch figure.loadAt {
        case .hands: j.wrist + unit(j.wrist - j.elbow) * 1.2
        case .back: j.shoulder - front * 4.5 + up * 2   // 목 뒤 승모근 위
        case .hip: j.hip + front * 6
        case .knee: j.knee + V2(-2, 4)
        }
    }

    func drawLoad(at c: V2, forearmDir: V2) {
        switch figure.load {
        case .barbell:
            // 옆에서 본 원판
            ctx.fill(circle(c, 7), with: .color(Palette.plate))
            ctx.stroke(circle(c, 6.2), with: .color(Palette.metal.opacity(0.6)), lineWidth: 0.6 * s)
            ctx.fill(circle(c, 1.5), with: .color(Palette.metal))
        case .dumbbell:
            ctx.fill(circle(c, 3.4), with: .color(Palette.plate))
            ctx.stroke(circle(c, 2.8), with: .color(Palette.metal.opacity(0.5)), lineWidth: 0.4 * s)
            ctx.fill(circle(c, 1.0), with: .color(Palette.metal))
        case .cable:
            let n = V2(-forearmDir.y, forearmDir.x)
            line(c - n * 2.2, c + n * 2.2, Palette.plate, 1.6)
        case .machine, .none:
            break
        }
    }

    // MARK: 앞·뒷모습

    func drawFront(_ p: FrontPose) {
        let j = p.joints()
        let sy = j.shoulders[0].y

        // 다리
        for i in 0..<2 {
            let out: Double = i == 0 ? -90 : 90
            let tf = V2.dir(deg(j.hips[i], j.knees[i]) + out), sf = V2.dir(deg(j.knees[i], j.ankles[i]) + out)
            drawLimb(j.knees[i], j.ankles[i], sf, Shape.shin)
            drawLimb(j.hips[i], j.knees[i], tf, Shape.thigh)
            let shoe = ellipsePoints(j.ankles[i] + V2(i == 0 ? -0.6 : 0.6, -1), axis: V2(1, 0), 2.6, 1.7, n: 14)
            ctx.fill(smooth(shoe), with: .color(Palette.shoe))
        }

        // 몸통 (역삼각형)
        let torso: [V2] = [
            V2(40.2, sy + 0.8), V2(38.4, sy - 5), V2(40.8, sy - 14), V2(43.6, 57), V2(44.2, 51),
            V2(55.8, 51), V2(56.4, 57), V2(59.2, sy - 14), V2(61.6, sy - 5), V2(59.8, sy + 0.8),
            V2(54.5, sy + 2.6), V2(50, sy + 3.2), V2(45.5, sy + 2.6),
        ]
        let tp = smooth(torso)
        ctx.fill(tp, with: .linearGradient(Gradient(colors: [Palette.skinShade, Palette.skinLight, Palette.skin, Palette.skinShade]),
                                           startPoint: pt(V2(38, sy)), endPoint: pt(V2(62, sy))))
        ctx.stroke(tp, with: .color(Palette.outline.opacity(0.75)), lineWidth: 0.45 * s)
        definitionFront(sy: sy, rear: p.rear)

        // 반바지
        var shorts = Path()
        shorts.addLines([V2(43.2, 55.5), V2(56.8, 55.5), V2(58.2, 40.5), V2(51.3, 40.5), V2(50, 43.5), V2(48.7, 40.5), V2(41.8, 40.5)].map(pt))
        shorts.closeSubpath()
        ctx.fill(shorts, with: .linearGradient(Gradient(colors: [Palette.shorts, Palette.shortsLight, Palette.shorts]),
                                               startPoint: pt(V2(42, 50)), endPoint: pt(V2(58, 50))))

        // 목·머리
        drawLimb(V2(50, sy), V2(50, j.head.y - 2), V2(1, 0), Shape.neck)
        drawHead(center: j.head, up: V2(0, 1), front: V2(0, 0), side: false)
        if p.rear {
            // 뒷모습: 머리카락이 더 넓게
            let cap = ellipsePoints(j.head + V2(0, 0.6), axis: V2(1, 0), 5.5, 5.0, n: 20)
            ctx.fill(smooth(cap), with: .color(Palette.hair))
        } else {
            ctx.fill(circle(j.head + V2(-1.9, 0.4), 0.5), with: .color(Palette.hair))
            ctx.fill(circle(j.head + V2(1.9, 0.4), 0.5), with: .color(Palette.hair))
        }

        // 팔
        for i in 0..<2 {
            let out: Double = i == 0 ? -90 : 90
            let uf = V2.dir(deg(j.shoulders[i], j.elbows[i]) + out), ff = V2.dir(deg(j.elbows[i], j.wrists[i]) + out)
            drawLimb(j.elbows[i], j.wrists[i], ff, Shape.forearm)
            drawLimb(j.shoulders[i], j.elbows[i], uf, Shape.upperArm)
            fillShape(ellipsePoints(j.wrists[i] + unit(j.wrists[i] - j.elbows[i]) * 1.2, axis: j.wrists[i] - j.elbows[i], 2.0, 1.7, n: 12),
                      skinColors(far: false), light: j.wrists[i] + ff * 2, dark: j.wrists[i] - ff * 2)
            let axis = unit(j.elbows[i] - j.shoulders[i])
            let deltC = j.shoulders[i] + axis * 1.6
            fillShape(ellipsePoints(deltC, axis: axis, 4.8, 4.1), skinColors(far: false),
                      light: deltC + V2(0, 4), dark: deltC - V2(0, 4))
            if figure.muscle == .shoulderSide || figure.muscle == .shoulderRear || figure.muscle == .shoulderFront {
                overlay(ellipsePoints(deltC, axis: axis, 4.2, 3.4))
            }
            let hand = j.wrists[i] + unit(j.wrists[i] - j.elbows[i]) * 1.3
            if i == 1 || figure.load == .dumbbell { drawLoad(at: hand, forearmDir: unit(j.wrists[i] - j.elbows[i])) }
        }
    }

    /// 가슴·복근 결(앞) 또는 척추·견갑골 결(뒤)
    func definitionFront(sy: Double, rear: Bool) {
        let c = Palette.skinShade.opacity(0.8)
        func curve(_ a: V2, _ ctl: V2, _ b: V2, _ w: Double = 0.5) {
            var p = Path()
            p.move(to: pt(a))
            p.addQuadCurve(to: pt(b), control: pt(ctl))
            ctx.stroke(p, with: .color(c), lineWidth: w * s)
        }
        if rear {
            line(V2(50, sy + 1), V2(50, 55), c, 0.5)
            curve(V2(44.2, sy - 2), V2(43.5, sy - 8), V2(47.2, sy - 11))
            curve(V2(55.8, sy - 2), V2(56.5, sy - 8), V2(52.8, sy - 11))
            curve(V2(41.5, sy - 13), V2(45, sy - 18), V2(48.5, sy - 20), 0.4)
            curve(V2(58.5, sy - 13), V2(55, sy - 18), V2(51.5, sy - 20), 0.4)
        } else {
            curve(V2(41.6, sy - 6), V2(45, sy - 10), V2(49.7, sy - 8))
            curve(V2(58.4, sy - 6), V2(55, sy - 10), V2(50.3, sy - 8))
            line(V2(50, sy - 3), V2(50, 57), c, 0.45)
            for y in [sy - 13.5, sy - 18, sy - 22.5] {
                curve(V2(46.8, y), V2(48.5, y - 0.6), V2(49.6, y), 0.4)
                curve(V2(53.2, y), V2(51.5, y - 0.6), V2(50.4, y), 0.4)
            }
        }
    }

    // MARK: 기구

    func drawProps() {
        var wrist = V2(50, 50)
        var joints: SidePose.Joints?
        if case .side(let p) = frame.pose {
            joints = p.joints()
            wrist = joints!.wrist
        }
        for pr in figure.props {
            switch pr {
            case .floor:
                groundShadow()
                line(V2(view.minX + 3, 4), V2(view.maxX - 3, 4), Palette.floor, 1.0)
            case .benchFlat:
                line(V2(20, 27), V2(20, 4), Palette.metal, 1.6)
                line(V2(68, 27), V2(68, 4), Palette.metal, 1.6)
                line(V2(15, 29), V2(73, 29), Palette.pad, 4.2)
            case .benchIncline(let deg):
                line(V2(62, 27), V2(62, 4), Palette.metal, 1.6)
                line(V2(49, 29), V2(74, 29), Palette.pad, 4.2)
                line(V2(50, 29), V2(50, 29) + V2.dir(180 - deg) * 42, Palette.pad, 4.2)
            case .benchUpright:
                line(V2(50, 27), V2(50, 4), Palette.metal, 1.6)
                line(V2(29, 29), V2(56, 29), Palette.pad, 4.2)
                line(V2(30, 29), V2(30, 70), Palette.pad, 4.2)
            case .bar(let y):
                line(V2(max(20, view.minX + 3), y), V2(min(84, view.maxX - 3), y), Palette.metal, 2.0)
            case .cable(let a):
                let hand: V2 = {
                    if case .front(let fp) = frame.pose { return fp.joints().wrists[1] }
                    return wrist
                }()
                line(a, hand, Palette.metal.opacity(0.9), 0.6)
                ctx.fill(circle(a, 2.6), with: .color(Palette.plate))
                ctx.fill(circle(a, 1.0), with: .color(Palette.metal))
            case .box(let x0, let x1, let h):
                var r = Path()
                r.addRoundedRect(in: CGRect(x: pt(V2(x0, h)).x, y: pt(V2(x0, h)).y, width: (x1 - x0) * s, height: (h - 4) * s),
                                 cornerSize: CGSize(width: 1.2 * s, height: 1.2 * s))
                ctx.fill(r, with: .color(Color.gray.opacity(0.22)))
                ctx.stroke(r, with: .color(Color.gray.opacity(0.6)), lineWidth: 1.0 * s)
            case .line(let a, let b):
                line(a, b, Palette.pad, 4.2)
            case .legPressPlate:
                // 발바닥이 닿는 판: 발과 나란히, 정강이 방향으로 살짝 바깥에
                if let j = joints {
                    let fd = unit(j.toe - j.ankle)
                    let sd = unit(j.ankle - j.knee)
                    let c = j.ankle + fd * 3.5 + sd * 2.6
                    line(c - fd * 11, c + fd * 11, Palette.metal, 3)
                }
            }
        }
    }
}
