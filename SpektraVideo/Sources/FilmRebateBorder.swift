import SwiftUI
import UIKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - 胶片片基边框样式、走片方向与胶卷边字刻印表（对齐 Negative 120 / 135 胶片片基规范）

enum FilmRebateStyle: String, CaseIterable, Identifiable, Equatable {
    case none = "none"
    case film135 = "135"
    case film120 = "120"

    var id: String { rawValue }

    var requiresProPurchase: Bool {
        self != .none
    }

    var title: String {
        switch self {
        case .none:    return String(localized: "Borderless")
        case .film135: return String(localized: "135 Sprockets")
        case .film120: return String(localized: "120 Film")
        }
    }

    var shortTag: String {
        switch self {
        case .none:    return String(localized: "Full")
        case .film135: return "135"
        case .film120: return "120"
        }
    }

    /// 齿孔/边字所在主片基边带占画面短边的比例（在 ~310pt 预览短边下对应 135 的 28pt 与 120 的 18pt）
    var longEdgeBandRatio: CGFloat {
        switch self {
        case .none:    return 0.0
        case .film135: return 0.090
        case .film120: return 0.058
        }
    }

    /// 另一侧片门间距窄黑边占画面短边的比例（在 ~310pt 预览短边下对应 5pt）
    var shortEdgeGateRatio: CGFloat {
        switch self {
        case .none:    return 0.0
        case .film135, .film120: return 0.016
        }
    }

    var referenceBandPoints: CGFloat {
        switch self {
        case .none:    return 1.0
        case .film135: return 28.0
        case .film120: return 18.0
        }
    }
}

/// 齿孔与边字刻印排布方向（默认横向：齿孔与边字位于上下两侧）
enum FilmRebateOrientation: String, CaseIterable, Identifiable, Equatable {
    case horizontal = "horizontal"
    case vertical = "vertical"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: return String(localized: "Horizontal")
        case .vertical:   return String(localized: "Vertical")
        }
    }
}

enum FilmRebateCatalog {
    static func defaultEdgeImprint(for film: FilmStockItem) -> String {
        switch film.id {
        case "kodak_portra_160":            return "KODAK PORTRA 160"
        case "kodak_portra_400":            return "KODAK PORTRA 400"
        case "kodak_portra_800",
             "kodak_portra_800_push1",
             "kodak_portra_800_push2":      return "KODAK PORTRA 800"
        case "kodak_gold_200":              return "KODAK GOLD 200"
        case "kodak_ultramax_400":          return "KODAK ULTRAMAX 400"
        case "kodak_ektar_100":             return "KODAK EKTAR 100"
        case "kodak_verita_200d":           return "KODAK VERITA 200D"
        case "fujifilm_pro_400h":           return "FUJIFILM PRO 400H"
        case "fujifilm_c200":               return "FUJICOLOR C200"
        case "fujifilm_xtra_400":           return "FUJIFILM 400"
        case "cinestill_800t":              return "CINESTILL 800T"
        case "kodak_vision3_500t":          return "EASTMAN 5219 500T"
        case "kodak_vision3_250d":          return "EASTMAN 5207 250D"
        case "kodak_vision3_200t":          return "EASTMAN 5213 200T"
        case "kodak_vision3_50d":           return "EASTMAN 5203 50D"
        case "fujifilm_velvia_100":         return "FUJICHROME RVP 100"
        case "fujifilm_provia_100f":        return "FUJICHROME RDP III"
        case "kodak_ektachrome_100":        return "KODAK E100"
        case "kodak_kodachrome_64":         return "KODACHROME 64"
        case "kodak_tri_x_400":             return "KODAK 400TX"
        case "ilford_hp5_plus_400":         return "ILFORD HP5 PLUS"
        case "kodak_tmax_100":              return "KODAK 100TMX"
        case "fujifilm_neopan_acros_100_ii": return "FUJI ACROS 100 II"
        default:                            return film.shortName.uppercased()
        }
    }

    static let classicPresets: [String] = [
        "KODAK PORTRA 400",
        "KODAK PORTRA 160",
        "KODAK GOLD 200",
        "FUJIFILM PRO 400H",
        "CINESTILL 800T",
        "ILFORD HP5 PLUS"
    ]
}

// MARK: - 预览与导出共用的片基几何布局

struct FilmRebateStageLayout: Equatable {
    let stripRect: CGRect
    let photoRect: CGRect
    let rebateH: CGFloat
    let rebateV: CGFloat
    let isHorizontalStrip: Bool

    static func compute(
        containerSize: CGSize,
        photoAspect: CGFloat,
        style: FilmRebateStyle,
        orientation: FilmRebateOrientation,
        topSafeInset: CGFloat,
        bottomSafeInset: CGFloat,
        leadingSafeInset: CGFloat,
        trailingSafeInset: CGFloat
    ) -> FilmRebateStageLayout {
        let cw = max(containerSize.width, 1.0)
        let ch = max(containerSize.height, 1.0)
        let aspect = max(photoAspect, 0.05)
        let isHorizontalStrip = (orientation == .horizontal)

        guard style != .none else {
            let containerAspect = cw / ch
            let fitted: CGSize
            if containerAspect > aspect {
                fitted = CGSize(width: ch * aspect, height: ch)
            } else {
                fitted = CGSize(width: cw, height: cw / aspect)
            }
            let rect = CGRect(
                x: (cw - fitted.width) * 0.5,
                y: (ch - fitted.height) * 0.5,
                width: fitted.width,
                height: fitted.height
            )
            return FilmRebateStageLayout(
                stripRect: rect,
                photoRect: rect,
                rebateH: 0,
                rebateV: 0,
                isHorizontalStrip: isHorizontalStrip
            )
        }

        let availW = max(cw - leadingSafeInset - trailingSafeInset, 40.0)
        let availH = max(ch - topSafeInset - bottomSafeInset, 40.0)

        // 若以 photoW 为基准：photoH = photoW / aspect，shortSide = min(photoW, photoH)
        let shortPerUnitW: CGFloat = aspect >= 1.0 ? (1.0 / aspect) : 1.0
        let rebHPerUnitW: CGFloat = (isHorizontalStrip ? style.shortEdgeGateRatio : style.longEdgeBandRatio) * shortPerUnitW
        let rebVPerUnitW: CGFloat = (isHorizontalStrip ? style.longEdgeBandRatio : style.shortEdgeGateRatio) * shortPerUnitW

        let stripWPerUnitW: CGFloat = 1.0 + 2.0 * rebHPerUnitW
        let stripHPerUnitW: CGFloat = (1.0 / aspect) + 2.0 * rebVPerUnitW

        let photoW = min(availW / stripWPerUnitW, availH / stripHPerUnitW)
        let photoH = photoW / aspect
        let rebateH = photoW * rebHPerUnitW
        let rebateV = photoW * rebVPerUnitW
        let stripW = photoW + 2.0 * rebateH
        let stripH = photoH + 2.0 * rebateV

        let minCenterX = leadingSafeInset + stripW * 0.5
        let maxCenterX = cw - trailingSafeInset - stripW * 0.5
        let workspaceCenterX = leadingSafeInset + availW * 0.5
        let centerX: CGFloat
        if minCenterX <= maxCenterX {
            // 对称安全区时位于正中；横屏右侧有快门栏时在可视工作区内居中对齐顶部信息栏
            centerX = min(max(workspaceCenterX, minCenterX), maxCenterX)
        } else {
            centerX = workspaceCenterX
        }

        let minCenterY = topSafeInset + stripH * 0.5
        let maxCenterY = ch - bottomSafeInset - stripH * 0.5
        let workspaceCenterY = topSafeInset + availH * 0.5
        let centerY: CGFloat
        if minCenterY <= maxCenterY {
            let preferredY = abs(topSafeInset - bottomSafeInset) < 8.0 ? (ch * 0.5) : workspaceCenterY
            centerY = min(max(preferredY, minCenterY), maxCenterY)
        } else {
            centerY = workspaceCenterY
        }

        let stripRect = CGRect(
            x: centerX - stripW * 0.5,
            y: centerY - stripH * 0.5,
            width: stripW,
            height: stripH
        )
        let photoRect = CGRect(
            x: centerX - photoW * 0.5,
            y: centerY - photoH * 0.5,
            width: photoW,
            height: photoH
        )
        return FilmRebateStageLayout(
            stripRect: stripRect,
            photoRect: photoRect,
            rebateH: rebateH,
            rebateV: rebateV,
            isHorizontalStrip: isHorizontalStrip
        )
    }
}

// MARK: - 矢量片基绘制器（同时供 SwiftUI 实时取景与 CoreGraphics / CoreImage 高清照片导出调用）

enum FilmRebateVectorPainter {
    static let filmBaseUIColor = UIColor(red: 9.0 / 255.0, green: 9.0 / 255.0, blue: 11.0 / 255.0, alpha: 1.0)
    static let colorAmberInkUIColor = UIColor(red: 0.94, green: 0.60, blue: 0.22, alpha: 1.0)
    static let monochromeSilverInkUIColor = UIColor(red: 0.88, green: 0.87, blue: 0.84, alpha: 1.0)
    static let sprocketLightUIColor = UIColor(red: 0.93, green: 0.94, blue: 0.96, alpha: 0.92)

    private static let dxBits: [Int] = [1, 0, 1, 1, 0, 1, 0, 0, 1, 1, 1, 0, 1, 0, 1, 1, 0, 0, 1, 0, 1, 1, 0, 1]

    static func inkUIColor(isMonochrome: Bool) -> UIColor {
        isMonochrome ? monochromeSilverInkUIColor : colorAmberInkUIColor
    }

    /// 绘制横向走片顶部片基条：胶片型号在上（坐标系：宽 stripW，高 bandThickness，原点在左上角）
    static func drawHorizontalTopBand(
        in ctx: CGContext,
        stripW: CGFloat,
        bandThickness: CGFloat,
        style: FilmRebateStyle,
        filmName: String,
        frameNumber: Int,
        isMonochrome: Bool,
        isNarrowEdge: Bool
    ) {
        let u = bandThickness / style.referenceBandPoints
        let ink = inkUIColor(isMonochrome: isMonochrome)
        let frameNumClamped = max(1, frameNumber)
        let frameText = String(format: "%02d", frameNumClamped)

        ctx.setFillColor(filmBaseUIColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: stripW, height: bandThickness))

        if style == .film120 {
            let cy = bandThickness * 0.5
            if isNarrowEdge {
                // 窄边仅印一次胶片型号 + 张数，留足呼吸感
                drawCenteredText(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: stripW * 0.36, y: cy),
                    fontSize: 8.5 * u,
                    maxSpan: stripW * 0.56,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
                drawCenteredText(
                    frameText,
                    in: ctx,
                    center: CGPoint(x: stripW * 0.80, y: cy),
                    fontSize: 9.0 * u,
                    color: ink.withAlphaComponent(0.95),
                    tracking: 0.3 * u
                )
            } else {
                // 宽边对齐真实 120 胶卷：左右各一段型号，中间偏右为乳剂/张数号
                drawCenteredText(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: stripW * 0.23, y: cy),
                    fontSize: 8.5 * u,
                    maxSpan: stripW * 0.34,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
                drawCenteredText(
                    frameText,
                    in: ctx,
                    center: CGPoint(x: stripW * 0.54, y: cy),
                    fontSize: 9.0 * u,
                    color: ink.withAlphaComponent(0.95),
                    tracking: 0.3 * u
                )
                drawCenteredText(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: stripW * 0.81, y: cy),
                    fontSize: 8.5 * u,
                    maxSpan: stripW * 0.32,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
            }
        } else if style == .film135 {
            drawHorizontalSprockets(in: ctx, stripW: stripW, yOrigin: 12.5 * u, u: u)

            // 顶部左侧走片方向楔形箭头 ▶（与从左到右的型号文字同向）
            let arrowY = 6.2 * u
            let arrowX = stripW * 0.13
            ctx.setFillColor(ink.withAlphaComponent(0.92).cgColor)
            let arrow = CGMutablePath()
            arrow.move(to: CGPoint(x: arrowX + 4.8 * u, y: arrowY))
            arrow.addLine(to: CGPoint(x: arrowX - 4.2 * u, y: arrowY - 2.3 * u))
            arrow.addLine(to: CGPoint(x: arrowX - 4.2 * u, y: arrowY + 2.3 * u))
            arrow.closeSubpath()
            ctx.addPath(arrow)
            ctx.fillPath()

            // 顶部边字：帧号 + 胶片型号（单次展示）
            let topLabel = "\(frameText)   \(filmName)"
            drawCenteredText(
                topLabel,
                in: ctx,
                center: CGPoint(x: stripW * 0.55, y: 6.2 * u),
                fontSize: 8.5 * u,
                maxSpan: stripW * 0.70,
                color: ink.withAlphaComponent(0.94),
                tracking: 0.75 * u
            )
        }
    }

    /// 绘制横向走片底部片基条：导片三角符号 / DXN 条码在下（坐标系：宽 stripW，高 bandThickness，原点在条带自身左上角）
    static func drawHorizontalBottomBand(
        in ctx: CGContext,
        stripW: CGFloat,
        bandThickness: CGFloat,
        style: FilmRebateStyle,
        filmName: String,
        frameNumber: Int,
        isMonochrome: Bool
    ) {
        let u = bandThickness / style.referenceBandPoints
        let ink = inkUIColor(isMonochrome: isMonochrome)
        let frameNumClamped = max(1, frameNumber)
        let frameText = String(format: "%02d", frameNumClamped)
        let frameHalfText = "\(frameNumClamped)A"

        ctx.setFillColor(filmBaseUIColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: stripW, height: bandThickness))

        if style == .film120 {
            let cy = bandThickness * 0.5
            ctx.setFillColor(ink.withAlphaComponent(0.92).cgColor)
            // 底部修长向右楔形箭头：▶ 1          ▶（尖端向右指向帧号，与纵向 ▼ 2 完全对应）
            for tx in [stripW * 0.24, stripW * 0.66] {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: tx + 5.2 * u, y: cy))
                path.addLine(to: CGPoint(x: tx - 5.2 * u, y: cy - 2.3 * u))
                path.addLine(to: CGPoint(x: tx - 5.2 * u, y: cy + 2.3 * u))
                path.closeSubpath()
                ctx.addPath(path)
                ctx.fillPath()
            }
            drawCenteredText(
                "\(frameNumClamped)",
                in: ctx,
                center: CGPoint(x: stripW * 0.24 + 13.5 * u, y: cy),
                fontSize: 8.8 * u,
                color: ink.withAlphaComponent(0.92),
                tracking: 0
            )
        } else if style == .film135 {
            let holeH = 11.5 * u
            let botHoleY = bandThickness - 12.5 * u - holeH
            drawHorizontalSprockets(in: ctx, stripW: stripW, yOrigin: botHoleY, u: u)

            // 底部 35mm DXN 双轨光码
            let dxBaseY = bandThickness - 4.2 * u
            let dxTopY = bandThickness - 8.6 * u
            let segW = 5.5 * u
            let segGap = 3.5 * u
            var cx = 12.0 * u
            var bi = 0
            while cx + segW < stripW - 12.0 * u {
                let norm = cx / max(stripW, 1.0)
                let inNum1 = (norm > 0.22 && norm < 0.34)
                let inNum2 = (norm > 0.68 && norm < 0.80)
                if !inNum1 && !inNum2 {
                    ctx.setFillColor(ink.withAlphaComponent(0.82).cgColor)
                    ctx.fill(CGRect(x: cx, y: dxBaseY, width: segW, height: 1.8 * u))
                    if dxBits[bi % dxBits.count] == 1 {
                        ctx.setFillColor(ink.withAlphaComponent(0.88).cgColor)
                        ctx.fill(CGRect(x: cx, y: dxTopY, width: segW, height: 3.4 * u))
                    }
                }
                cx += segW + segGap
                bi += 1
            }

            let numY = bandThickness - 6.2 * u
            drawCenteredText(
                frameText,
                in: ctx,
                center: CGPoint(x: stripW * 0.28, y: numY),
                fontSize: 8.5 * u,
                color: ink.withAlphaComponent(0.94),
                tracking: 0
            )
            drawCenteredText(
                frameHalfText,
                in: ctx,
                center: CGPoint(x: stripW * 0.74, y: numY),
                fontSize: 8.5 * u,
                color: ink.withAlphaComponent(0.94),
                tracking: 0
            )
        }
    }

    /// 绘制纵向走片左侧片基条：导片三角符号 / DXN 条码在左（坐标系：宽 bandThickness，高 stripH，原点在左上角）
    static func drawVerticalLeftBand(
        in ctx: CGContext,
        bandThickness: CGFloat,
        stripH: CGFloat,
        style: FilmRebateStyle,
        filmName: String,
        frameNumber: Int,
        isMonochrome: Bool
    ) {
        let u = bandThickness / style.referenceBandPoints
        let ink = inkUIColor(isMonochrome: isMonochrome)
        let frameNumClamped = max(1, frameNumber)
        let frameText = String(format: "%02d", frameNumClamped)
        let frameHalfText = "\(frameNumClamped)A"

        ctx.setFillColor(filmBaseUIColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: bandThickness, height: stripH))

        if style == .film120 {
            let cx = bandThickness * 0.5
            ctx.setFillColor(ink.withAlphaComponent(0.92).cgColor)
            for ty in [stripH * 0.24, stripH * 0.66] {
                let path = CGMutablePath()
                path.move(to: CGPoint(x: cx, y: ty + 5.2 * u))
                path.addLine(to: CGPoint(x: cx - 2.3 * u, y: ty - 5.2 * u))
                path.addLine(to: CGPoint(x: cx + 2.3 * u, y: ty - 5.2 * u))
                path.closeSubpath()
                ctx.addPath(path)
                ctx.fillPath()
            }
            drawRotatedText90(
                "\(frameNumClamped)",
                in: ctx,
                center: CGPoint(x: cx, y: stripH * 0.24 + 13.5 * u),
                fontSize: 8.8 * u,
                color: ink.withAlphaComponent(0.92),
                tracking: 0
            )
        } else if style == .film135 {
            drawVerticalSprockets(in: ctx, stripH: stripH, xOrigin: 12.5 * u, u: u)

            // 左侧 35mm DXN 双轨光码
            let dxOuterX = 2.6 * u
            let dxInnerX = 5.4 * u
            let segH = 5.5 * u
            let segGap = 3.5 * u
            var cy = 12.0 * u
            var bi = 0
            while cy + segH < stripH - 12.0 * u {
                let norm = cy / max(stripH, 1.0)
                let inNum1 = (norm > 0.22 && norm < 0.34)
                let inNum2 = (norm > 0.68 && norm < 0.80)
                if !inNum1 && !inNum2 {
                    ctx.setFillColor(ink.withAlphaComponent(0.82).cgColor)
                    ctx.fill(CGRect(x: dxOuterX, y: cy, width: 1.8 * u, height: segH))
                    if dxBits[bi % dxBits.count] == 1 {
                        ctx.setFillColor(ink.withAlphaComponent(0.88).cgColor)
                        ctx.fill(CGRect(x: dxInnerX, y: cy, width: 3.4 * u, height: segH))
                    }
                }
                cy += segH + segGap
                bi += 1
            }

            let numX = 6.2 * u
            drawRotatedText90(
                frameText,
                in: ctx,
                center: CGPoint(x: numX, y: stripH * 0.28),
                fontSize: 8.5 * u,
                color: ink.withAlphaComponent(0.94),
                tracking: 0
            )
            drawRotatedText90(
                frameHalfText,
                in: ctx,
                center: CGPoint(x: numX, y: stripH * 0.74),
                fontSize: 8.5 * u,
                color: ink.withAlphaComponent(0.94),
                tracking: 0
            )
        }
    }

    /// 绘制纵向走片右侧片基条：胶片型号在右（坐标系：宽 bandThickness，高 stripH，原点在条带自身左上角）
    static func drawVerticalRightBand(
        in ctx: CGContext,
        bandThickness: CGFloat,
        stripH: CGFloat,
        style: FilmRebateStyle,
        filmName: String,
        frameNumber: Int,
        isMonochrome: Bool,
        isNarrowEdge: Bool
    ) {
        let u = bandThickness / style.referenceBandPoints
        let ink = inkUIColor(isMonochrome: isMonochrome)
        let frameNumClamped = max(1, frameNumber)
        let frameText = String(format: "%02d", frameNumClamped)

        ctx.setFillColor(filmBaseUIColor.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: bandThickness, height: stripH))

        if style == .film120 {
            let cx = bandThickness * 0.5
            if isNarrowEdge {
                // 窄边仅印一次胶片型号 + 张数
                drawRotatedText90(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: cx, y: stripH * 0.36),
                    fontSize: 8.5 * u,
                    maxSpan: stripH * 0.56,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
                drawRotatedText90(
                    frameText,
                    in: ctx,
                    center: CGPoint(x: cx, y: stripH * 0.80),
                    fontSize: 9.0 * u,
                    color: ink.withAlphaComponent(0.95),
                    tracking: 0.3 * u
                )
            } else {
                // 宽边对齐真实 120 胶卷：上下各一段型号，中间偏下为张数号
                drawRotatedText90(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: cx, y: stripH * 0.23),
                    fontSize: 8.5 * u,
                    maxSpan: stripH * 0.34,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
                drawRotatedText90(
                    frameText,
                    in: ctx,
                    center: CGPoint(x: cx, y: stripH * 0.54),
                    fontSize: 9.0 * u,
                    color: ink.withAlphaComponent(0.95),
                    tracking: 0.3 * u
                )
                drawRotatedText90(
                    filmName,
                    in: ctx,
                    center: CGPoint(x: cx, y: stripH * 0.81),
                    fontSize: 8.5 * u,
                    maxSpan: stripH * 0.32,
                    color: ink.withAlphaComponent(0.92),
                    tracking: 0.85 * u
                )
            }
        } else if style == .film135 {
            let holeW = 11.5 * u
            let rightHoleX = bandThickness - 12.5 * u - holeW
            drawVerticalSprockets(in: ctx, stripH: stripH, xOrigin: rightHoleX, u: u)

            // 右侧边字顶部方向楔形箭头 ▼
            let arrowX = bandThickness - 6.2 * u
            let arrowY = stripH * 0.13
            ctx.setFillColor(ink.withAlphaComponent(0.92).cgColor)
            let arrow = CGMutablePath()
            arrow.move(to: CGPoint(x: arrowX, y: arrowY + 4.8 * u))
            arrow.addLine(to: CGPoint(x: arrowX - 2.3 * u, y: arrowY - 4.2 * u))
            arrow.addLine(to: CGPoint(x: arrowX + 2.3 * u, y: arrowY - 4.2 * u))
            arrow.closeSubpath()
            ctx.addPath(arrow)
            ctx.fillPath()

            let rightLabel = "\(frameText)   \(filmName)"
            drawRotatedText90(
                rightLabel,
                in: ctx,
                center: CGPoint(x: bandThickness - 6.2 * u, y: stripH * 0.55),
                fontSize: 8.5 * u,
                maxSpan: stripH * 0.70,
                color: ink.withAlphaComponent(0.94),
                tracking: 0.75 * u
            )
        }
    }

    private static func drawHorizontalSprockets(in ctx: CGContext, stripW: CGFloat, yOrigin: CGFloat, u: CGFloat) {
        let holeCount = max(5, min(12, Int((stripW / max(52.0 * u, 1.0)).rounded())))
        let pitch = stripW / CGFloat(holeCount)
        let holeW = min(13.0 * u, pitch * 0.44)
        let holeH = 11.5 * u
        let cornerR = 2.5 * u
        ctx.setFillColor(sprocketLightUIColor.cgColor)
        for i in 0..<holeCount {
            let hx = (CGFloat(i) + 0.5) * pitch - holeW * 0.5
            let rect = CGRect(x: hx, y: yOrigin, width: holeW, height: holeH)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerR)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }
    }

    private static func drawVerticalSprockets(in ctx: CGContext, stripH: CGFloat, xOrigin: CGFloat, u: CGFloat) {
        let holeCount = max(5, min(12, Int((stripH / max(52.0 * u, 1.0)).rounded())))
        let pitch = stripH / CGFloat(holeCount)
        let holeH = min(13.0 * u, pitch * 0.44)
        let holeW = 11.5 * u
        let cornerR = 2.5 * u
        ctx.setFillColor(sprocketLightUIColor.cgColor)
        for i in 0..<holeCount {
            let hy = (CGFloat(i) + 0.5) * pitch - holeH * 0.5
            let rect = CGRect(x: xOrigin, y: hy, width: holeW, height: holeH)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: cornerR)
            ctx.addPath(path.cgPath)
            ctx.fillPath()
        }
    }

    private static func drawCenteredText(
        _ string: String,
        in ctx: CGContext,
        center: CGPoint,
        fontSize: CGFloat,
        maxSpan: CGFloat? = nil,
        color: UIColor,
        tracking: CGFloat
    ) {
        var ns = attributedEdgeString(string, fontSize: fontSize, color: color, tracking: tracking)
        var size = ns.size()
        if let maxSpan, maxSpan > 4.0, size.width > maxSpan {
            let ratio = maxSpan / size.width
            ns = attributedEdgeString(string, fontSize: fontSize * ratio, color: color, tracking: tracking * ratio)
            size = ns.size()
        }
        UIGraphicsPushContext(ctx)
        ns.draw(at: CGPoint(x: center.x - size.width * 0.5, y: center.y - size.height * 0.5))
        UIGraphicsPopContext()
    }

    private static func drawRotatedText90(
        _ string: String,
        in ctx: CGContext,
        center: CGPoint,
        fontSize: CGFloat,
        maxSpan: CGFloat? = nil,
        color: UIColor,
        tracking: CGFloat
    ) {
        var ns = attributedEdgeString(string, fontSize: fontSize, color: color, tracking: tracking)
        var size = ns.size()
        if let maxSpan, maxSpan > 4.0, size.width > maxSpan {
            let ratio = maxSpan / size.width
            ns = attributedEdgeString(string, fontSize: fontSize * ratio, color: color, tracking: tracking * ratio)
            size = ns.size()
        }
        ctx.saveGState()
        ctx.translateBy(x: center.x, y: center.y)
        ctx.rotate(by: .pi * 0.5)
        UIGraphicsPushContext(ctx)
        ns.draw(at: CGPoint(x: -size.width * 0.5, y: -size.height * 0.5))
        UIGraphicsPopContext()
        ctx.restoreGState()
    }

    private static func attributedEdgeString(
        _ string: String,
        fontSize: CGFloat,
        color: UIColor,
        tracking: CGFloat
    ) -> NSAttributedString {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.monospacedSystemFont(ofSize: max(fontSize, 2.0), weight: .bold),
            .foregroundColor: color,
            .kern: tracking
        ]
        return NSAttributedString(string: string, attributes: attrs)
    }
}

// MARK: - 抽屉页签微缩物理边框示意图（眯眼即可分辨满幅 / 135 齿孔 / 120 宽边，并实时联动横纵方向）

struct FilmRebateStyleThumbnailView: View {
    let style: FilmRebateStyle
    let orientation: FilmRebateOrientation
    let isSelected: Bool
    let accent: Color

    var body: some View {
        let strokeColor = isSelected ? accent : Color.white.opacity(0.62)
        let gateFill = isSelected ? accent.opacity(0.24) : Color.white.opacity(0.14)
        let holeColor = isSelected ? accent : Color.white.opacity(0.85)
        let isHoriz = (orientation == .horizontal)

        ZStack {
            if style == .none {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(gateFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .stroke(strokeColor, lineWidth: 1.1)
                    )
            } else {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(Color.black.opacity(0.82))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .stroke(strokeColor.opacity(0.85), lineWidth: 1.0)
                    )

                if isHoriz {
                    VStack(spacing: 0) {
                        if style == .film135 {
                            sprocketRow(holeColor: holeColor)
                                .frame(height: 5)
                        } else {
                            HStack(spacing: 4) {
                                Capsule().fill(holeColor.opacity(0.8)).frame(width: 11, height: 1.4)
                                Circle().fill(holeColor.opacity(0.8)).frame(width: 2, height: 2)
                            }
                            .frame(height: 4.5)
                        }

                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(gateFill)
                            .padding(.horizontal, 2.5)

                        if style == .film135 {
                            sprocketRow(holeColor: holeColor)
                                .frame(height: 5)
                        } else {
                            HStack(spacing: 8) {
                                Circle().fill(holeColor.opacity(0.72)).frame(width: 2, height: 2)
                                Circle().fill(holeColor.opacity(0.72)).frame(width: 2, height: 2)
                            }
                            .frame(height: 4.5)
                        }
                    }
                } else {
                    HStack(spacing: 0) {
                        if style == .film135 {
                            sprocketColumn(holeColor: holeColor)
                                .frame(width: 5.5)
                        } else {
                            Spacer().frame(width: 5)
                        }

                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                            .fill(gateFill)
                            .padding(.vertical, 2)

                        if style == .film135 {
                            sprocketColumn(holeColor: holeColor)
                                .frame(width: 5.5)
                        } else {
                            VStack(spacing: 2.5) {
                                Capsule().fill(holeColor.opacity(0.75)).frame(width: 1.4, height: 5)
                                Circle().fill(holeColor.opacity(0.75)).frame(width: 2, height: 2)
                                Capsule().fill(holeColor.opacity(0.75)).frame(width: 1.4, height: 5)
                            }
                            .frame(width: 5)
                        }
                    }
                }
            }
        }
        .frame(width: 36, height: 22)
    }

    private func sprocketRow(holeColor: Color) -> some View {
        HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 0.7)
                    .fill(holeColor)
                    .frame(width: 3.4, height: 2.3)
            }
        }
    }

    private func sprocketColumn(holeColor: Color) -> some View {
        VStack(spacing: 2.2) {
            ForEach(0..<4, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 0.7)
                    .fill(holeColor)
                    .frame(width: 2.3, height: 2.8)
            }
        }
    }
}

// MARK: - 实时取景镂空矢量胶片片基视图（零拷贝包裹底层 60fps Metal 画面）

private struct FilmGateCutoutMaskShape: Shape {
    let innerRect: CGRect
    let innerCornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.addRect(rect)
        p.addRoundedRect(
            in: innerRect,
            cornerSize: CGSize(width: innerCornerRadius, height: innerCornerRadius),
            style: .continuous
        )
        return p
    }
}

private struct FilmRebateCanvasRepresentable: UIViewRepresentable {
    let style: FilmRebateStyle
    let isHorizontalStrip: Bool
    let rebateH: CGFloat
    let rebateV: CGFloat
    let filmName: String
    let frameNumber: Int
    let isMonochrome: Bool

    final class RebateUIView: UIView {
        var style: FilmRebateStyle = .none
        var isHorizontalStrip: Bool = true
        var rebateH: CGFloat = 0
        var rebateV: CGFloat = 0
        var filmName: String = ""
        var frameNumber: Int = 1
        var isMonochrome: Bool = false

        override init(frame: CGRect) {
            super.init(frame: frame)
            isOpaque = false
            backgroundColor = .clear
            contentMode = .redraw
            isUserInteractionEnabled = false
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func draw(_ rect: CGRect) {
            guard style != .none, let ctx = UIGraphicsGetCurrentContext() else { return }
            let w = bounds.width
            let h = bounds.height
            guard w > 4, h > 4 else { return }

            // 先填充四周片基色（中间照片门由外层奇偶镂空遮罩透出实时 Metal 画面）
            ctx.setFillColor(FilmRebateVectorPainter.filmBaseUIColor.cgColor)
            ctx.fill(bounds)

            let gateW = max(w - 2.0 * rebateH, 1.0)
            let gateH = max(h - 2.0 * rebateV, 1.0)

            if isHorizontalStrip {
                guard rebateV > 1 else { return }
                let isNarrowEdge = gateW <= gateH * 1.05
                ctx.saveGState()
                FilmRebateVectorPainter.drawHorizontalTopBand(
                    in: ctx,
                    stripW: w,
                    bandThickness: rebateV,
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome,
                    isNarrowEdge: isNarrowEdge
                )
                ctx.restoreGState()

                ctx.saveGState()
                ctx.translateBy(x: 0, y: h - rebateV)
                FilmRebateVectorPainter.drawHorizontalBottomBand(
                    in: ctx,
                    stripW: w,
                    bandThickness: rebateV,
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome
                )
                ctx.restoreGState()
            } else {
                guard rebateH > 1 else { return }
                let isNarrowEdge = gateH <= gateW * 1.05
                ctx.saveGState()
                FilmRebateVectorPainter.drawVerticalLeftBand(
                    in: ctx,
                    bandThickness: rebateH,
                    stripH: h,
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome
                )
                ctx.restoreGState()

                ctx.saveGState()
                ctx.translateBy(x: w - rebateH, y: 0)
                FilmRebateVectorPainter.drawVerticalRightBand(
                    in: ctx,
                    bandThickness: rebateH,
                    stripH: h,
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome,
                    isNarrowEdge: isNarrowEdge
                )
                ctx.restoreGState()
            }
        }
    }

    func makeUIView(context: Context) -> RebateUIView {
        RebateUIView()
    }

    func updateUIView(_ uiView: RebateUIView, context: Context) {
        let changed = uiView.style != style
            || uiView.isHorizontalStrip != isHorizontalStrip
            || abs(uiView.rebateH - rebateH) > 0.1
            || abs(uiView.rebateV - rebateV) > 0.1
            || uiView.filmName != filmName
            || uiView.frameNumber != frameNumber
            || uiView.isMonochrome != isMonochrome
        if changed {
            uiView.style = style
            uiView.isHorizontalStrip = isHorizontalStrip
            uiView.rebateH = rebateH
            uiView.rebateV = rebateV
            uiView.filmName = filmName
            uiView.frameNumber = frameNumber
            uiView.isMonochrome = isMonochrome
            uiView.setNeedsDisplay()
        }
    }
}

struct FilmRebateStageOverlay: View {
    let layout: FilmRebateStageLayout
    let style: FilmRebateStyle
    let filmName: String
    let frameNumber: Int
    let isMonochrome: Bool
    let onTapImprintBand: () -> Void

    var body: some View {
        if style != .none {
            let stripW = layout.stripRect.width
            let stripH = layout.stripRect.height
            let bandRef = style.referenceBandPoints
            let activeBand = layout.isHorizontalStrip ? layout.rebateV : layout.rebateH
            let u = max(activeBand / bandRef, 0.25)
            let innerRect = CGRect(
                x: layout.rebateH,
                y: layout.rebateV,
                width: max(stripW - 2.0 * layout.rebateH, 1.0),
                height: max(stripH - 2.0 * layout.rebateV, 1.0)
            )

            ZStack {
                FilmRebateCanvasRepresentable(
                    style: style,
                    isHorizontalStrip: layout.isHorizontalStrip,
                    rebateH: layout.rebateH,
                    rebateV: layout.rebateV,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome
                )
                .frame(width: stripW, height: stripH)
                .mask(
                    FilmGateCutoutMaskShape(innerRect: innerRect, innerCornerRadius: 2.0 * u)
                        .fill(style: FillStyle(eoFill: true))
                )
                .clipShape(RoundedRectangle(cornerRadius: 4.0, style: .continuous))
                .allowsHitTesting(false)

                // 仅在有齿孔与边字的两侧片基条上响应点击以编辑刻印，中间取景画面保持对焦手势穿透
                if layout.isHorizontalStrip {
                    let hitH = max(layout.rebateV, 24)
                    Color.clear
                        .frame(width: stripW, height: hitH)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onTapImprintBand)
                        .position(x: stripW * 0.5, y: hitH * 0.5)

                    Color.clear
                        .frame(width: stripW, height: hitH)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onTapImprintBand)
                        .position(x: stripW * 0.5, y: stripH - hitH * 0.5)
                } else {
                    let hitW = max(layout.rebateH, 24)
                    Color.clear
                        .frame(width: hitW, height: stripH)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onTapImprintBand)
                        .position(x: hitW * 0.5, y: stripH * 0.5)

                    Color.clear
                        .frame(width: hitW, height: stripH)
                        .contentShape(Rectangle())
                        .onTapGesture(perform: onTapImprintBand)
                        .position(x: stripW - hitW * 0.5, y: stripH * 0.5)
                }
            }
            .frame(width: stripW, height: stripH)
            .position(x: layout.stripRect.midX, y: layout.stripRect.midY)
        }
    }
}

// MARK: - 胶片片基刻印自定义弹窗（对齐 Negative 胶片片基设置，支持跟随胶卷或手动定制型号与张数）

struct FilmRebateImprintSheet: View {
    @Binding var customImprintText: String
    @Binding var frameNumber: Int
    let defaultFilmImprint: String
    let accent: Color
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(String(localized: "Film Stock Rebate Text"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary)
                            Spacer()
                            if !customImprintText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Button(String(localized: "Follow Active Film")) {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    customImprintText = ""
                                }
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(accent)
                            }
                        }

                        TextField(defaultFilmImprint, text: $customImprintText)
                            .font(.system(size: 14, weight: .semibold, design: .monospaced))
                            .textInputAutocapitalization(.characters)
                            .disableAutocorrection(true)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(String(localized: "Classic Film Presets"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                            ForEach(FilmRebateCatalog.classicPresets, id: \.self) { preset in
                                let activeText = customImprintText.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                                let isSelected = activeText == preset
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    customImprintText = preset
                                } label: {
                                    Text(preset)
                                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                                        .foregroundColor(isSelected ? .black : .primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .padding(.horizontal, 10)
                                        .background(isSelected ? accent : Color(.secondarySystemBackground), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack {
                        Text(String(localized: "Frame Number"))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.secondary)
                        Spacer()
                        Stepper(value: $frameNumber, in: 1...36) {
                            Text(String(format: "%02d", frameNumber))
                                .font(.system(size: 15, weight: .bold, design: .monospaced))
                                .foregroundColor(.primary)
                                .frame(minWidth: 36, alignment: .trailing)
                        }
                        .fixedSize()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(20)
            }
            .navigationTitle(String(localized: "Film Rebate Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(String(localized: "Done")) { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
    }
}

// MARK: - 静态照片 / 导入照片 高清无损片基合成器（保留完整 16-bit 精度与 Apple HDR 增益图，仅光栅化两条窄边带以节省 85%+ 内存）

enum FilmRebatePhotoCompositor {
    static func composeAndScale(
        developedPhoto: CIImage,
        hdrPhoto: CIImage? = nil,
        dimensionLimit: ExportDimensionLimit,
        style: FilmRebateStyle,
        orientation: FilmRebateOrientation = .horizontal,
        filmName: String,
        frameNumber: Int,
        isMonochrome: Bool
    ) -> (sdr: CIImage, hdr: CIImage?) {
        let alignedPhoto = developedPhoto.transformed(by: CGAffineTransform(
            translationX: -developedPhoto.extent.minX,
            y: -developedPhoto.extent.minY
        ))
        let alignedHDR = hdrPhoto.map { image in
            image.transformed(by: CGAffineTransform(
                translationX: -image.extent.minX,
                y: -image.extent.minY
            ))
        }
        let origW = alignedPhoto.extent.width
        let origH = alignedPhoto.extent.height
        guard origW > 1, origH > 1 else { return (alignedPhoto, alignedHDR) }

        // 无边框模式：保持原有等比限宽逻辑
        guard style != .none else {
            let scale = dimensionLimit.scale(for: CGSize(width: origW, height: origH))
            guard scale < 0.999 else { return (alignedPhoto, alignedHDR) }
            return (
                scaleCIImage(alignedPhoto, scale: scale),
                alignedHDR.map { scaleCIImage($0, scale: scale) }
            )
        }

        let isHorizontalStrip = (orientation == .horizontal)
        let origShort = min(origW, origH)
        let rawRebH = (isHorizontalStrip ? style.shortEdgeGateRatio : style.longEdgeBandRatio) * origShort
        let rawRebV = (isHorizontalStrip ? style.longEdgeBandRatio : style.shortEdgeGateRatio) * origShort
        let rawCanvasW = origW + 2.0 * rawRebH
        let rawCanvasH = origH + 2.0 * rawRebV

        // 按含边框后的成片总尺寸计算平台限宽缩放，确保微信朋友圈（短边 1080）与小红书（长边 2560）最终像素严格合规
        let scale = dimensionLimit.scale(for: CGSize(width: rawCanvasW, height: rawCanvasH))
        let scaledPhoto = scale < 0.999 ? scaleCIImage(alignedPhoto, scale: scale) : alignedPhoto
        let scaledHDR = alignedHDR.map { scale < 0.999 ? scaleCIImage($0, scale: scale) : $0 }
        let photoW = max(scaledPhoto.extent.width.rounded(), 2.0)
        let photoH = max(scaledPhoto.extent.height.rounded(), 2.0)

        let shortSide = min(photoW, photoH)
        let rebateH = max((isHorizontalStrip ? style.shortEdgeGateRatio : style.longEdgeBandRatio) * shortSide, 2.0).rounded()
        let rebateV = max((isHorizontalStrip ? style.longEdgeBandRatio : style.shortEdgeGateRatio) * shortSide, 2.0).rounded()
        let canvasW = photoW + 2.0 * rebateH
        let canvasH = photoH + 2.0 * rebateV
        let canvasRect = CGRect(x: 0, y: 0, width: canvasW, height: canvasH)

        let srgbSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let baseCIColor = CIColor(
            red: 9.0 / 255.0,
            green: 9.0 / 255.0,
            blue: 11.0 / 255.0,
            alpha: 1.0,
            colorSpace: srgbSpace
        ) ?? CIColor(red: 0.0027, green: 0.0027, blue: 0.0034, alpha: 1.0)
        let baseCanvas = CIImage(color: baseCIColor).cropped(to: canvasRect)

        let activeBand = isHorizontalStrip ? rebateV : rebateH
        let u = max(activeBand / style.referenceBandPoints, 0.25)
        let gateRect = CGRect(x: rebateH, y: rebateV, width: photoW, height: photoH)

        let rrGen = CIFilter.roundedRectangleGenerator()
        rrGen.extent = gateRect
        rrGen.radius = Float(2.0 * u)
        rrGen.color = CIColor.white
        let gateMask = rrGen.outputImage?.cropped(to: canvasRect)

        // 仅光栅化一次两条片基窄条，SDR 与 HDR 共用同一组矢量片基
        var bandOverlays: [CIImage] = []
        if isHorizontalStrip {
            let isNarrowEdge = photoW <= photoH * 1.05
            let stripWInt = max(Int(canvasW), 2)
            let bandHInt = max(Int(rebateV), 2)
            if let topCG = renderBandCGImage(width: stripWInt, height: bandHInt, colorSpace: srgbSpace, draw: { ctx in
                FilmRebateVectorPainter.drawHorizontalTopBand(
                    in: ctx,
                    stripW: CGFloat(stripWInt),
                    bandThickness: CGFloat(bandHInt),
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome,
                    isNarrowEdge: isNarrowEdge
                )
            }) {
                bandOverlays.append(
                    CIImage(cgImage: topCG, options: [.colorSpace: srgbSpace])
                        .transformed(by: CGAffineTransform(translationX: 0, y: canvasH - CGFloat(bandHInt)))
                )
            }

            if let botCG = renderBandCGImage(width: stripWInt, height: bandHInt, colorSpace: srgbSpace, draw: { ctx in
                FilmRebateVectorPainter.drawHorizontalBottomBand(
                    in: ctx,
                    stripW: CGFloat(stripWInt),
                    bandThickness: CGFloat(bandHInt),
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome
                )
            }) {
                bandOverlays.append(CIImage(cgImage: botCG, options: [.colorSpace: srgbSpace]))
            }
        } else {
            let isNarrowEdge = photoH <= photoW * 1.05
            let bandWInt = max(Int(rebateH), 2)
            let stripHInt = max(Int(canvasH), 2)
            if let leftCG = renderBandCGImage(width: bandWInt, height: stripHInt, colorSpace: srgbSpace, draw: { ctx in
                FilmRebateVectorPainter.drawVerticalLeftBand(
                    in: ctx,
                    bandThickness: CGFloat(bandWInt),
                    stripH: CGFloat(stripHInt),
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome
                )
            }) {
                bandOverlays.append(CIImage(cgImage: leftCG, options: [.colorSpace: srgbSpace]))
            }

            if let rightCG = renderBandCGImage(width: bandWInt, height: stripHInt, colorSpace: srgbSpace, draw: { ctx in
                FilmRebateVectorPainter.drawVerticalRightBand(
                    in: ctx,
                    bandThickness: CGFloat(bandWInt),
                    stripH: CGFloat(stripHInt),
                    style: style,
                    filmName: filmName,
                    frameNumber: frameNumber,
                    isMonochrome: isMonochrome,
                    isNarrowEdge: isNarrowEdge
                )
            }) {
                bandOverlays.append(
                    CIImage(cgImage: rightCG, options: [.colorSpace: srgbSpace])
                        .transformed(by: CGAffineTransform(translationX: canvasW - CGFloat(bandWInt), y: 0))
                )
            }
        }

        func applyRebate(to photo: CIImage) -> CIImage {
            let placed = photo
                .cropped(to: CGRect(x: 0, y: 0, width: photoW, height: photoH))
                .transformed(by: CGAffineTransform(translationX: rebateH, y: rebateV))
            var composite: CIImage
            if let gateMask {
                composite = placed.applyingFilter("CIBlendWithMask", parameters: [
                    kCIInputBackgroundImageKey: baseCanvas,
                    kCIInputMaskImageKey: gateMask
                ]).cropped(to: canvasRect)
            } else {
                composite = placed.composited(over: baseCanvas).cropped(to: canvasRect)
            }
            for band in bandOverlays {
                composite = band.composited(over: composite)
            }
            return composite.cropped(to: canvasRect)
        }

        return (
            sdr: applyRebate(to: scaledPhoto),
            hdr: scaledHDR.map { applyRebate(to: $0) }
        )
    }

    private static func scaleCIImage(_ image: CIImage, scale: CGFloat) -> CIImage {
        let origW = image.extent.width
        let origH = image.extent.height
        let scaled = image.applyingFilter("CILanczosScaleTransform", parameters: [
            kCIInputScaleKey: scale,
            kCIInputAspectRatioKey: 1.0
        ])
        let aligned = scaled.transformed(by: CGAffineTransform(
            translationX: -scaled.extent.minX,
            y: -scaled.extent.minY
        ))
        let targetRect = CGRect(
            x: 0,
            y: 0,
            width: max((origW * scale).rounded(), 1.0),
            height: max((origH * scale).rounded(), 1.0)
        )
        return aligned.cropped(to: targetRect)
    }

    private static func renderBandCGImage(
        width: Int,
        height: Int,
        colorSpace: CGColorSpace,
        draw: (CGContext) -> Void
    ) -> CGImage? {
        let bytesPerRow = width * 4
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        // 翻转至左上角原点坐标系（+Y 向下），与 UIView / UIGraphics 绘图完全一致
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1.0, y: -1.0)
        draw(ctx)
        return ctx.makeImage()
    }
}
