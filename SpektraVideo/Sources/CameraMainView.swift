import SwiftUI
import UIKit

// MARK: - 原生 120Hz UIScrollView 磁力吸附触感刻度波轮（用于变焦、曝光补偿、快门、感光度、色温）

private final class TickStripCanvasView: UIView {
    var items: [String] = [] {
        didSet {
            if oldValue != items { setNeedsDisplay() }
        }
    }
    var tickSpacing: CGFloat = 22.0
    var sidePadding: CGFloat = 140.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), !items.isEmpty else { return }
        let h = bounds.height
        let font = UIFont.monospacedSystemFont(ofSize: 9.5, weight: .semibold)
        let para = NSMutableParagraphStyle()
        para.alignment = .center

        for i in 0..<items.count {
            let x = sidePadding + CGFloat(i) * tickSpacing
            let isMajor = (i % 3 == 0) || (items.count <= 10)
            let tickH: CGFloat = isMajor ? 15.0 : 9.0
            let tickW: CGFloat = isMajor ? 1.6 : 1.0
            let alpha: CGFloat = isMajor ? 0.85 : 0.36

            ctx.setFillColor(UIColor(white: 1.0, alpha: alpha).cgColor)
            ctx.fill(CGRect(x: x - tickW * 0.5, y: h - tickH - 6.0, width: tickW, height: tickH))

            if isMajor {
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor(white: 1.0, alpha: 0.86),
                    .paragraphStyle: para
                ]
                let str = items[i] as NSString
                let labelRect = CGRect(x: x - 28.0, y: 4.0, width: 56.0, height: 13.0)
                str.draw(in: labelRect, withAttributes: attrs)
            }
        }
    }
}

private struct NativeScrollWheelRepresentable: UIViewRepresentable {
    let items: [String]
    let selectedIndex: Int
    let tickSpacing: CGFloat
    let onSelectIndex: (Int) -> Void

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: NativeScrollWheelRepresentable
        let feedback = UISelectionFeedbackGenerator()
        let canvas = TickStripCanvasView()
        weak var scrollView: UIScrollView?
        var lastEmittedIndex: Int = -1
        var isProgrammaticScroll: Bool = false
        var lastBoundsWidth: CGFloat = 0

        init(parent: NativeScrollWheelRepresentable) {
            self.parent = parent
            self.lastEmittedIndex = parent.selectedIndex
            super.init()
            feedback.prepare()
        }

        func layoutContentIfNeeded(in sv: UIScrollView) {
            let w = sv.bounds.width
            let h = sv.bounds.height
            guard w > 10, h > 10 else { return }
            let count = max(parent.items.count, 1)
            let sidePad = w * 0.5
            let totalW = sidePad * 2.0 + CGFloat(max(count - 1, 0)) * parent.tickSpacing

            let widthChanged = abs(w - lastBoundsWidth) > 0.5
            let itemsChanged = canvas.items != parent.items
            if widthChanged || itemsChanged || abs(canvas.frame.width - totalW) > 0.5 {
                lastBoundsWidth = w
                canvas.tickSpacing = parent.tickSpacing
                canvas.sidePadding = sidePad
                canvas.items = parent.items
                canvas.frame = CGRect(x: 0, y: 0, width: totalW, height: h)
                sv.contentSize = CGSize(width: totalW, height: h)
                canvas.setNeedsDisplay()

                let safeIdx = min(max(parent.selectedIndex, 0), count - 1)
                lastEmittedIndex = safeIdx
                isProgrammaticScroll = true
                sv.setContentOffset(CGPoint(x: CGFloat(safeIdx) * parent.tickSpacing, y: 0), animated: false)
                isProgrammaticScroll = false
            }
        }

        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            feedback.prepare()
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard !isProgrammaticScroll, !parent.items.isEmpty else { return }
            let rawIdx = Int(round(scrollView.contentOffset.x / parent.tickSpacing))
            let clamped = min(max(rawIdx, 0), parent.items.count - 1)
            if clamped != lastEmittedIndex {
                lastEmittedIndex = clamped
                feedback.selectionChanged()
                feedback.prepare()
                parent.onSelectIndex(clamped)
            }
        }

        func scrollViewWillEndDragging(
            _ scrollView: UIScrollView,
            withVelocity velocity: CGPoint,
            targetContentOffset: UnsafeMutablePointer<CGPoint>
        ) {
            guard !parent.items.isEmpty else { return }
            let maxIdx = CGFloat(max(parent.items.count - 1, 0))
            let targetIdx = min(max(round(targetContentOffset.pointee.x / parent.tickSpacing), 0), maxIdx)
            targetContentOffset.pointee.x = targetIdx * parent.tickSpacing
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended,
                  let sv = scrollView,
                  !parent.items.isEmpty else { return }
            let loc = recognizer.location(in: canvas)
            let tappedIdx = Int(round((loc.x - canvas.sidePadding) / parent.tickSpacing))
            let clamped = min(max(tappedIdx, 0), parent.items.count - 1)
            if clamped != lastEmittedIndex {
                lastEmittedIndex = clamped
                feedback.selectionChanged()
                parent.onSelectIndex(clamped)
            }
            isProgrammaticScroll = true
            sv.setContentOffset(CGPoint(x: CGFloat(clamped) * parent.tickSpacing, y: 0), animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
                self?.isProgrammaticScroll = false
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> UIScrollView {
        let sv = UIScrollView()
        sv.showsHorizontalScrollIndicator = false
        sv.showsVerticalScrollIndicator = false
        sv.bounces = true
        sv.alwaysBounceHorizontal = true
        sv.decelerationRate = .fast
        sv.backgroundColor = .clear
        sv.delegate = context.coordinator
        sv.addSubview(context.coordinator.canvas)
        context.coordinator.scrollView = sv

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        sv.addGestureRecognizer(tap)
        return sv
    }

    func updateUIView(_ sv: UIScrollView, context: Context) {
        context.coordinator.parent = self
        DispatchQueue.main.async {
            context.coordinator.layoutContentIfNeeded(in: sv)
            guard !sv.isDragging, !sv.isDecelerating, !context.coordinator.isProgrammaticScroll else { return }
            let count = max(self.items.count, 1)
            let safeIdx = min(max(self.selectedIndex, 0), count - 1)
            let targetX = CGFloat(safeIdx) * self.tickSpacing
            if abs(sv.contentOffset.x - targetX) > 1.0 {
                context.coordinator.lastEmittedIndex = safeIdx
                context.coordinator.isProgrammaticScroll = true
                sv.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
                context.coordinator.isProgrammaticScroll = false
            }
        }
    }
}

private struct MagneticStopWheel: View {
    let title: String
    let items: [String]
    let selectedIndex: Int
    let isAuto: Bool
    let autoButtonLabel: String
    let accent: Color
    let onSelectIndex: (Int) -> Void
    let onTapAuto: () -> Void

    private let tickSpacing: CGFloat = 22.0

    var body: some View {
        let safeIdx = min(max(selectedIndex, 0), max(items.count - 1, 0))
        let currentVal = items.isEmpty ? "" : items[safeIdx]
        let readout = isAuto ? String(format: NSLocalizedString("%@ · Auto (%@)", comment: ""), title, currentVal) : "\(title) · \(currentVal)"

        VStack(spacing: 4) {
            Text(readout)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .background(Color(white: 0.18).opacity(0.95), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                )

            HStack(spacing: 0) {
                ZStack {
                    NativeScrollWheelRepresentable(
                        items: items,
                        selectedIndex: safeIdx,
                        tickSpacing: tickSpacing,
                        onSelectIndex: onSelectIndex
                    )

                    VStack(spacing: 0) {
                        TrianglePointer()
                            .fill(accent)
                            .frame(width: 7, height: 4)
                        Rectangle()
                            .fill(accent)
                            .frame(width: 2.0, height: 18)
                    }
                    .offset(y: 9)
                    .allowsHitTesting(false)
                }
                .frame(height: 46)

                Rectangle()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: 0.8, height: 34)

                Button(action: {
                    UISelectionFeedbackGenerator().selectionChanged()
                    onTapAuto()
                }) {
                    Text(autoButtonLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(isAuto ? accent : .white.opacity(0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .allowsTightening(true)
                        .padding(.horizontal, 6)
                        .frame(minWidth: 58, maxWidth: 74, minHeight: 46, maxHeight: 46)
                        .background(isAuto ? accent.opacity(0.18) : Color.clear)
                }
            }
            .background(Color.black.opacity(0.82), in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
            )
        }
    }
}

private struct TrianglePointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

// MARK: - iOS 原生相机风格快门上方焦段圆环 (.5 / 1× / 2 / 5) + 半圆弧形刻度变焦转盘

private final class ArcZoomWheelCanvasView: UIView {
    var currentZoom: Float = 1.0 {
        didSet {
            if abs(oldValue - currentZoom) > 0.001 { setNeedsDisplay() }
        }
    }
    var minZoom: Float = 0.5
    var maxZoom: Float = 15.0
    var teleZoom: Float = 5.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static let degreesPerOctave: CGFloat = 25.0

    func angleDegrees(for zoom: Float) -> CGFloat {
        let lCur = CGFloat(log2(max(currentZoom, 0.1)))
        let lVal = CGFloat(log2(max(zoom, 0.1)))
        return (lVal - lCur) * Self.degreesPerOctave
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }
        let w = bounds.width
        let radius: CGFloat = 232.0
        let topMargin: CGFloat = 4.0
        let center = CGPoint(x: w * 0.5, y: topMargin + radius)

        // 1. 绘制半透明深色圆弧穹顶背景（向下包裹至快门区域）
        ctx.saveGState()
        let domePath = UIBezierPath(
            arcCenter: center,
            radius: radius,
            startAngle: .pi,
            endAngle: 0,
            clockwise: true
        )
        domePath.addLine(to: CGPoint(x: w + 40, y: bounds.height + 120))
        domePath.addLine(to: CGPoint(x: -40, y: bounds.height + 120))
        domePath.close()
        ctx.setFillColor(UIColor(white: 0.14, alpha: 0.84).cgColor)
        ctx.addPath(domePath.cgPath)
        ctx.fillPath()

        let rimPath = UIBezierPath(
            arcCenter: center,
            radius: radius,
            startAngle: .pi * 1.05,
            endAngle: -.pi * 0.05,
            clockwise: true
        )
        ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.14).cgColor)
        ctx.setLineWidth(0.8)
        ctx.addPath(rimPath.cgPath)
        ctx.strokePath()
        ctx.restoreGState()

        // 2. 生成主刻度与对数均匀分布的次刻度
        let majorStops: [(zoom: Float, label: String, mm: String?)] = {
            var arr: [(Float, String, String?)] = []
            if minZoom <= 0.55 {
                arr.append((0.5, "0.5", "13MM"))
            }
            arr.append((1.0, "1", "24MM"))
            arr.append((2.0, "2", "48MM"))
            let teleMM = Int(round(24.0 * Double(teleZoom)))
            let teleLabel = teleZoom == floor(teleZoom) ? "\(Int(teleZoom))" : String(format: "%.1f", teleZoom)
            arr.append((teleZoom, teleLabel, "\(teleMM)MM"))
            arr.append((maxZoom, "\(Int(maxZoom))", nil))
            return arr
        }()

        var minorZooms: [Float] = []
        for idx in 0..<(majorStops.count - 1) {
            let z0 = majorStops[idx].zoom
            let z1 = majorStops[idx + 1].zoom
            let l0 = log2(z0)
            let l1 = log2(z1)
            let subdivisions = max(Int(round(Double(l1 - l0) * 12.0)), 6)
            for s in 1..<subdivisions {
                let frac = Float(s) / Float(subdivisions)
                let z = pow(2.0, l0 + (l1 - l0) * frac)
                minorZooms.append(z)
            }
        }

        // 3. 绘制次刻度短线
        for z in minorZooms {
            let deg = angleDegrees(for: z)
            guard abs(deg) <= 68.0 else { continue }
            let rad = deg * .pi / 180.0
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: rad)
            let startY = -radius + (abs(deg) < 1.3 ? 11.0 : 4.0)
            let endY = -radius + 17.5
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.30).cgColor)
            ctx.setLineWidth(1.0)
            ctx.move(to: CGPoint(x: 0, y: startY))
            ctx.addLine(to: CGPoint(x: 0, y: endY))
            ctx.strokePath()
            ctx.restoreGState()
        }

        // 4. 绘制主刻度长线与沿圆弧切线旋转的数值/毫米标签
        let para = NSMutableParagraphStyle()
        para.alignment = .center
        let majorFont = UIFont.systemFont(ofSize: 14.5, weight: .semibold)
        let mmFont = UIFont.monospacedSystemFont(ofSize: 9.5, weight: .medium)

        for stop in majorStops {
            let deg = angleDegrees(for: stop.zoom)
            guard abs(deg) <= 72.0 else { continue }
            let rad = deg * .pi / 180.0

            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.rotate(by: rad)

            // 主刻度白线
            let startY = -radius + (abs(deg) < 1.3 ? 12.0 : 4.0)
            let endY = -radius + 20.0
            ctx.setStrokeColor(UIColor(white: 1.0, alpha: 0.95).cgColor)
            ctx.setLineWidth(1.7)
            ctx.move(to: CGPoint(x: 0, y: startY))
            ctx.addLine(to: CGPoint(x: 0, y: endY))
            ctx.strokePath()

            // 当主刻度离开顶部中心黄色读数区（|deg| > 9.5°）时，绘制该主刻度的倍率与等效焦距
            let fade = min(max((abs(deg) - 8.5) / 4.0, 0.0), 1.0)
            if fade > 0.02 {
                let titleAttrs: [NSAttributedString.Key: Any] = [
                    .font: majorFont,
                    .foregroundColor: UIColor(white: 1.0, alpha: 0.92 * fade),
                    .paragraphStyle: para
                ]
                (stop.label as NSString).draw(
                    in: CGRect(x: -30, y: -radius + 24.0, width: 60, height: 18),
                    withAttributes: titleAttrs
                )

                if let mm = stop.mm {
                    let mmAttrs: [NSAttributedString.Key: Any] = [
                        .font: mmFont,
                        .foregroundColor: UIColor(white: 1.0, alpha: 0.42 * fade),
                        .paragraphStyle: para
                    ]
                    (mm as NSString).draw(
                        in: CGRect(x: -34, y: -radius + 42.5, width: 68, height: 14),
                        withAttributes: mmAttrs
                    )
                }
            }
            ctx.restoreGState()
        }

        // 5. 绘制顶部 12 点钟方向黄色尖锥指针 ▼ 与当前实时倍率 + 等效毫米数
        let yellowColor = UIColor(red: 1.0, green: 0.82, blue: 0.05, alpha: 1.0)
        ctx.saveGState()
        let pointerPath = UIBezierPath()
        let pyTop = center.y - radius + 3.5
        pointerPath.move(to: CGPoint(x: center.x - 2.3, y: pyTop))
        pointerPath.addLine(to: CGPoint(x: center.x + 2.3, y: pyTop))
        pointerPath.addLine(to: CGPoint(x: center.x, y: pyTop + 11.5))
        pointerPath.close()
        ctx.setFillColor(yellowColor.cgColor)
        ctx.addPath(pointerPath.cgPath)
        ctx.fillPath()

        let zVal = round(currentZoom * 10.0) / 10.0
        let zString: String
        if abs(zVal - round(zVal)) < 0.05 && zVal >= 1.0 {
            zString = "\(Int(round(zVal)))×"
        } else {
            zString = String(format: "%.1f×", zVal)
        }
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: 16.0, weight: .semibold),
            .foregroundColor: yellowColor,
            .paragraphStyle: para
        ]
        (zString as NSString).draw(
            in: CGRect(x: center.x - 42, y: center.y - radius + 22.0, width: 84, height: 20),
            withAttributes: activeAttrs
        )

        let activeMM = Int(round(24.0 * Double(currentZoom)))
        let activeMMAttrs: [NSAttributedString.Key: Any] = [
            .font: mmFont,
            .foregroundColor: UIColor(white: 1.0, alpha: 0.48),
            .paragraphStyle: para
        ]
        ("\(activeMM)MM" as NSString).draw(
            in: CGRect(x: center.x - 42, y: center.y - radius + 42.0, width: 84, height: 14),
            withAttributes: activeMMAttrs
        )
        ctx.restoreGState()
    }
}

private struct ArcZoomWheelRepresentable: UIViewRepresentable {
    let currentZoom: Float
    let minZoom: Float
    let maxZoom: Float
    let teleZoom: Float

    func makeUIView(context: Context) -> ArcZoomWheelCanvasView {
        let v = ArcZoomWheelCanvasView()
        v.isUserInteractionEnabled = false
        return v
    }

    func updateUIView(_ uiView: ArcZoomWheelCanvasView, context: Context) {
        uiView.minZoom = minZoom
        uiView.maxZoom = maxZoom
        uiView.teleZoom = teleZoom
        uiView.currentZoom = currentZoom
    }
}

// MARK: - 快门上方原生焦段调节组件（收起态：.5  1×  2  5 圆环；展开态：半圆弧形刻度变焦转盘）

private struct NativeCameraZoomControl: View {
    @ObservedObject var controller: LogCameraController
    let accent: Color


    private var isWheelExpanded: Bool {
        controller.activeDrawer == .lensZoom
    }

    private var hasUltraWide: Bool {
        !controller.isFrontCamera && controller.lenses.contains(where: { $0.id == "back_13" })
    }

    private var teleStop: Float {
        controller.lenses.first(where: { $0.id == "back_tele" })?.displayZoom ?? 5.0
    }

    private var minZoom: Float {
        hasUltraWide ? 0.5 : 1.0
    }

    private var maxZoom: Float {
        controller.isFrontCamera ? 3.0 : 15.0
    }

    private var quickStops: [Float] {
        if controller.isFrontCamera {
            return [1.0, 1.5, 2.0]
        }
        var stops: [Float] = []
        if hasUltraWide { stops.append(0.5) }
        stops.append(1.0)
        stops.append(2.0)
        stops.append(teleStop)
        return stops
    }

    private func activeBucketStop(for z: Float, in stops: [Float]) -> Float {
        guard !stops.isEmpty else { return 1.0 }
        var chosen = stops[0]
        for s in stops {
            if z >= s - 0.02 {
                chosen = s
            }
        }
        return chosen
    }

    private func compactLabel(for stop: Float, isSelected: Bool, currentZoom: Float) -> String {
        let val = isSelected ? (round(currentZoom * 10.0) / 10.0) : stop
        let numStr: String
        if val < 1.0 {
            let tenths = Int(round(val * 10.0))
            numStr = ".\(tenths)"
        } else if abs(val - round(val)) < 0.05 {
            numStr = "\(Int(round(val)))"
        } else {
            numStr = String(format: "%.1f", val)
        }
        return isSelected ? "\(numStr)×" : numStr
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if isWheelExpanded {
                ArcZoomWheelRepresentable(
                    currentZoom: controller.displayZoom,
                    minZoom: minZoom,
                    maxZoom: maxZoom,
                    teleZoom: teleStop
                )
                .frame(maxWidth: .infinity)
                .frame(height: 92)
                .contentShape(Rectangle())
                .gesture(arcWheelDragGesture)
                .simultaneousGesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleTapOnArcWheel(at: value.location)
                        }
                )
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else {
                collapsedQuickZoomPills
                    .gesture(collapsedBarDragGesture)
                    .transition(.opacity)
            }
        }
    }

    private var collapsedQuickZoomPills: some View {
        let stops = quickStops
        let activeStop = activeBucketStop(for: controller.displayZoom, in: stops)
        let nativeYellow = Color(red: 1.0, green: 0.82, blue: 0.05)

        return HStack(spacing: 8) {
            ForEach(stops, id: \.self) { stop in
                let isSelected = abs(activeStop - stop) < 0.01
                Button(action: {
                    UISelectionFeedbackGenerator().selectionChanged()
                    if isSelected {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            controller.activeDrawer = .lensZoom
                        }
                        scheduleAutoCollapse()
                    } else {
                        controller.setDisplayZoom(stop, allowLensSwitch: true, animatedRamp: true)
                    }
                }) {
                    Text(compactLabel(for: stop, isSelected: isSelected, currentZoom: controller.displayZoom))
                        .font(.system(size: isSelected ? 12.5 : 12.0, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? nativeYellow : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: isSelected ? 37 : 28, height: isSelected ? 37 : 28)
                        .background(
                            Circle()
                                .fill(Color(white: 0.16).opacity(isSelected ? 0.86 : 0.45))
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color.black.opacity(0.28), in: Capsule())
    }

    private var collapsedBarDragGesture: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                if !isWheelExpanded {
                    UISelectionFeedbackGenerator().selectionChanged()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.84)) {
                        controller.activeDrawer = .lensZoom
                    }
                }
                applyDragDelta(translationX: value.translation.width)
            }
            .onEnded { _ in
                controller.wheelDragStartZoom = nil
                scheduleAutoCollapse()
            }
    }

    private var arcWheelDragGesture: some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                controller.wheelAutoCollapseGen &+= 1
                applyDragDelta(translationX: value.translation.width)
            }
            .onEnded { _ in
                controller.wheelDragStartZoom = nil
                scheduleAutoCollapse()
            }
    }

    private func applyDragDelta(translationX: CGFloat) {
        if controller.wheelDragStartZoom == nil {
            controller.wheelDragStartZoom = controller.displayZoom
            controller.wheelLastHapticTenth = Int(round(controller.displayZoom * 10.0))
        }
        guard let baseZ = controller.wheelDragStartZoom else { return }
        let deltaOctaves = Float(-translationX / 82.0)
        let rawZ = baseZ * pow(2.0, deltaOctaves)
        let clamped = min(max(rawZ, minZoom), maxZoom)
        let tenth = Int(round(clamped * 10.0))
        if tenth != controller.wheelLastHapticTenth {
            controller.wheelLastHapticTenth = tenth
            UISelectionFeedbackGenerator().selectionChanged()
        }
        controller.setDisplayZoom(clamped, allowLensSwitch: true, animatedRamp: false)
    }

    private func handleTapOnArcWheel(at location: CGPoint) {
        let screenW = UIScreen.main.bounds.width
        let dx = location.x - screenW * 0.5
        let approxDeg = (dx / 232.0) * (180.0 / .pi)
        let targetOctaves = Float(approxDeg / ArcZoomWheelCanvasView.degreesPerOctave)
        let rawTarget = controller.displayZoom * pow(2.0, targetOctaves)
        // 若点击位置靠近主档位（0.5 / 1 / 2 / 5 / 15），直接吸附到主档位
        let candidates: [Float] = [0.5, 1.0, 2.0, teleStop, 15.0].filter { $0 >= minZoom && $0 <= maxZoom }
        if let nearest = candidates.min(by: { abs(log2($0) - log2(max(rawTarget, 0.2))) < abs(log2($1) - log2(max(rawTarget, 0.2))) }),
           abs(log2(nearest) - log2(max(rawTarget, 0.2))) < 0.22 {
            UISelectionFeedbackGenerator().selectionChanged()
            controller.setDisplayZoom(nearest, allowLensSwitch: true, animatedRamp: true)
        }
        scheduleAutoCollapse()
    }

    private func scheduleAutoCollapse() {
        controller.wheelAutoCollapseGen &+= 1
        let gen = controller.wheelAutoCollapseGen
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
            if self.controller.wheelAutoCollapseGen == gen && self.controller.activeDrawer == .lensZoom {
                withAnimation(.easeInOut(duration: 0.22)) {
                    self.controller.activeDrawer = nil
                }
            }
        }
    }
}

// MARK: - 4:3 / 16:9 画幅自适应构图九宫格 + 水平仪叠加层

private struct HorizonLevelCapsuleView: View {
    @ObservedObject var levelModel: HorizonLevelModel
    let accent: Color

    var body: some View {
        ZStack {
            HStack(spacing: 56) {
                Rectangle()
                    .fill(levelModel.isLevel ? accent : Color.white.opacity(0.45))
                    .frame(width: 18, height: 1.5)
                Rectangle()
                    .fill(levelModel.isLevel ? accent : Color.white.opacity(0.45))
                    .frame(width: 18, height: 1.5)
            }
            Capsule()
                .fill(levelModel.isLevel ? accent : Color.white.opacity(0.9))
                .frame(width: 50, height: levelModel.isLevel ? 2.2 : 1.5)
                .rotationEffect(.degrees(-levelModel.levelAngle))
        }
    }
}

private struct GridAndLevelOverlay: View {
    let isVisible: Bool
    let isPhotoMode: Bool
    let isLandscape: Bool
    let customAspect: CGFloat?
    let explicitPhotoRect: CGRect?
    let showHorizonLevel: Bool
    let levelModel: HorizonLevelModel
    let accent: Color

    var body: some View {
        GeometryReader { geo in
            let containerW = geo.size.width
            let containerH = geo.size.height
            let targetAspect: CGFloat = {
                if let customAspect, customAspect > 0.05 {
                    return customAspect
                }
                return isPhotoMode
                    ? (isLandscape ? (4.0 / 3.0) : (3.0 / 4.0))
                    : (isLandscape ? (16.0 / 9.0) : (9.0 / 16.0))
            }()

            let resolvedRect: CGRect = {
                if let explicitPhotoRect, explicitPhotoRect.width > 1, explicitPhotoRect.height > 1 {
                    return explicitPhotoRect
                }
                guard containerW > 0, containerH > 0 else { return .zero }
                let containerAspect = containerW / containerH
                let size: CGSize
                if containerAspect > targetAspect {
                    let h = containerH
                    size = CGSize(width: h * targetAspect, height: h)
                } else {
                    let w = containerW
                    size = CGSize(width: w, height: w / targetAspect)
                }
                return CGRect(
                    x: (containerW - size.width) * 0.5,
                    y: (containerH - size.height) * 0.5,
                    width: size.width,
                    height: size.height
                )
            }()

            ZStack {
                if isPhotoMode && explicitPhotoRect == nil {
                    RoundedRectangle(cornerRadius: 2)
                        .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
                        .frame(width: resolvedRect.width, height: resolvedRect.height)
                }

                if isVisible {
                    ZStack {
                        Path { path in
                            let w = resolvedRect.width, h = resolvedRect.height
                            for i in 1...2 {
                                let x = w * CGFloat(i) / 3.0
                                path.move(to: CGPoint(x: x, y: 0))
                                path.addLine(to: CGPoint(x: x, y: h))
                                let y = h * CGFloat(i) / 3.0
                                path.move(to: CGPoint(x: 0, y: y))
                                path.addLine(to: CGPoint(x: w, y: y))
                            }
                        }
                        .stroke(Color.white.opacity(0.24), lineWidth: 0.7)
                        .frame(width: resolvedRect.width, height: resolvedRect.height)

                        if showHorizonLevel {
                            HorizonLevelCapsuleView(levelModel: levelModel, accent: accent)
                        }
                    }
                }
            }
            .position(x: resolvedRect.midX, y: resolvedRect.midY)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - 顶部 5 栏等宽参数条（镜头 | 曝光 | 快门 | 感光 | 色温，宽敞不换行）

private struct TopCameraHUDStrip: View {
    @ObservedObject var controller: LogCameraController
    @ObservedObject var telemetry: CameraTelemetry
    let accent: Color

    var body: some View {
        let imported = controller.currentImportedItem
        HStack(spacing: 5) {
            hudCell(
                title: String(localized: "Lens"),
                value: controller.isImportMode ? (imported?.exifFocalText ?? "—") : controller.currentFocalMMText,
                badge: nil,
                isActive: !controller.isImportMode && controller.activeDrawer == .lensZoom,
                isReadOnly: controller.isImportMode
            ) {
                toggleDrawer(.lensZoom)
            }

            hudCell(
                title: String(localized: "Exposure"),
                value: String(format: "%+.1f", controller.evBias),
                badge: abs(controller.evBias) > 0.05 ? "M" : nil,
                isActive: controller.activeDrawer == .evBias,
                isReadOnly: false
            ) {
                toggleDrawer(.evBias)
            }

            let activeShutter = controller.shutterDenom > 0 ? controller.shutterDenom : telemetry.liveShutterDenom
            hudCell(
                title: String(localized: "Shutter"),
                value: controller.isImportMode ? (imported?.exifShutterText ?? "—") : "1/\(activeShutter)",
                badge: controller.isImportMode ? nil : (controller.isExposureLocked ? "L" : (controller.shutterDenom == 0 ? "A" : nil)),
                isActive: !controller.isImportMode && controller.activeDrawer == .shutter,
                isReadOnly: controller.isImportMode
            ) {
                toggleDrawer(.shutter)
            }

            let activeISO = controller.isoValue > 0 ? controller.isoValue : telemetry.liveISO
            hudCell(
                title: String(localized: "ISO"),
                value: controller.isImportMode ? (imported?.exifISOText ?? "—") : "\(activeISO)",
                badge: controller.isImportMode ? nil : (controller.isExposureLocked ? "L" : (controller.isoValue == 0 ? "A" : nil)),
                isActive: !controller.isImportMode && controller.activeDrawer == .iso,
                isReadOnly: controller.isImportMode
            ) {
                toggleDrawer(.iso)
            }

            let activeK = controller.wbKelvin > 0 ? Int(controller.wbKelvin) : telemetry.liveKelvin
            let wbBadge: String? = controller.isImportMode
                ? (controller.wbKelvin == 0 ? "A" : "M")
                : (controller.isWBLocked ? "L" : (controller.wbKelvin == 0 ? "A" : nil))
            hudCell(
                title: String(localized: "WB"),
                value: "\(activeK)K",
                badge: wbBadge,
                isActive: controller.activeDrawer == .whiteBalance,
                isReadOnly: false
            ) {
                toggleDrawer(.whiteBalance)
            }
        }
    }

    private func toggleDrawer(_ d: ActiveControlDrawer) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeOut(duration: 0.15)) {
            controller.activeDrawer = (controller.activeDrawer == d) ? nil : d
        }
    }

    private func hudCell(
        title: String,
        value: String,
        badge: String?,
        isActive: Bool,
        isReadOnly: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 3) {
                    Text(title)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundColor(isActive ? .black.opacity(0.8) : .white.opacity(isReadOnly ? 0.42 : 0.7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                    Spacer(minLength: 0)
                    if let badge {
                        Text(badge)
                            .font(.system(size: 8, weight: .bold, design: .monospaced))
                            .foregroundColor(isActive ? accent : .black)
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 0.5)
                            .background(isActive ? Color.black.opacity(0.78) : accent, in: RoundedRectangle(cornerRadius: 3))
                    }
                }
                Text(value)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .foregroundColor(isActive ? .black : .white.opacity(isReadOnly ? 0.52 : 1.0))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isActive ? accent : Color.black.opacity(isReadOnly ? 0.38 : 0.56), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.white.opacity(isActive ? 0.0 : (isReadOnly ? 0.06 : 0.12)), lineWidth: 0.6)
            )
        }
        .disabled(isReadOnly)
    }
}

private struct RecordingTimecodeBadge: View {
    @ObservedObject var telemetry: CameraTelemetry
    let isRecording: Bool

    var body: some View {
        let totalTenths = Int(telemetry.recordingSeconds * 10.0)
        let mins = (totalTenths / 10) / 60
        let secs = (totalTenths / 10) % 60
        let tenths = totalTenths % 10
        let badgeContent = HStack(spacing: 6) {
            Circle()
                .fill(isRecording ? Color.red : Color.white.opacity(0.45))
                .frame(width: 6.5, height: 6.5)
            Text(String(format: "%02d:%02d.%d", mins, secs, tenths))
                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                .foregroundColor(isRecording ? .white : .white.opacity(0.92))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)

        if #available(iOS 26.0, *) {
            badgeContent
                .glassEffect(isRecording ? .regular.tint(.red) : .regular, in: .capsule)
        } else {
            badgeContent
                .background(isRecording ? Color.red.opacity(0.28) : Color.black.opacity(0.68), in: Capsule())
                .overlay(
                    Capsule()
                        .stroke(isRecording ? Color.red.opacity(0.7) : Color.white.opacity(0.16), lineWidth: 0.8)
                )
        }
    }
}

// MARK: - 原生 UIMenu 左侧空白槽位对齐图标生成器（全部使用单列图标槽位，不混用 state 列，锁图标与勾号同列且绝不把文字向右顶）

private enum MenuGutterIcons {
    static let checkmark: UIImage = renderSlotIcon(systemName: "checkmark", weight: .bold)
    static let lock: UIImage = renderSlotIcon(systemName: "lock.fill", weight: .semibold)
    static let blank: UIImage = {
        let size = CGSize(width: 18, height: 18)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in }
            .withRenderingMode(.alwaysTemplate)
    }()

    private static func renderSlotIcon(systemName: String, weight: UIImage.SymbolWeight) -> UIImage {
        let canvas = CGSize(width: 18, height: 18)
        let cfg = UIImage.SymbolConfiguration(pointSize: 13, weight: weight)
        let sym = UIImage(systemName: systemName, withConfiguration: cfg) ?? UIImage()
        let renderer = UIGraphicsImageRenderer(size: canvas)
        return renderer.image { _ in
            let s = sym.size
            let origin = CGPoint(x: (canvas.width - s.width) * 0.5, y: (canvas.height - s.height) * 0.5)
            sym.draw(at: origin)
        }
        .withRenderingMode(.alwaysTemplate)
    }
}

// MARK: - 主界面

struct CameraMainView: View {
    @StateObject private var controller = LogCameraController()
    @ObservedObject private var purchaseManager = ProPurchaseManager.shared
    @ObservedObject private var diagnostics = CrashDiagnosticsManager.shared
    @State private var showAboutModal = false
    @State private var showSavePresetAlert = false
    @State private var presetNameDraft = ""
    @State private var renamingPreset: FilmLookPreset? = nil
    @State private var renamePresetDraft = ""

    private let accent = Color(red: 0.95, green: 0.74, blue: 0.24)

    private var currentFilm: FilmStockItem {
        let idx = min(max(controller.params.filmIndex, 0), SpectralCatalog.films.count - 1)
        return SpectralCatalog.films[idx]
    }

    private var currentPaper: PrintMediumItem {
        let idx = min(max(controller.params.paperIndex, 0), SpectralCatalog.papers.count - 1)
        return SpectralCatalog.papers[idx]
    }

    private var isLandscape: Bool {
        controller.captureAngle == 0 || controller.captureAngle == 180
    }

    private var uiRotationDegrees: Double {
        if controller.captureAngle == 0 { return 90.0 }
        if controller.captureAngle == 180 { return -90.0 }
        return 0.0
    }

    var body: some View {
        GeometryReader { geo in
            let containerW = isLandscape ? geo.size.height : geo.size.width
            let containerH = isLandscape ? geo.size.width : geo.size.height
            let isPhotoStage = controller.isImportMode || controller.captureMode == .photo
            let rebateStyle = controller.activePhotoRebateStyle
            let photoAspect: CGFloat = {
                if let customAspect = controller.currentImportedAspectRatio, customAspect > 0.05 {
                    return customAspect
                }
                return isPhotoStage
                    ? (isLandscape ? (4.0 / 3.0) : (3.0 / 4.0))
                    : (isLandscape ? (16.0 / 9.0) : (9.0 / 16.0))
            }()
            let stageLayout = FilmRebateStageLayout.compute(
                containerSize: CGSize(width: containerW, height: containerH),
                photoAspect: photoAspect,
                style: rebateStyle,
                orientation: controller.filmRebateOrientation,
                topSafeInset: isLandscape ? 0 : 132,
                bottomSafeInset: isLandscape ? 0 : 132,
                leadingSafeInset: isLandscape ? 0 : 8,
                trailingSafeInset: isLandscape ? 0 : 8
            )
            let windowPhotoRect: CGRect? = {
                guard rebateStyle != .none else { return nil }
                let dx = stageLayout.photoRect.midX - containerW * 0.5
                let dy = stageLayout.photoRect.midY - containerH * 0.5
                let winMidX: CGFloat
                let winMidY: CGFloat
                let winW: CGFloat
                let winH: CGFloat
                if uiRotationDegrees == 90.0 {
                    winMidX = geo.size.width * 0.5 - dy
                    winMidY = geo.size.height * 0.5 + dx
                    winW = stageLayout.photoRect.height
                    winH = stageLayout.photoRect.width
                } else if uiRotationDegrees == -90.0 {
                    winMidX = geo.size.width * 0.5 + dy
                    winMidY = geo.size.height * 0.5 - dx
                    winW = stageLayout.photoRect.height
                    winH = stageLayout.photoRect.width
                } else {
                    winMidX = geo.size.width * 0.5 + dx
                    winMidY = geo.size.height * 0.5 + dy
                    winW = stageLayout.photoRect.width
                    winH = stageLayout.photoRect.height
                }
                return CGRect(x: winMidX - winW * 0.5, y: winMidY - winH * 0.5, width: winW, height: winH)
            }()

            ZStack {
                Color.black.ignoresSafeArea()

                if let coordinator = controller.canvasCoordinator {
                    MetalPreviewView(coordinator: coordinator, customPhotoRect: windowPhotoRect)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .ignoresSafeArea()
                }

                // 物理快门帘幕闪烁反馈
                Color.black
                    .opacity(controller.shutterCurtainOpacity)
                    .animation(.easeInOut(duration: 0.08), value: controller.shutterCurtainOpacity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                // 触屏对焦准星
                if let focusPt = controller.focusReticlePoint {
                    FocusReticleShape()
                        .stroke(accent, lineWidth: 1.6)
                        .frame(width: 54, height: 54)
                        .position(focusPt)
                        .allowsHitTesting(false)
                }

                // 随横竖屏自动旋转的胶片片基边框、构图网格、水平仪与操控界面
                ZStack {
                    if rebateStyle != .none {
                        FilmRebateStageOverlay(
                            layout: stageLayout,
                            style: rebateStyle,
                            filmName: controller.resolvedRebateImprint(for: currentFilm),
                            frameNumber: controller.previewRebateFrameNumber,
                            isMonochrome: currentFilm.category == .blackAndWhite,
                            onTapImprintBand: {
                                UISelectionFeedbackGenerator().selectionChanged()
                                controller.showRebateImprintSheet = true
                            }
                        )
                    }

                    GridAndLevelOverlay(
                        isVisible: controller.showGridAndLevel,
                        isPhotoMode: isPhotoStage,
                        isLandscape: isLandscape,
                        customAspect: controller.currentImportedAspectRatio,
                        explicitPhotoRect: rebateStyle == .none ? nil : stageLayout.photoRect,
                        showHorizonLevel: !controller.isImportMode,
                        levelModel: controller.levelModel,
                        accent: accent
                    )

                    if isLandscape {
                        landscapeLayout
                    } else {
                        portraitLayout
                    }
                }
                .frame(
                    width: containerW,
                    height: containerH
                )
                .rotationEffect(.degrees(uiRotationDegrees))
                .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
                .animation(.easeInOut(duration: 0.2), value: controller.captureAngle)

                #if APP_STORE
                if controller.showProPaywall && !purchaseManager.isProUnlocked {
                    ProPaywallModalView(
                        purchaseManager: purchaseManager,
                        accent: accent,
                        onClose: { controller.showProPaywall = false }
                    )
                }
                #endif

                if showAboutModal {
                    AboutSpektraVideoModalView(
                        accent: accent,
                        onClose: { showAboutModal = false }
                    )
                }
            }
            .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .sheet(isPresented: $controller.showRebateImprintSheet) {
            FilmRebateImprintSheet(
                customImprintText: $controller.customRebateImprint,
                frameNumber: $controller.rebateFrameNumber,
                defaultFilmImprint: FilmRebateCatalog.defaultEdgeImprint(for: currentFilm),
                accent: accent
            )
        }
        .alert(
            String(localized: "Previous Crash Detected"),
            isPresented: $diagnostics.shouldPromptCrashReport
        ) {
            Button(String(localized: "Share Report")) {
                diagnostics.exportPendingCrashReport()
            }
            Button(String(localized: "Not Now"), role: .cancel) {
                diagnostics.dismissPendingCrashReport()
            }
        } message: {
            Text(String(localized: "Share an anonymous diagnostic report to help fix this issue. It includes device model, camera settings, and crash log only—no photos or personal data."))
        }
        .alert(
            String(localized: "Save Look Preset"),
            isPresented: $showSavePresetAlert
        ) {
            TextField(String(localized: "Preset Name"), text: $presetNameDraft)
            Button(String(localized: "Save")) {
                controller.saveCurrentLookAsPreset(named: presetNameDraft)
            }
            Button(String(localized: "Cancel"), role: .cancel) {}
        } message: {
            Text(String(localized: "Saves the current film, paper, diffusion, grain, and tone settings."))
        }
        .alert(
            String(localized: "Rename Preset"),
            isPresented: Binding(
                get: { renamingPreset != nil },
                set: { if !$0 { renamingPreset = nil } }
            )
        ) {
            TextField(String(localized: "Preset Name"), text: $renamePresetDraft)
            Button(String(localized: "Save")) {
                if let target = renamingPreset {
                    controller.renamePreset(target, to: renamePresetDraft)
                }
                renamingPreset = nil
            }
            Button(String(localized: "Cancel"), role: .cancel) {
                renamingPreset = nil
            }
        }
        .onAppear { controller.start() }
    }

    // MARK: - 竖屏布局

    private var portraitLayout: some View {
        VStack(spacing: 6) {
            topFormatAndUtilityRow
            TopCameraHUDStrip(controller: controller, telemetry: controller.telemetry, accent: accent)

            Spacer()

            if controller.isLoadingImport {
                toastBadge(String(localized: "Loading photo…"))
            } else if let toast = controller.statusToast {
                toastBadge(toast)
            }
            if let drawer = controller.activeDrawer, drawer != .lensZoom {
                activeDrawerView(drawer)
            }

            if controller.isImportMode {
                if controller.importedItems.count > 1 && controller.activeDrawer == nil {
                    importedFilmstripBar
                        .padding(.bottom, 2)
                }
            } else {
                if controller.captureMode == .video {
                    RecordingTimecodeBadge(telemetry: controller.telemetry, isRecording: controller.isRecording)
                        .padding(.bottom, 4)
                }

                if controller.activeDrawer == nil || controller.activeDrawer == .lensZoom {
                    cameraZoomAndImportRow
                        .padding(.bottom, 4)
                }
            }

            bottomCompactBar
        }
        .padding(.top, 62)
        .padding(.bottom, 18)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - 横屏布局

    private var landscapeLayout: some View {
        HStack(spacing: 8) {
            VStack(alignment: .center, spacing: 6) {
                topFormatAndUtilityRow
                TopCameraHUDStrip(controller: controller, telemetry: controller.telemetry, accent: accent)

                Spacer()

                if controller.isLoadingImport {
                    toastBadge(String(localized: "Loading photo…"))
                } else if let toast = controller.statusToast {
                    toastBadge(toast)
                }
                if let drawer = controller.activeDrawer, drawer != .lensZoom {
                    activeDrawerView(drawer)
                        .frame(maxWidth: 520)
                } else if controller.isImportMode {
                    if controller.importedItems.count > 1 {
                        importedFilmstripBar
                            .frame(maxWidth: 480)
                    }
                } else {
                    NativeCameraZoomControl(controller: controller, accent: accent)
                        .frame(maxWidth: 420)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            rightLandscapeRail
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.leading, controller.captureAngle == 0 ? 62 : 14)
        .padding(.trailing, controller.captureAngle == 180 ? 62 : 14)
        .padding(.vertical, 8)
    }

    // MARK: - 顶部第 1 行：采集画质（左） | 平台·编码·色域（中） | 网格与分屏开关（右）

    private var topFormatAndUtilityRow: some View {
        HStack(spacing: 6) {
            if controller.isImportMode {
                leftImportedSourceMenu
            } else {
                leftCaptureSpecMenu
            }

            Spacer(minLength: 4)

            // 顶部中间：编码 · 色域 · 平台格式原生液态玻璃菜单（位于同一 HStack 流中，绝不与左右按钮叠压）
            centerFormatSpecMenu

            Spacer(minLength: 4)

            HStack(spacing: 6) {
                // 九宫格 + 水平仪一体开关
                Button(action: {
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.showGridAndLevel.toggle()
                }) {
                    Image(systemName: "viewfinder")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(controller.showGridAndLevel ? .black : .white)
                        .frame(width: 30, height: 30)
                        .background(controller.showGridAndLevel ? accent : Color.black.opacity(0.6), in: Circle())
                }

                // 原片分屏对比开关
                Button(action: {
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.params.splitCompareRatio = controller.params.splitCompareRatio > 0.01 ? 0.0 : 0.5
                }) {
                    Image(systemName: "rectangle.lefthalf.inset.filled")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(controller.params.splitCompareRatio > 0.01 ? .black : .white)
                        .frame(width: 30, height: 30)
                        .background(controller.params.splitCompareRatio > 0.01 ? accent : Color.black.opacity(0.6), in: Circle())
                }
            }
        }
    }

    // 原生 Menu 单行菜单项：不混用 Picker/Toggle 的 state 列，统一使用单列 18×18 槽位图标（✓ / 🔒 / 空白），文字左边距 100% 对齐
    private func nativeMenuButton(
        title: String,
        isSelected: Bool,
        isLockedPro: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label {
                Text(title)
            } icon: {
                Image(uiImage: isSelected ? MenuGutterIcons.checkmark : (isLockedPro ? MenuGutterIcons.lock : MenuGutterIcons.blank))
            }
        }
    }

    // 左按钮（原生液态玻璃 Menu）：保留分辨率、拍摄帧率与保存规格
    private var leftCaptureSpecMenu: some View {
        Menu {
            if controller.captureMode == .photo {
                Section(String(localized: "Photo Resolution (4:3)")) {
                    ForEach(controller.availablePhotoDimensions) { dim in
                        nativeMenuButton(
                            title: dim.menuTitle,
                            isSelected: controller.selectedPhotoDimension == dim
                        ) {
                            controller.setPhotoDimension(dim)
                        }
                    }
                }

                Section(String(localized: "Save Options")) {
                    nativeMenuButton(
                        title: String(localized: "Save Processed Only"),
                        isSelected: controller.currentPhotoSaveSpec == .renderedOnly
                    ) {
                        controller.selectPhotoSaveSpec(.renderedOnly)
                    }
                    nativeMenuButton(
                        title: "Apple ProRaw",
                        isSelected: controller.currentPhotoSaveSpec == .appleProRaw
                    ) {
                        controller.selectPhotoSaveSpec(.appleProRaw)
                    }
                    nativeMenuButton(
                        title: String(localized: "Save RAW & Processed"),
                        isSelected: controller.currentPhotoSaveSpec == .saveBoth,
                        isLockedPro: !purchaseManager.isProUnlocked
                    ) {
                        controller.selectPhotoSaveSpec(.saveBoth)
                    }
                }
            } else {
                Section(String(localized: "Video Resolution (16:9)")) {
                    nativeMenuButton(
                        title: "1080p HD (1920×1080)",
                        isSelected: !controller.is4K
                    ) {
                        controller.is4K = false
                    }
                    nativeMenuButton(
                        title: "4K UHD (3840×2160)",
                        isSelected: controller.is4K
                    ) {
                        controller.is4K = true
                    }
                }

                Section(String(localized: "Frame Rate")) {
                    ForEach([24, 30, 60], id: \.self) { rate in
                        nativeMenuButton(
                            title: "\(rate) fps",
                            isSelected: controller.fps == rate
                        ) {
                            controller.fps = rate
                        }
                    }
                }

                Section {
                    nativeMenuButton(
                        title: String(localized: "Lock Constant Frame Rate (CFR)"),
                        isSelected: controller.lockFrameRate
                    ) {
                        controller.lockFrameRate.toggle()
                    }
                }

                Section(String(localized: "Save Options")) {
                    nativeMenuButton(
                        title: String(localized: "Save Processed Only"),
                        isSelected: controller.currentVideoSaveSpec == .renderedOnly
                    ) {
                        controller.selectVideoSaveSpec(.renderedOnly)
                    }
                    nativeMenuButton(
                        title: "Apple Log 10-bit",
                        isSelected: controller.currentVideoSaveSpec == .appleLog10Bit
                    ) {
                        controller.selectVideoSaveSpec(.appleLog10Bit)
                    }
                    nativeMenuButton(
                        title: String(localized: "Save Log & Processed"),
                        isSelected: controller.currentVideoSaveSpec == .saveBoth,
                        isLockedPro: !purchaseManager.isProUnlocked
                    ) {
                        controller.selectVideoSaveSpec(.saveBoth)
                    }
                }
            }

            if !controller.isRecording {
                Section(String(localized: "Import & Develop")) {
                    importActionsMenuItems
                }

                Section {
                    Button {
                        showAboutModal = true
                    } label: {
                        Label(String(localized: "About SpektraVideo"), systemImage: "info.circle")
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                if controller.isImportMode || controller.captureMode == .photo {
                    Text(controller.selectedPhotoDimension.shortLabel)
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundColor(.black)
                        .lineLimit(1)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 2)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 3.5))

                    Text(controller.photoSaveSpecShortBadge)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .allowsTightening(true)
                } else {
                    Text(controller.is4K ? "4K" : "1080p")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundColor(.black)
                        .lineLimit(1)
                        .padding(.horizontal, 4.5)
                        .padding(.vertical, 2)
                        .background(Color.white, in: RoundedRectangle(cornerRadius: 3.5))

                    Text("\(controller.fps)fps · \(controller.videoSaveSpecShortBadge)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .allowsTightening(true)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
            )
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    // 中间按钮（原生液态玻璃 Menu）：平台选择放第一行（纯平台名无参数），输出画面尺寸与编码色域
    private var centerFormatSpecMenu: some View {
        Menu {
            Section {
                Menu {
                    Section(String(localized: "Highest quality per platform to avoid recompression")) {
                        ForEach(SocialExportPreset.allCases) { preset in
                            let isLocked = preset.requiresProPurchase && !purchaseManager.isProUnlocked
                            nativeMenuButton(
                                title: preset.menuTitle,
                                isSelected: controller.selectedExportPreset == preset,
                                isLockedPro: isLocked
                            ) {
                                controller.applyExportPreset(preset)
                            }
                        }
                    }
                } label: {
                    Label {
                        Text(String(localized: "Preset Specs"))
                    } icon: {
                        Image(uiImage: purchaseManager.isProUnlocked ? MenuGutterIcons.blank : MenuGutterIcons.lock)
                    }
                }
            }

            if controller.isImportMode || controller.captureMode == .photo {
                Section(String(localized: "Output Dimensions")) {
                    ForEach(ExportDimensionLimit.allCases) { dim in
                        nativeMenuButton(
                            title: dim.label,
                            isSelected: controller.exportDimensionLimit == dim
                        ) {
                            controller.updateExportSpec(dimension: dim)
                        }
                    }
                }

                Section(String(localized: "Format & Color Gamut")) {
                    ForEach(ExportFileFormat.allCases) { fmt in
                        nativeMenuButton(
                            title: String(format: NSLocalizedString("Format: %@", comment: ""), fmt.label),
                            isSelected: controller.exportFileFormat == fmt
                        ) {
                            controller.updateExportSpec(format: fmt)
                        }
                    }
                    ForEach(ExportColorGamut.allCases) { gamut in
                        nativeMenuButton(
                            title: String(format: NSLocalizedString("Color Gamut: %@", comment: ""), gamut.menuTitle),
                            isSelected: controller.exportColorGamut == gamut
                        ) {
                            controller.updateExportSpec(gamut: gamut)
                        }
                    }
                    nativeMenuButton(
                        title: String(localized: "HDR Gain Map"),
                        isSelected: controller.exportHDREnabled
                    ) {
                        controller.updateExportSpec(hdrEnabled: !controller.exportHDREnabled)
                    }
                }
            } else {
                Section(String(localized: "Video Codec")) {
                    ForEach(VideoCodecPreset.allCases, id: \.rawValue) { preset in
                        nativeMenuButton(
                            title: preset.menuTitle,
                            isSelected: controller.codecPreset == preset
                        ) {
                            controller.codecPreset = preset
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 5) {
                if controller.isImportMode || controller.captureMode == .photo {
                    let platformTitle = controller.selectedExportPreset?.name ?? String(localized: "Custom")
                    let fmtTag = controller.exportFileFormat.label
                    let gamutTag = controller.exportColorGamut.shortLabel
                    Text("\(platformTitle) · \(fmtTag) \(gamutTag)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                } else {
                    let platformTitle = controller.selectedExportPreset?.name ?? String(localized: "Original Quality")
                    Text("\(platformTitle) · \(controller.codecPreset.shortBadge)")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
            )
            .layoutPriority(1)
        }
    }

    // MARK: - 相册 / 文件 / 文件夹导入菜单与多图切换条

    @ViewBuilder
    private var importActionsMenuItems: some View {
        let busy = controller.isLoadingImport || controller.isDevelopingImport
        Button {
            controller.presentPhotosImportPicker()
        } label: {
            Label(String(localized: "Choose from Photos"), systemImage: "photo.on.rectangle")
        }
        .disabled(busy)

        Button {
            controller.presentFilesImportPicker()
        } label: {
            Label(String(localized: "Choose from Files"), systemImage: "doc.badge.plus")
        }
        .disabled(busy)

        Button {
            controller.presentFolderImportPicker()
        } label: {
            Label(String(localized: "Import Folder"), systemImage: "folder")
        }
        .disabled(busy)

        Button {
            CompanionAppLauncher.shared.openNegativeStudio(campaign: "spektravideo_inapp_import")
        } label: {
            Label(String(localized: "Invert Real Negatives in NegativeStudio"), systemImage: "film.stack")
        }
    }

    private var leftImportedSourceMenu: some View {
        let item = controller.currentImportedItem
        let isRaw = item?.isRaw ?? false
        let badgeText = item?.formatBadge ?? "IMG"
        let pillDetail: String = {
            if controller.importedItems.count > 1 {
                return "\(controller.selectedImportedIndex + 1)/\(controller.importedItems.count)"
            }
            return item?.dimensionText ?? ""
        }()
        let sectionHeader: String = {
            guard let item else { return String(localized: "Import & Develop") }
            if item.displayName.isEmpty {
                return item.dimensionText
            }
            return "\(item.displayName) · \(item.dimensionText)"
        }()

        return Menu {
            Section(sectionHeader) {
                importActionsMenuItems
            }
            Section {
                Button {
                    controller.exitImportMode()
                } label: {
                    Label(String(localized: "Back to Camera"), systemImage: "camera.fill")
                }
                .disabled(controller.isDevelopingImport)
            }
        } label: {
            HStack(spacing: 5) {
                Text(badgeText)
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundColor(.black)
                    .lineLimit(1)
                    .padding(.horizontal, 4.5)
                    .padding(.vertical, 2)
                    .background(isRaw ? accent : Color.white, in: RoundedRectangle(cornerRadius: 3.5))

                if !pillDetail.isEmpty {
                    Text(pillDetail)
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundColor(.white.opacity(0.65))
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(Color.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
            )
            .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var cameraZoomAndImportRow: some View {
        ZStack {
            NativeCameraZoomControl(controller: controller, accent: accent)

            if controller.activeDrawer == nil && !controller.isRecording {
                HStack {
                    Menu {
                        importActionsMenuItems
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(accent)
                            Text(String(localized: "Import"))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .allowsTightening(true)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.58), in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                        )
                    }
                    .disabled(controller.isLoadingImport || controller.isDevelopingImport)
                    Spacer()
                    if controller.hasFrontCamera {
                        Button {
                            controller.toggleFrontBackCamera()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.black.opacity(0.58), in: Circle())
                                .overlay(
                                    Circle()
                                        .stroke(Color.white.opacity(0.16), lineWidth: 0.7)
                                )
                        }
                        .accessibilityLabel(String(localized: "Switch Camera"))
                        .disabled(controller.isCapturingPhoto)
                    }
                }
            }
        }
    }

    private var importedFilmstripBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(controller.importedItems.enumerated()), id: \.element.id) { idx, item in
                        let selected = idx == controller.selectedImportedIndex
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            controller.selectImportedPhoto(at: idx)
                        } label: {
                            ZStack(alignment: .bottomTrailing) {
                                if let thumb = item.thumbnail {
                                    Image(uiImage: thumb)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 44, height: 44)
                                        .clipped()
                                } else {
                                    Color(white: 0.16)
                                        .frame(width: 44, height: 44)
                                        .overlay(
                                            Image(systemName: "photo")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundColor(.white.opacity(0.5))
                                        )
                                }

                                if item.isRaw {
                                    Text("RAW")
                                        .font(.system(size: 6.5, weight: .heavy, design: .monospaced))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 2.5)
                                        .padding(.vertical, 1)
                                        .background(accent, in: RoundedRectangle(cornerRadius: 2.5))
                                        .padding(2.5)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(selected ? accent : Color.white.opacity(0.18), lineWidth: selected ? 2.0 : 0.7)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(item.id)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
            }
            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
            )
            .onChange(of: controller.selectedImportedIndex) { _, newIdx in
                if newIdx >= 0, newIdx < controller.importedItems.count {
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(controller.importedItems[newIdx].id, anchor: .center)
                    }
                }
            }
        }
    }

    // MARK: - 底部竖屏控制坞与右侧横屏控制栏

    private var filmSelectorDockButton: some View {
        let activePreset = controller.activePreset
        let activeRebate = controller.activePhotoRebateStyle
        let iconName: String = {
            if activePreset != nil { return "star.fill" }
            return currentFilm.isCinema ? "movieclapper" : "film"
        }()
        let titleText = activePreset?.name ?? currentFilm.shortName
        let mediumLabel: String = {
            if activePreset != nil {
                return currentFilm.shortName
            }
            switch currentFilm.category {
            case .blackAndWhite:
                return String(format: NSLocalizedString("Grade %@", comment: ""), String(describing: SpectralCatalog.bwGrades[controller.params.bwGradeIndex]))
            case .slidePositive:
                return FilmCategory.slidePositive.displayName
            case .colorNegative, .cinemaNegative:
                return currentPaper.shortName
            }
        }()
        let dockSubtitle = activeRebate == .none ? mediumLabel : "\(activeRebate.shortTag) · \(mediumLabel)"

        return Button(action: {
            toggleDrawer(.filmLook)
        }) {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(controller.activeDrawer == .filmLook ? .black : accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(titleText)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(controller.activeDrawer == .filmLook ? .black : .white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .allowsTightening(true)
                    Text(dockSubtitle)
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundColor(controller.activeDrawer == .filmLook ? .black.opacity(0.75) : .white.opacity(0.65))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .allowsTightening(true)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(width: controller.isImportMode ? 106 : 116, height: 42, alignment: .leading)
            .background(controller.activeDrawer == .filmLook ? accent : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var bottomCompactBar: some View {
        Group {
            if controller.isImportMode {
                HStack(spacing: 7) {
                    filmSelectorDockButton

                    if controller.isDevelopingImport {
                        HStack(spacing: 6) {
                            ProgressView()
                                .tint(.black)
                                .scaleEffect(0.8)
                            Text(controller.importDevelopProgress ?? String(localized: "Developing…"))
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundColor(.black)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(accent, in: Capsule())
                    } else if controller.importedItems.count > 1 {
                        Button {
                            controller.activeDrawer = nil
                            controller.saveCurrentImportedPhoto()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text(String(localized: "Save Current"))
                                    .font(.system(size: 11.5, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.72)
                                    .allowsTightening(true)
                            }
                            .foregroundColor(.black)
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(accent, in: Capsule())
                        }

                        Button {
                            controller.activeDrawer = nil
                            controller.saveAllImportedPhotos()
                        } label: {
                            Text(String(format: NSLocalizedString("All (%@)", comment: ""), String(controller.importedItems.count)))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 9)
                                .frame(height: 42)
                                .background(accent.opacity(0.16), in: Capsule())
                                .overlay(
                                    Capsule()
                                        .stroke(accent.opacity(0.55), lineWidth: 0.8)
                                )
                        }
                    } else {
                        Button {
                            controller.activeDrawer = nil
                            controller.saveCurrentImportedPhoto()
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "square.and.arrow.down")
                                    .font(.system(size: 12, weight: .bold))
                                Text(String(localized: "Save Photo"))
                                    .font(.system(size: 12, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .allowsTightening(true)
                            }
                            .foregroundColor(.black)
                            .padding(.horizontal, 8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(accent, in: Capsule())
                        }
                    }

                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.exitImportMode()
                    } label: {
                        if controller.importedItems.count > 1 {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 42, height: 42)
                                .background(Color.white.opacity(0.12), in: Circle())
                        } else {
                            HStack(spacing: 4) {
                                Image(systemName: "camera.fill")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(String(localized: "Camera"))
                                    .font(.system(size: 11, weight: .bold))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                    .allowsTightening(true)
                            }
                            .foregroundColor(.white)
                            .padding(.horizontal, 10)
                            .frame(height: 42)
                            .background(Color.white.opacity(0.12), in: Capsule())
                        }
                    }
                    .accessibilityLabel(String(localized: "Back to Camera"))
                    .disabled(controller.isDevelopingImport)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 22))
            } else {
                ZStack {
                    HStack(spacing: 8) {
                        filmSelectorDockButton

                        Spacer(minLength: 74)

                        // 右侧：照片/视频切换 + 曝光/色温锁定
                        HStack(spacing: 6) {
                            captureModeSwitchPill

                            let anyLocked = controller.isExposureLocked || controller.isWBLocked
                            Button(action: {
                                UISelectionFeedbackGenerator().selectionChanged()
                                let next = !anyLocked
                                controller.isExposureLocked = next
                                controller.isWBLocked = next
                            }) {
                                Image(systemName: anyLocked ? "lock.fill" : "lock.open")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(anyLocked ? .black : .white)
                                    .frame(width: 34, height: 34)
                                    .background(anyLocked ? accent : Color.white.opacity(0.1), in: Circle())
                            }
                        }
                    }

                    shutterButton
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 22))
            }
        }
    }

    private var rightLandscapeRail: some View {
        VStack(spacing: 10) {
            if controller.isImportMode {
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.exitImportMode()
                } label: {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 42, height: 42)
                        .background(Color.white.opacity(0.12), in: Circle())
                }
                .disabled(controller.isDevelopingImport)

                if controller.importedItems.count > 1 && !controller.isDevelopingImport {
                    Button {
                        controller.activeDrawer = nil
                        controller.saveAllImportedPhotos()
                    } label: {
                        Text(String(format: NSLocalizedString("All (%@)", comment: ""), String(controller.importedItems.count)))
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundColor(accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 7)
                            .frame(height: 30)
                            .background(accent.opacity(0.16), in: Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(accent.opacity(0.55), lineWidth: 0.8)
                            )
                    }
                }

                Spacer()

                Button {
                    controller.activeDrawer = nil
                    controller.saveCurrentImportedPhoto()
                } label: {
                    ZStack {
                        Circle()
                            .fill(accent)
                            .frame(width: 52, height: 52)
                        if controller.isDevelopingImport {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Image(systemName: "square.and.arrow.down")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(.black)
                        }
                    }
                }
                .disabled(controller.isDevelopingImport)

                Spacer()
            } else {
                let anyLocked = controller.isExposureLocked || controller.isWBLocked
                Button(action: {
                    UISelectionFeedbackGenerator().selectionChanged()
                    let next = !anyLocked
                    controller.isExposureLocked = next
                    controller.isWBLocked = next
                }) {
                    Image(systemName: anyLocked ? "lock.fill" : "lock.open")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(anyLocked ? .black : .white)
                        .frame(width: 42, height: 42)
                        .background(anyLocked ? accent : Color.white.opacity(0.1), in: Circle())
                }

                captureModeSwitchPill

                if !controller.isRecording {
                    if controller.hasFrontCamera {
                        Button {
                            controller.toggleFrontBackCamera()
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.1), in: Circle())
                        }
                        .accessibilityLabel(String(localized: "Switch Camera"))
                        .disabled(controller.isCapturingPhoto)
                    }

                    Menu {
                        importActionsMenuItems
                    } label: {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(accent)
                            .frame(width: 38, height: 38)
                            .background(Color.white.opacity(0.1), in: Circle())
                    }
                    .disabled(controller.isLoadingImport || controller.isDevelopingImport)
                }

                Spacer()

                if controller.captureMode == .video {
                    RecordingTimecodeBadge(telemetry: controller.telemetry, isRecording: controller.isRecording)
                }

                shutterButton

                Spacer()
            }

            let landscapeActivePreset = controller.activePreset
            let landscapeIcon = landscapeActivePreset != nil ? "star.fill" : (currentFilm.isCinema ? "movieclapper" : "film")
            let landscapeTitle = landscapeActivePreset?.name ?? currentFilm.shortName
            Button(action: {
                toggleDrawer(.filmLook)
            }) {
                VStack(spacing: 2) {
                    Image(systemName: landscapeIcon)
                        .font(.system(size: 14, weight: .bold))
                    Text(landscapeTitle)
                        .font(.system(size: 8.5, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .foregroundColor(controller.activeDrawer == .filmLook ? .black : .white)
                .frame(width: 52, height: 44)
                .background(controller.activeDrawer == .filmLook ? accent : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 11))
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .background(Color.black.opacity(0.76), in: RoundedRectangle(cornerRadius: 20))
    }

    private var captureModeSwitchPill: some View {
        HStack(spacing: 2) {
            ForEach(CaptureMode.allCases) { mode in
                let active = controller.captureMode == mode
                Button(action: {
                    guard controller.captureMode != mode else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.setCaptureMode(mode)
                }) {
                    Text(mode.label)
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundColor(active ? .black : .white.opacity(0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .allowsTightening(true)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(active ? accent : Color.clear, in: Capsule())
                }
                .disabled(controller.isRecording || controller.isCapturingPhoto)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.1), in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
    }

    private func toggleDrawer(_ d: ActiveControlDrawer) {
        UISelectionFeedbackGenerator().selectionChanged()
        withAnimation(.easeOut(duration: 0.15)) {
            controller.activeDrawer = (controller.activeDrawer == d) ? nil : d
        }
    }

    private var shutterButton: some View {
        Button(action: {
            controller.activeDrawer = nil
            if controller.captureMode == .photo {
                controller.capturePhoto()
            } else {
                controller.toggleRecording()
            }
        }) {
            ZStack {
                Circle()
                    .stroke(controller.isCapturingPhoto ? accent : Color.white, lineWidth: 2.5)
                    .frame(width: 58, height: 58)

                if controller.captureMode == .photo {
                    Circle()
                        .fill(controller.isCapturingPhoto ? accent.opacity(0.85) : Color(white: 0.96))
                        .frame(width: 46, height: 46)
                    Circle()
                        .stroke(Color.black.opacity(0.16), lineWidth: 1.0)
                        .frame(width: 41, height: 41)
                } else if controller.isRecording {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.red)
                        .frame(width: 24, height: 24)
                } else {
                    Circle()
                        .fill(Color(red: 0.86, green: 0.14, blue: 0.14))
                        .frame(width: 46, height: 46)
                }
            }
        }
        .disabled(controller.isCapturingPhoto)
    }

    // MARK: - 磁力刻度波轮与胶片面板分发

    @ViewBuilder
    private func activeDrawerView(_ drawer: ActiveControlDrawer) -> some View {
        switch drawer {
        case .lensZoom:
            EmptyView()

        case .shutter:
            let stops = controller.captureMode == .photo ? LogCameraController.photoShutterStops : LogCameraController.shutterStops
            let curDenom = controller.shutterDenom > 0 ? controller.shutterDenom : controller.telemetry.liveShutterDenom
            let idx = stops.enumerated().min(by: { abs($0.element - curDenom) < abs($1.element - curDenom) })?.offset ?? 4
            MagneticStopWheel(
                title: String(localized: "Shutter Speed"),
                items: stops.map { "1/\($0)" },
                selectedIndex: idx,
                isAuto: controller.shutterDenom == 0,
                autoButtonLabel: String(localized: "Auto"),
                accent: accent,
                onSelectIndex: { i in guard stops.indices.contains(i) else { return }; controller.shutterDenom = stops[i] },
                onTapAuto: { controller.shutterDenom = 0 }
            )

        case .iso:
            let stops = LogCameraController.isoStops
            let curISO = controller.isoValue > 0 ? controller.isoValue : controller.telemetry.liveISO
            let idx = stops.enumerated().min(by: { abs($0.element - curISO) < abs($1.element - curISO) })?.offset ?? 6
            MagneticStopWheel(
                title: String(localized: "ISO Sensitivity"),
                items: stops.map { "\($0)" },
                selectedIndex: idx,
                isAuto: controller.isoValue == 0,
                autoButtonLabel: String(localized: "Auto"),
                accent: accent,
                onSelectIndex: { i in guard stops.indices.contains(i) else { return }; controller.isoValue = stops[i] },
                onTapAuto: { controller.isoValue = 0 }
            )

        case .whiteBalance:
            let stops = LogCameraController.wbStops
            let curK = controller.wbKelvin > 0 ? Int(controller.wbKelvin) : controller.telemetry.liveKelvin
            let idx = stops.enumerated().min(by: { abs($0.element - curK) < abs($1.element - curK) })?.offset ?? 26
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    wbQuickChip(String(localized: "Auto"), k: 0)
                    wbQuickChip(String(localized: "Tungsten"), k: 3200)
                    wbQuickChip(String(localized: "Fluorescent"), k: 4000)
                    wbQuickChip(String(localized: "Daylight"), k: 5200)
                    wbQuickChip(String(localized: "Cloudy"), k: 6500)
                }
                MagneticStopWheel(
                    title: String(localized: "WB"),
                    items: stops.map { "\($0)K" },
                    selectedIndex: idx,
                    isAuto: controller.wbKelvin == 0,
                    autoButtonLabel: String(localized: "Auto"),
                    accent: accent,
                    onSelectIndex: { i in guard stops.indices.contains(i) else { return }; controller.wbKelvin = Float(stops[i]) },
                    onTapAuto: { controller.wbKelvin = 0 }
                )
            }

        case .evBias:
            let evStops: [Float] = stride(from: -2.0, through: 2.001, by: 0.1).map { Float(round($0 * 10) / 10) }
            let idx = evStops.enumerated().min(by: { abs($0.element - controller.evBias) < abs($1.element - controller.evBias) })?.offset ?? 20
            MagneticStopWheel(
                title: String(localized: "Exposure Compensation"),
                items: evStops.map { String(format: "%+.1f EV", $0) },
                selectedIndex: idx,
                isAuto: abs(controller.evBias) < 0.05,
                autoButtonLabel: String(localized: "Reset"),
                accent: accent,
                onSelectIndex: { i in guard evStops.indices.contains(i) else { return }; controller.evBias = evStops[i] },
                onTapAuto: { controller.evBias = 0.0 }
            )

        case .filmLook:
            filmAndDiffusionDrawer
        }
    }

    private func wbQuickChip(_ title: String, k: Float) -> some View {
        let selected = (k == 0 && controller.wbKelvin == 0) || (k > 0 && abs(controller.wbKelvin - k) < 60)
        return Button(action: {
            UISelectionFeedbackGenerator().selectionChanged()
            controller.wbKelvin = k
        }) {
            Text(title)
                .font(.system(size: 10, weight: .bold))
                .foregroundColor(selected ? .black : .white)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .allowsTightening(true)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(selected ? accent : Color.black.opacity(0.68), in: Capsule())
        }
    }

    // MARK: - 风格预设、胶片、相纸、柔光镜、影调微调与胶片边框面板

    private var filmAndDiffusionDrawer: some View {
        let showBorderTab = controller.isImportMode || controller.captureMode == .photo
        let hasActivePreset = controller.activePreset != nil
        let presetsTabSelected = controller.filmDrawerTab == .presets

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                // 左侧独立星标按钮：一键切换个人风格预设（与页签分段栏等高对齐）
                Button(action: {
                    guard controller.filmDrawerTab != .presets else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.filmDrawerTab = .presets
                }) {
                    Image(systemName: (presetsTabSelected || hasActivePreset) ? "star.fill" : "star")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundColor(
                            presetsTabSelected
                                ? .black
                                : (hasActivePreset ? accent : .white.opacity(0.84))
                        )
                        .frame(width: 30, height: 30)
                        .background(
                            presetsTabSelected ? accent : Color.white.opacity(0.10),
                            in: RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .stroke(
                                    !presetsTabSelected && hasActivePreset ? accent.opacity(0.65) : Color.clear,
                                    lineWidth: 0.8
                                )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Presets"))

                drawerSubTabPicker(showBorderTab: showBorderTab)

                if !presetsTabSelected {
                    Button(String(localized: "Reset")) {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.resetCurrentDrawerTab()
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(accent)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                }
            }

            switch controller.filmDrawerTab {
            case .presets:
                LookPresetsTrayView(
                    presetStore: controller.presetStore,
                    activePresetId: controller.activePresetId,
                    accent: accent,
                    onTapSaveCurrent: {
                        UISelectionFeedbackGenerator().selectionChanged()
                        presetNameDraft = controller.presetStore.suggestedName(for: controller.params)
                        showSavePresetAlert = true
                    },
                    onSelectPreset: { preset in
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.applyPreset(preset)
                    },
                    onOverwritePreset: { preset in
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.overwritePresetWithCurrentLook(preset)
                    },
                    onRenamePreset: { preset in
                        renamePresetDraft = preset.name
                        renamingPreset = preset
                    },
                    onDeletePreset: { preset in
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.deletePreset(preset)
                    }
                )
            case .filmPaper:
                filmPaperTabContent
            case .diffusionGrain:
                diffusionGrainTabContent
            case .tone:
                toneAdjustmentsTabContent
            case .rebate:
                if showBorderTab {
                    filmBorderTabContent
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.84), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
        )
    }

    @ViewBuilder
    private var filmPaperTabContent: some View {
        filmCategorySegmentedBar

        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(SpectralCatalog.films.enumerated()), id: \.element.id) { idx, film in
                        if film.category == controller.selectedCategory {
                            let selected = controller.params.filmIndex == idx
                            Button(action: {
                                UISelectionFeedbackGenerator().selectionChanged()
                                controller.selectFilm(index: idx)
                            }) {
                                HStack(spacing: 4) {
                                    if film.isCinema {
                                        Image(systemName: "movieclapper")
                                            .font(.system(size: 9.5, weight: .bold))
                                    }
                                    Text(film.shortName)
                                        .font(.system(size: 11, weight: .bold))
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                }
                                .foregroundColor(selected ? .black : .white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(selected ? accent : Color.white.opacity(0.12), in: Capsule())
                            }
                            .id(film.id)
                        }
                    }
                }
            }
            .frame(height: 32)
            .onAppear {
                proxy.scrollTo(currentFilm.id, anchor: .center)
            }
            .onChange(of: controller.params.filmIndex) { _, _ in
                withAnimation(.easeOut(duration: 0.18)) {
                    proxy.scrollTo(currentFilm.id, anchor: .center)
                }
            }
        }

        if currentFilm.category.supportsPrintPaper {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text(String(localized: "Print Paper"))
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.55))
                            .padding(.trailing, 2)

                        ForEach(SpectralCatalog.colorStillPapers, id: \.item.id) { entry in
                            paperSelectionChip(index: entry.index, paper: entry.item)
                        }

                        Rectangle()
                            .fill(Color.white.opacity(0.22))
                            .frame(width: 1, height: 14)
                            .padding(.horizontal, 2)

                        ForEach(SpectralCatalog.colorCinePapers, id: \.item.id) { entry in
                            paperSelectionChip(index: entry.index, paper: entry.item)
                        }
                    }
                }
                .frame(height: 30)
                .onAppear {
                    proxy.scrollTo(currentPaper.id, anchor: .center)
                }
                .onChange(of: controller.params.paperIndex) { _, _ in
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(currentPaper.id, anchor: .center)
                    }
                }
            }
        } else if currentFilm.category == .blackAndWhite {
            HStack(spacing: 6) {
                Text(String(localized: "Contrast Grade"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .allowsTightening(true)
                Picker(String(localized: "Contrast Grade"), selection: $controller.params.bwGradeIndex) {
                    ForEach(0..<SpectralCatalog.bwGrades.count, id: \.self) { g in
                        Text(SpectralCatalog.bwGrades[g]).tag(g)
                    }
                }
                .pickerStyle(.segmented)
            }
            .frame(height: 30)
        }
    }

    @ViewBuilder
    private var diffusionGrainTabContent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(DiffusionFilterFamily.allCases, id: \.rawValue) { fam in
                    let sel = controller.params.diffusionFamily == fam
                    Button(action: {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.params.diffusionFamily = fam
                    }) {
                        Text(fam.displayName)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(sel ? .black : .white)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5.5)
                            .background(sel ? accent : Color.white.opacity(0.12), in: Capsule())
                    }
                }
            }
        }
        .frame(height: 32)

        if controller.params.diffusionFamily != .off {
            HStack(spacing: 6) {
                Text(String(localized: "Diffusion Strength"))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.75))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .allowsTightening(true)
                ForEach([(Float(0.125), "1/8"), (Float(0.25), "1/4"), (Float(0.5), "1/2"), (Float(1.0), "1"), (Float(2.0), "2")], id: \.1) { val, lbl in
                    let sel = abs(controller.params.diffusionStrength - val) < 0.05
                    Button(lbl) {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.params.diffusionStrength = val
                    }
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(sel ? .black : .white)
                    .lineLimit(1)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(sel ? accent : Color.white.opacity(0.1), in: Capsule())
                }
                Spacer()
            }
        }

        HStack(spacing: 12) {
            miniSlider(String(localized: "Halation"), value: $controller.params.halationAmount, range: 0...2, fmt: "%.1f")
            miniSlider(String(localized: "Film Grain"), value: $controller.params.grainAmount, range: 0...2, fmt: "%.1f")
        }
    }

    @ViewBuilder
    private var toneAdjustmentsTabContent: some View {
        HStack(spacing: 12) {
            miniSlider(String(localized: "Film Exposure"), value: $controller.params.filmExposureEV, range: -2.5...2.5, fmt: "%+.1f")
            miniSlider(String(localized: "Print Exposure"), value: $controller.params.printExposureEV, range: -1.5...1.5, fmt: "%+.1f")
        }
        if currentFilm.category.supportsColorPrintFilters {
            HStack(spacing: 12) {
                miniSlider(String(localized: "Print Warmth Y"), value: $controller.params.yellowFilterShift, range: -25...25, fmt: "%+.0f")
                miniSlider(String(localized: "Print Tint M"), value: $controller.params.magentaFilterShift, range: -25...25, fmt: "%+.0f")
            }
        }
    }

    private var filmCategorySegmentedBar: some View {
        ProportionalSegmentedLayout(spacing: 2) {
            ForEach(FilmCategory.allCases, id: \.rawValue) { cat in
                let selected = controller.selectedCategory == cat
                Button(action: {
                    guard controller.selectedCategory != cat else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.selectedCategory = cat
                    if currentFilm.category != cat,
                       let firstIdx = SpectralCatalog.films.firstIndex(where: { $0.category == cat }) {
                        controller.selectFilm(index: firstIdx)
                    }
                }) {
                    HStack(spacing: 3) {
                        if cat.isCinema {
                            Image(systemName: "movieclapper")
                                .font(.system(size: 8.5, weight: .bold))
                        }
                        Text(cat.displayName)
                            .font(.system(size: 10.5, weight: selected ? .bold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .allowsTightening(true)
                    }
                    .foregroundColor(selected ? .white : .white.opacity(0.66))
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: 26)
                    .background(
                        selected ? Color.white.opacity(0.22) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
    }

    private func paperSelectionChip(index: Int, paper: PrintMediumItem) -> some View {
        let selected = controller.params.paperIndex == index
        return Button(action: {
            UISelectionFeedbackGenerator().selectionChanged()
            controller.params.paperIndex = index
        }) {
            HStack(spacing: 3.5) {
                if paper.isCine {
                    Image(systemName: "movieclapper")
                        .font(.system(size: 8.5, weight: .bold))
                }
                Text(paper.shortName)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundColor(selected ? accent : .white.opacity(0.8))
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(selected ? accent.opacity(0.18) : Color.white.opacity(0.08), in: Capsule())
            .overlay(
                Capsule()
                    .stroke(selected ? accent.opacity(0.6) : Color.clear, lineWidth: 0.7)
            )
        }
        .id(paper.id)
    }

    private func drawerSubTabPicker(showBorderTab: Bool) -> some View {
        let items: [(FilmDrawerTab, String)] = showBorderTab
            ? [
                (.filmPaper, String(localized: "Film & Print Paper")),
                (.diffusionGrain, String(localized: "Diffusion & Grain")),
                (.tone, String(localized: "Tone Adjustments")),
                (.rebate, String(localized: "Film Rebate"))
            ]
            : [
                (.filmPaper, String(localized: "Film & Print Paper")),
                (.diffusionGrain, String(localized: "Diffusion & Grain")),
                (.tone, String(localized: "Tone Adjustments"))
            ]
        return ProportionalSegmentedLayout(spacing: 2) {
            ForEach(items, id: \.0.rawValue) { tab, title in
                let selected = controller.filmDrawerTab == tab
                Button(action: {
                    guard controller.filmDrawerTab != tab else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    controller.filmDrawerTab = tab
                }) {
                    Text(title)
                        .font(.system(size: 10.8, weight: selected ? .semibold : .medium))
                        .foregroundColor(selected ? .white : .white.opacity(0.66))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .allowsTightening(true)
                        .padding(.horizontal, 5)
                        .frame(maxWidth: .infinity)
                        .frame(height: 26)
                        .background(
                            selected ? Color.white.opacity(0.22) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 8.5, style: .continuous))
    }

    private var filmBorderTabContent: some View {
        let activeStyle = controller.activePhotoRebateStyle
        let activeOrientation = controller.filmRebateOrientation
        let resolvedImprint = controller.resolvedRebateImprint(for: currentFilm)
        let frameStr = String(format: "%02d", controller.previewRebateFrameNumber)

        return VStack(spacing: 8) {
            // 第一层：三张等宽图形化边框卡片（无边框 / 135 齿孔 / 120 片基），眯眼即可区分物理形态
            HStack(spacing: 8) {
                ForEach(FilmRebateStyle.allCases) { style in
                    let selected = activeStyle == style
                    let isLocked = style.requiresProPurchase && !purchaseManager.isProUnlocked
                    Button(action: {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.selectFilmRebateStyle(style)
                    }) {
                        ZStack(alignment: .topTrailing) {
                            VStack(spacing: 5) {
                                FilmRebateStyleThumbnailView(
                                    style: style,
                                    orientation: activeOrientation,
                                    isSelected: selected,
                                    accent: accent
                                )

                                Text(style.title)
                                    .font(.system(size: 10.5, weight: selected ? .bold : .semibold))
                                    .foregroundColor(selected ? accent : .white.opacity(0.84))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .allowsTightening(true)
                            }
                            .padding(.vertical, 7)
                            .padding(.horizontal, 6)
                            .frame(maxWidth: .infinity)

                            if isLocked {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundColor(.white.opacity(0.62))
                                    .padding(6)
                            }
                        }
                        .background(
                            selected ? accent.opacity(0.16) : Color.white.opacity(0.07),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(selected ? accent.opacity(0.75) : Color.white.opacity(0.10), lineWidth: selected ? 1.1 : 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // 第二层（渐进式披露：仅在启用 135 / 120 边框时出现）：左侧横向/纵向走片切换 + 右侧边字与张数刻印入口
            if activeStyle != .none {
                HStack(spacing: 8) {
                    HStack(spacing: 2) {
                        ForEach(FilmRebateOrientation.allCases) { orient in
                            let isSel = activeOrientation == orient
                            Button(action: {
                                guard activeOrientation != orient else { return }
                                UISelectionFeedbackGenerator().selectionChanged()
                                controller.filmRebateOrientation = orient
                            }) {
                                HStack(spacing: 4.5) {
                                    rebateOrientationMiniIcon(orient, color: isSel ? .black : .white.opacity(0.78))
                                    Text(orient.title)
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundColor(isSel ? .black : .white.opacity(0.82))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 28)
                                .background(isSel ? accent : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.white.opacity(0.09), in: Capsule())

                    Button(action: {
                        UISelectionFeedbackGenerator().selectionChanged()
                        controller.showRebateImprintSheet = true
                    }) {
                        HStack(spacing: 6) {
                            Text("\(resolvedImprint) · \(frameStr)")
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundColor(accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.72)
                                .allowsTightening(true)

                            Spacer(minLength: 2)

                            Image(systemName: "pencil")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white.opacity(0.72))
                        }
                        .padding(.horizontal, 11)
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(0.16), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private func rebateOrientationMiniIcon(_ orientation: FilmRebateOrientation, color: Color) -> some View {
        if orientation == .horizontal {
            VStack(spacing: 3.5) {
                Capsule().fill(color).frame(width: 11, height: 1.8)
                Capsule().fill(color).frame(width: 11, height: 1.8)
            }
            .frame(width: 12, height: 10)
        } else {
            HStack(spacing: 4.5) {
                Capsule().fill(color).frame(width: 1.8, height: 9.5)
                Capsule().fill(color).frame(width: 1.8, height: 9.5)
            }
            .frame(width: 12, height: 10)
        }
    }

    private func miniSlider(_ title: String, value: Binding<Float>, range: ClosedRange<Float>, fmt: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.white.opacity(0.8))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .allowsTightening(true)
                Spacer()
                Text(String(format: fmt, value.wrappedValue))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(accent)
                    .lineLimit(1)
            }
            Slider(value: value, in: range).tint(accent)
        }
    }

    private func toastBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(.black)
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.85)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

private struct FocusReticleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRoundedRect(in: rect, cornerSize: CGSize(width: 4, height: 4))
        let tick: CGFloat = 6.0
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.minY + tick))
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - tick))
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.minX + tick, y: rect.midY))
        p.move(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX - tick, y: rect.midY))
        return p
    }
}


private struct LookPresetsTrayView: View {
    @ObservedObject var presetStore: LookPresetStore
    let activePresetId: UUID?
    let accent: Color
    let onTapSaveCurrent: () -> Void
    let onSelectPreset: (FilmLookPreset) -> Void
    let onOverwritePreset: (FilmLookPreset) -> Void
    let onRenamePreset: (FilmLookPreset) -> Void
    let onDeletePreset: (FilmLookPreset) -> Void

    var body: some View {
        if presetStore.presets.isEmpty {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(String(localized: "No Saved Presets"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                    Text(String(localized: "Save your current film, paper, and adjustments for quick switching."))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.white.opacity(0.62))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button(action: onTapSaveCurrent) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                        Text(String(localized: "Save Preset"))
                            .font(.system(size: 11, weight: .bold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .foregroundColor(.black)
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                    .background(accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 2)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    Button(action: onTapSaveCurrent) {
                        VStack(spacing: 3) {
                            Image(systemName: "plus")
                                .font(.system(size: 13, weight: .bold))
                            Text(String(localized: "Save"))
                                .font(.system(size: 10, weight: .bold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .foregroundColor(accent)
                        .padding(.horizontal, 12)
                        .frame(minWidth: 62, minHeight: 50, maxHeight: 50)
                        .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(accent.opacity(0.60), style: StrokeStyle(lineWidth: 1.0, dash: [4, 3]))
                        )
                    }
                    .buttonStyle(.plain)

                    ForEach(presetStore.presets) { preset in
                        let selected = activePresetId == preset.id
                        Button(action: {
                            onSelectPreset(preset)
                        }) {
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 4) {
                                    if preset.isCinema {
                                        Image(systemName: "movieclapper")
                                            .font(.system(size: 9, weight: .bold))
                                    }
                                    Text(preset.name)
                                        .font(.system(size: 11.5, weight: .bold))
                                        .lineLimit(1)
                                }
                                .foregroundColor(selected ? .black : .white)

                                HStack(spacing: 4) {
                                    Text(preset.look.compactSummary)
                                        .font(.system(size: 9.5, weight: .medium))
                                        .lineLimit(1)
                                    if preset.look.hasToneOrOpticsTweaks {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.system(size: 8.5, weight: .semibold))
                                    }
                                }
                                .foregroundColor(selected ? .black.opacity(0.72) : .white.opacity(0.64))
                            }
                            .padding(.horizontal, 11)
                            .frame(minWidth: 108, minHeight: 50, maxHeight: 50, alignment: .leading)
                            .frame(maxWidth: 210, alignment: .leading)
                            .background(
                                selected ? accent : Color.white.opacity(0.10),
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Color.clear : Color.white.opacity(0.12), lineWidth: 0.6)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                onOverwritePreset(preset)
                            } label: {
                                Label(String(localized: "Update with Current Look"), systemImage: "arrow.triangle.2.circlepath")
                            }
                            Button {
                                onRenamePreset(preset)
                            } label: {
                                Label(String(localized: "Rename"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                onDeletePreset(preset)
                            } label: {
                                Label(String(localized: "Delete"), systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .frame(height: 54)
        }
    }
}

/// 按每个分段内容的自然宽度均分剩余留白，避免短文案浪费空间、长文案被截断
private struct ProportionalSegmentedLayout: Layout {
    var spacing: CGFloat = 2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 26
        let idealTotal = subviews.map { $0.sizeThatFits(.unspecified).width }.reduce(0, +)
            + spacing * CGFloat(max(subviews.count - 1, 0))
        let width = proposal.width ?? idealTotal
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        let totalSpacing = spacing * CGFloat(max(subviews.count - 1, 0))
        let availW = max(bounds.width - totalSpacing, 1)
        let idealWidths = subviews.map { max($0.sizeThatFits(.unspecified).width, 24) }
        let sumIdeal = idealWidths.reduce(0, +)

        let widths: [CGFloat]
        if sumIdeal <= availW {
            let extraPerItem = (availW - sumIdeal) / CGFloat(subviews.count)
            widths = idealWidths.map { $0 + extraPerItem }
        } else {
            let scale = availW / max(sumIdeal, 1)
            widths = idealWidths.map { $0 * scale }
        }

        var x = bounds.minX
        for (idx, subview) in subviews.enumerated() {
            let w = widths[idx]
            subview.place(
                at: CGPoint(x: x, y: bounds.midY),
                anchor: .leading,
                proposal: ProposedViewSize(width: w, height: bounds.height)
            )
            x += w + spacing
        }
    }
}

private extension FilmCategory {
    var displayName: String {
        switch self {
        case .colorNegative: return String(localized: "Color Negative")
        case .cinemaNegative: return String(localized: "Cinema Negative")
        case .slidePositive: return String(localized: "Color Slide")
        case .blackAndWhite: return String(localized: "Black & White Negative")
        }
    }
}
