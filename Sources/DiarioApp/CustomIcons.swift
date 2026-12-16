import AppKit
import CoreGraphics
import SwiftUI

/// Diario 彩色自绘图标引擎：
/// - 版本 A 定稿主图标（紫圆角渐变底 + 加高实心奶油咖啡杯 + 无高光纯黑萌眼 + 亮黄一大一小双星）
/// - 侧边栏三枚彩色可爱导航图标（待办 / 总览 / 管理）
public enum DiarioArtwork {
    /// 用 CoreGraphics 矢量绘制版本 A 彩色图标（用于菜单栏 Retina 彩色图标与 .app AppIcon 生成）。
    public static func renderMascotImage(size: CGFloat, pixelScale: CGFloat = 2.0) -> NSImage {
        let px = Int(round(size * pixelScale))
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: px,
            pixelsHigh: px,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        rep.size = NSSize(width: size, height: size)

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            let cg = ctx.cgContext
            // 将 64×64 SVG 坐标系（原点左上）映射至 CoreGraphics（原点左下）
            cg.translateBy(x: 0, y: size)
            cg.scaleBy(x: size / 64.0, y: -size / 64.0)
            drawMascotVersionA(in: cg)
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(rep)
        image.isTemplate = false
        return image
    }

    /// 将版本 A 图标导出为 PNG 文件（供 deploy.sh 通过 iconutil 生成 AppIcon.icns）。
    public static func exportMascotPNG(to url: URL, pixelSize: Int = 1024) throws {
        let img = renderMascotImage(size: CGFloat(pixelSize), pixelScale: 1.0)
        guard let tiff = img.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            throw NSError(domain: "DiarioArtwork", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode mascot PNG"])
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: url, options: .atomic)
    }

    /// 在 64×64（左上原点）坐标系中精确绘制版本 A 彩色咖啡杯 + 双星图标。
    private static func drawMascotVersionA(in cg: CGContext) {
        let cs = CGColorSpaceCreateDeviceRGB()

        // 1. 紫圆角渐变底
        let bgRect = CGRect(x: 2, y: 2, width: 60, height: 60)
        let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 14.5, cornerHeight: 14.5, transform: nil)
        cg.saveGState()
        cg.addPath(bgPath)
        cg.clip()
        let colors = [
            CGColor(colorSpace: cs, components: [0xA8 / 255.0, 0x8B / 255.0, 0xFF / 255.0, 1])!,
            CGColor(colorSpace: cs, components: [0x7C / 255.0, 0x5C / 255.0, 0xE6 / 255.0, 1])!,
        ] as CFArray
        if let grad = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 1]) {
            cg.drawLinearGradient(grad, start: CGPoint(x: 2, y: 2), end: CGPoint(x: 62, y: 62), options: [])
        }
        cg.restoreGState()

        // 2. 奶油白杯柄
        let cream = CGColor(colorSpace: cs, components: [0xF7 / 255.0, 0xF1 / 255.0, 0xE3 / 255.0, 1])!
        cg.saveGState()
        cg.setStrokeColor(cream)
        cg.setLineWidth(5.6)
        cg.setLineCap(.round)
        let handlePath = CGMutablePath()
        handlePath.move(to: CGPoint(x: 41.5, y: 29.0))
        handlePath.addLine(to: CGPoint(x: 46.8, y: 29.0))
        handlePath.addArc(center: CGPoint(x: 46.8, y: 36.8), radius: 7.8, startAngle: -.pi / 2, endAngle: .pi / 2, clockwise: false)
        handlePath.addLine(to: CGPoint(x: 41.5, y: 44.6))
        cg.addPath(handlePath)
        cg.strokePath()
        cg.restoreGState()

        // 3. 加高奶油白杯身
        let cupRect = CGRect(x: 9.5, y: 19.0, width: 33.5, height: 35.0)
        let cupPath = CGPath(roundedRect: cupRect, cornerWidth: 8.5, cornerHeight: 8.5, transform: nil)
        cg.setFillColor(cream)
        cg.addPath(cupPath)
        cg.fillPath()

        // 极浅杯口微弧
        let rimColor = CGColor(colorSpace: cs, components: [0x23 / 255.0, 0x1C / 255.0, 0x36 / 255.0, 0.16])!
        cg.setFillColor(rimColor)
        cg.fillEllipse(in: CGRect(x: 26.25 - 12.2, y: 21.0 - 1.8, width: 24.4, height: 3.6))

        // 4. 纯黑竖椭圆萌眼（严格无高光）
        let eyeColor = CGColor(colorSpace: cs, components: [0x17 / 255.0, 0x14 / 255.0, 0x22 / 255.0, 1])!
        cg.setFillColor(eyeColor)
        cg.fillEllipse(in: CGRect(x: 20.2 - 2.7, y: 36.5 - 4.4, width: 5.4, height: 8.8))
        cg.fillEllipse(in: CGRect(x: 32.3 - 2.7, y: 36.5 - 4.4, width: 5.4, height: 8.8))

        // 5. 亮黄一大一小四角星（右上大星 + 中上偏左小星）
        let yellow = CGColor(colorSpace: cs, components: [0xF7 / 255.0, 0xCA / 255.0, 0x2C / 255.0, 1])!
        cg.setFillColor(yellow)
        fillFourPointStar(in: cg, center: CGPoint(x: 49.5, y: 14.2), outerR: 8.6, innerR: 3.0)
        fillFourPointStar(in: cg, center: CGPoint(x: 35.8, y: 10.5), outerR: 4.6, innerR: 1.7)
    }

    private static func fillFourPointStar(in cg: CGContext, center c: CGPoint, outerR o: CGFloat, innerR i: CGFloat) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x, y: c.y - o))
        p.addLine(to: CGPoint(x: c.x + i, y: c.y - i))
        p.addLine(to: CGPoint(x: c.x + o, y: c.y))
        p.addLine(to: CGPoint(x: c.x + i, y: c.y + i))
        p.addLine(to: CGPoint(x: c.x, y: c.y + o))
        p.addLine(to: CGPoint(x: c.x - i, y: c.y + i))
        p.addLine(to: CGPoint(x: c.x - o, y: c.y))
        p.addLine(to: CGPoint(x: c.x - i, y: c.y - i))
        p.closeSubpath()
        cg.addPath(p)
        cg.fillPath()
    }
}

/// 在 SwiftUI 界面中直接渲染版本 A 彩色图标。
public struct MascotBadgeView: View {
    public let size: CGFloat

    public init(size: CGFloat = 22) {
        self.size = size
    }

    public var body: some View {
        Image(nsImage: DiarioArtwork.renderMascotImage(size: size, pixelScale: 2.0))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
    }
}

/// 主导航类型枚举（定稿命名：待办 / 总览 / 管理）。
public enum MainNavTab: String, CaseIterable, Identifiable, Sendable {
    case todo
    case review
    case manage

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .todo: return "待办"
        case .review: return "总览"
        case .manage: return "管理"
        }
    }
}

/// 侧边栏三枚彩色可爱矢量图标（与咖啡杯同色系：紫 / 天蓝 / 暖琥珀 + 奶油 + 亮黄）。
public struct SidebarNavIcon: View {
    public let tab: MainNavTab
    public var size: CGFloat = 26

    public init(tab: MainNavTab, size: CGFloat = 26) {
        self.tab = tab
        self.size = size
    }

    public var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 36.0
            ctx.scaleBy(x: s, y: s)

            let cream = Color(red: 0.969, green: 0.945, blue: 0.890) // #F7F1E3
            let ink = Color(red: 0.090, green: 0.078, blue: 0.133)   // #171422
            let purple = Color(red: 0.608, green: 0.482, blue: 1.0)  // #9B7BFF
            let yellow = Color(red: 0.969, green: 0.792, blue: 0.173) // #F7CA2C

            switch tab {
            case .todo:
                // 紫圆角底 + 奶油清单页 + 深黑勾线 + 亮黄四角小星
                ctx.fill(Path(roundedRect: CGRect(x: 2, y: 2, width: 32, height: 32), cornerRadius: 9), with: .color(purple))
                ctx.fill(Path(roundedRect: CGRect(x: 8, y: 7, width: 20, height: 22), cornerRadius: 5), with: .color(cream))
                var check = Path()
                check.move(to: CGPoint(x: 12.2, y: 14.6))
                check.addLine(to: CGPoint(x: 14.5, y: 16.9))
                check.addLine(to: CGPoint(x: 18.8, y: 12.2))
                ctx.stroke(check, with: .color(ink), style: StrokeStyle(lineWidth: 2.3, lineCap: .round, lineJoin: .round))

                var line1 = Path()
                line1.move(to: CGPoint(x: 21.0, y: 15.0))
                line1.addLine(to: CGPoint(x: 24.6, y: 15.0))
                ctx.stroke(line1, with: .color(purple), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                var line2 = Path()
                line2.move(to: CGPoint(x: 12.5, y: 22.0))
                line2.addLine(to: CGPoint(x: 24.6, y: 22.0))
                ctx.stroke(line2, with: .color(ink.opacity(0.70)), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))

                ctx.fill(starPath(cx: 29.0, cy: 8.0, outer: 4.0, inner: 1.3), with: .color(yellow))

            case .review:
                // 天蓝圆角底 + 奶油时间线卡 + 三色折线点
                let blue = Color(red: 0.322, green: 0.580, blue: 0.961) // #5294F5
                ctx.fill(Path(roundedRect: CGRect(x: 2, y: 2, width: 32, height: 32), cornerRadius: 9), with: .color(blue))
                ctx.fill(Path(roundedRect: CGRect(x: 7, y: 10, width: 22, height: 19), cornerRadius: 5), with: .color(cream))
                ctx.fill(Path(roundedRect: CGRect(x: 7, y: 10, width: 22, height: 5.5), cornerRadius: 2.5), with: .color(ink.opacity(0.14)))

                var poly = Path()
                poly.move(to: CGPoint(x: 13, y: 21.2))
                poly.addLine(to: CGPoint(x: 19, y: 24.2))
                poly.addLine(to: CGPoint(x: 24, y: 19.2))
                ctx.stroke(poly, with: .color(ink.opacity(0.55)), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))

                ctx.fill(Path(ellipseIn: CGRect(x: 10.7, y: 18.9, width: 4.6, height: 4.6)), with: .color(purple))
                ctx.fill(Path(ellipseIn: CGRect(x: 16.7, y: 21.9, width: 4.6, height: 4.6)), with: .color(yellow))
                ctx.fill(Path(ellipseIn: CGRect(x: 21.7, y: 16.9, width: 4.6, height: 4.6)), with: .color(ink))

            case .manage:
                // 暖琥珀圆角底 + 奶油双层抽屉盒 + 双色拉手
                let amber = Color(red: 0.949, green: 0.714, blue: 0.302) // #F2B64D
                ctx.fill(Path(roundedRect: CGRect(x: 2, y: 2, width: 32, height: 32), cornerRadius: 9), with: .color(amber))
                ctx.fill(Path(roundedRect: CGRect(x: 7, y: 8, width: 22, height: 20), cornerRadius: 5.5), with: .color(cream))

                var mid = Path()
                mid.move(to: CGPoint(x: 7, y: 18))
                mid.addLine(to: CGPoint(x: 29, y: 18))
                ctx.stroke(mid, with: .color(ink.opacity(0.22)), lineWidth: 1.8)

                ctx.fill(Path(roundedRect: CGRect(x: 14, y: 12, width: 8, height: 2.8), cornerRadius: 1.4), with: .color(ink))
                ctx.fill(Path(roundedRect: CGRect(x: 14, y: 21.8, width: 8, height: 2.8), cornerRadius: 1.4), with: .color(purple))
            }
        }
        .frame(width: size, height: size)
    }

    private func starPath(cx: CGFloat, cy: CGFloat, outer o: CGFloat, inner i: CGFloat) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - o))
        p.addLine(to: CGPoint(x: cx + i, y: cy - i))
        p.addLine(to: CGPoint(x: cx + o, y: cy))
        p.addLine(to: CGPoint(x: cx + i, y: cy + i))
        p.addLine(to: CGPoint(x: cx, y: cy + o))
        p.addLine(to: CGPoint(x: cx - i, y: cy + i))
        p.addLine(to: CGPoint(x: cx - o, y: cy))
        p.addLine(to: CGPoint(x: cx - i, y: cy - i))
        p.closeSubpath()
        return p
    }
}
