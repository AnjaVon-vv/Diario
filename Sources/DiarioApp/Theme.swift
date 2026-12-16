import AppKit
import DiarioCore
import SwiftUI

/// Diario 纯暗黑 Liquid Glass 视觉主题（单一视觉真源，主窗/速记窗/悬浮条共用）。
public struct DiarioTheme: Sendable {
    public let accentHex: String
    public let density: String

    public init(accentHex: String = AppSettings.defaultAccentHex, density: String = "standard") {
        self.accentHex = accentHex.isEmpty ? AppSettings.defaultAccentHex : accentHex
        self.density = density
    }

    // MARK: - 颜色体系

    /// 用户自由取色暗黑强调色（默认静谧薰衣紫 #A794FF）。
    public var accent: Color { Color(hex: accentHex) ?? Color(hex: "#A794FF")! }
    public var accentSoft: Color { accent.opacity(0.17) }
    public var accentBorder: Color { accent.opacity(0.42) }

    /// 全局统一深冷暗黑玻璃基色（主窗、速记窗、正在做浮窗与弹窗共用唯一色温）。
    public var glassBaseColor: Color { Color(red: 0.055, green: 0.065, blue: 0.105) }

    /// 窗口与卡片通透暗黑 Liquid Glass 润色调色板（叠加在真实 .behindWindow 毛玻璃之上，告别不透明碳黑）。
    public var canvasTopLeft: Color { Color(red: 0.070, green: 0.080, blue: 0.135) }
    public var canvasCenter: Color { Color(red: 0.055, green: 0.065, blue: 0.105) }
    public var canvasBottomRight: Color { Color(red: 0.075, green: 0.070, blue: 0.130) }

    /// 侧边栏与顶栏、主内容区共享整窗同一块无缝毛玻璃底板（0% 色差），仅以 1px 玻璃细线划分空间。
    public var sidebarFill: Color { Color.clear }
    public var surfaceFill: Color { Color.white.opacity(0.062) }
    public var surfaceHover: Color { Color.white.opacity(0.110) }
    public var surfaceElevated: Color { Color(red: 0.055, green: 0.065, blue: 0.105).opacity(0.44) }
    public var borderSubtle: Color { Color.white.opacity(0.12) }
    public var borderMedium: Color { Color.white.opacity(0.19) }
    public var hairline: Color { Color.white.opacity(0.085) }

    public var textPrimary: Color { Color(red: 0.953, green: 0.957, blue: 0.973) }   // #F3F4F8
    public var textSecondary: Color { Color(red: 0.627, green: 0.651, blue: 0.737) } // #A0A6BC
    public var textMuted: Color { Color(red: 0.455, green: 0.482, blue: 0.580) }     // #747B94

    /// 优先级克制低饱和色：灰调橘（高）、灰调黄（中）、柔灰（无），与定稿口径一致。
    public var priorityHighColor: Color { Color(red: 0.788, green: 0.584, blue: 0.451) } // 灰调橘 #C99573
    public var priorityMedColor: Color { Color(red: 0.780, green: 0.718, blue: 0.478) }  // 灰调黄 #C7B77A
    public var priorityNoneColor: Color { Color(red: 0.604, green: 0.624, blue: 0.698) } // 柔灰 #9A9FB2

    /// 状态功能色（过期警示红 / 完成薄荷绿）。
    public var danger: Color { Color(red: 0.965, green: 0.490, blue: 0.525) }
    public var dangerSoft: Color { danger.opacity(0.16) }
    public var success: Color { Color(red: 0.431, green: 0.906, blue: 0.718) }
    public var successSoft: Color { success.opacity(0.16) }

    public func color(for priority: TaskPriority) -> Color {
        switch priority {
        case .high: return priorityHighColor
        case .med: return priorityMedColor
        case .none: return priorityNoneColor
        }
    }

    public func color(for group: BoardGroup) -> Color {
        switch group {
        case .doing: return accent
        case .high: return priorityHighColor
        case .med: return priorityMedColor
        case .none: return priorityNoneColor
        }
    }

    // MARK: - 后台字号密度梯度（默认 standard，不占前台设置 UI）

    public var titleFontSize: CGFloat {
        switch density {
        case "compact": return 13.0
        case "relaxed": return 16.0
        default: return 14.5
        }
    }

    public var subFontSize: CGFloat {
        switch density {
        case "compact": return 11.5
        case "relaxed": return 13.0
        default: return 12.0
        }
    }

    public var badgeSize: CGFloat {
        switch density {
        case "compact": return 32
        case "relaxed": return 40
        default: return 36
        }
    }

    public var rowVerticalPadding: CGFloat {
        switch density {
        case "compact": return 7
        case "relaxed": return 13
        default: return 10
        }
    }

    public var rowSpacing: CGFloat {
        switch density {
        case "compact": return 6
        case "relaxed": return 10
        default: return 8
        }
    }
}

/// 全应用唯一原生桌面穿透毛玻璃底层（主窗 / 速记窗 / 正在做浮窗 / 侧边详情共用同一 `.popover` 材质）。
public struct WindowBlurBackdrop: NSViewRepresentable {
    public var material: NSVisualEffectView.Material
    public var blendingMode: NSVisualEffectView.BlendingMode
    public var blurAlpha: CGFloat

    public init(
        material: NSVisualEffectView.Material = .popover,
        blendingMode: NSVisualEffectView.BlendingMode = .behindWindow,
        blurAlpha: CGFloat = 1.0
    ) {
        self.material = material
        self.blendingMode = blendingMode
        self.blurAlpha = blurAlpha
    }

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = blendingMode
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        v.alphaValue = blurAlpha
        return v
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        if nsView.material != material { nsView.material = material }
        if nsView.blendingMode != blendingMode { nsView.blendingMode = blendingMode }
        if abs(nsView.alphaValue - blurAlpha) > 0.005 { nsView.alphaValue = blurAlpha }
    }
}

/// 窗口级真·原生暗黑 Liquid Glass 通透背景：
/// 整窗（顶栏 + 侧边栏 + 主内容区）共用同一块连续 `.popover` 毛玻璃与深冷润色，零接缝、零材质断层。
public struct LiquidDarkCanvasBackground: View {
    public let theme: DiarioTheme

    public init(theme: DiarioTheme) {
        self.theme = theme
    }

    public var body: some View {
        ZStack {
            WindowBlurBackdrop(material: .popover, blendingMode: .behindWindow)

            // 全窗统一深冷暗黑玻璃润色（通透显色又护眼高对比）
            LinearGradient(
                colors: [
                    theme.canvasTopLeft.opacity(0.38),
                    theme.canvasCenter.opacity(0.42),
                    theme.canvasBottomRight.opacity(0.36),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // 极克制的全局微环境折射光晕
            RadialGradient(
                colors: [theme.accent.opacity(0.14), .clear],
                center: UnitPoint(x: 0.16, y: 0.08),
                startRadius: 20,
                endRadius: 420
            )
            RadialGradient(
                colors: [Color(red: 0.36, green: 0.72, blue: 1.0).opacity(0.08), .clear],
                center: UnitPoint(x: 0.88, y: 0.92),
                startRadius: 20,
                endRadius: 380
            )
        }
        .ignoresSafeArea()
    }
}

/// 统一顶部镜面高光折射描边（Liquid Glass 标志性精致边缘，全局卡片/浮窗/胶囊共用）。
public func diarioGlassStroke(theme: DiarioTheme, elevated: Bool = false, highlighted: Bool = false) -> LinearGradient {
    LinearGradient(
        colors: highlighted
            ? [theme.accent.opacity(0.62), theme.accent.opacity(0.24), Color.white.opacity(0.10)]
            : [Color.white.opacity(elevated ? 0.24 : 0.17), Color.white.opacity(elevated ? 0.09 : 0.06)],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// 通用暗黑 Liquid Glass 卡片表面修饰器：通透玻璃填充 + 顶部微妙镜面反光 + 统一高光边线。
public struct GlassSurfaceModifier: ViewModifier {
    let theme: DiarioTheme
    let cornerRadius: CGFloat
    let elevated: Bool
    let highlighted: Bool

    public func body(content: Content) -> some View {
        content
            .background {
                if elevated {
                    ZStack {
                        WindowBlurBackdrop(material: .popover, blendingMode: .withinWindow, blurAlpha: 1.0)
                        theme.glassBaseColor.opacity(0.44)
                        LinearGradient(
                            colors: [Color.white.opacity(0.075), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(theme.surfaceFill)
                        .overlay(
                            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [Color.white.opacity(0.045), .clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                        )
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(diarioGlassStroke(theme: theme, elevated: elevated, highlighted: highlighted), lineWidth: 1)
            )
    }
}

public extension View {
    func diarioGlassCard(
        theme: DiarioTheme,
        cornerRadius: CGFloat = 14,
        elevated: Bool = false,
        highlighted: Bool = false
    ) -> some View {
        modifier(GlassSurfaceModifier(theme: theme, cornerRadius: cornerRadius, elevated: elevated, highlighted: highlighted))
    }

    /// 关闭 macOS 26+ 自动在顶栏下方叠加的 ScrollEdgeEffect 渐隐雾带，保证顶栏与下方内容材质 100% 连贯。
    @ViewBuilder
    func diarioHideScrollEdgeEffect() -> some View {
        if #available(macOS 26.0, *) {
            self.scrollEdgeEffectHidden(true, for: .all)
        } else {
            self
        }
    }
}

// MARK: - Hex 颜色转换

public extension Color {
    /// 从 `#RRGGBB` 创建 SwiftUI Color。
    init?(hex: String) {
        let trimmed = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 7, trimmed.first == "#",
              let val = UInt64(trimmed.dropFirst(), radix: 16)
        else { return nil }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }

    /// 导出标准 `#RRGGBB` 十六进制色值（供自由取色器持久化保存）。
    func toHexString() -> String? {
        let ns = NSColor(self).usingColorSpace(.sRGB)
        guard let ns else { return nil }
        let r = Int(round(ns.redComponent * 255))
        let g = Int(round(ns.greenComponent * 255))
        let b = Int(round(ns.blueComponent * 255))
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}
