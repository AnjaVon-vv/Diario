import Foundation

/// 备注/子任务描述的富文本行内样式（颜色、背景高亮、字号与字形修饰）。
public struct RichTextStyle: Equatable, Sendable {
    public var colorHex: String?
    public var backgroundHex: String?
    public var fontSize: Double?
    public var bold: Bool
    public var italic: Bool
    public var underline: Bool
    public var strikethrough: Bool
    public var code: Bool

    public init(
        colorHex: String? = nil,
        backgroundHex: String? = nil,
        fontSize: Double? = nil,
        bold: Bool = false,
        italic: Bool = false,
        underline: Bool = false,
        strikethrough: Bool = false,
        code: Bool = false
    ) {
        self.colorHex = colorHex
        self.backgroundHex = backgroundHex
        self.fontSize = fontSize
        self.bold = bold
        self.italic = italic
        self.underline = underline
        self.strikethrough = strikethrough
        self.code = code
    }
}

/// 单段具有一致样式的文本片段。
public struct RichTextRun: Equatable, Sendable {
    public var text: String
    public var style: RichTextStyle

    public init(text: String, style: RichTextStyle = RichTextStyle()) {
        self.text = text
        self.style = style
    }
}

/// 解析后的单行富文本结构。
public struct RichNoteLine: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph
        case heading(Int)
        case bullet
        case quote
    }

    public var kind: Kind
    public var runs: [RichTextRun]

    public init(kind: Kind = .paragraph, runs: [RichTextRun] = []) {
        self.kind = kind
        self.runs = runs
    }
}

/// 纯原生安全内联 HTML + Markdown 样式解析器（零 WebView、无脚本执行风险）：
/// - 支持行级 Markdown：`# / ## / ### / ####` 标题、`> ` 引用、`- ` / `* ` 列表
/// - 支持安全内联 HTML：`<span style="color/background/font-size/font-weight/font-style/text-decoration">`、
///   `<font color size>`、`<mark>`、`<b>`/`<strong>`、`<i>`/`<em>`、`<u>`、`<s>`/`<del>`、`<small>`/`<big>`、`<code>`、`<br>`
/// - 标签内部继续兼容 `**粗体**`、`*斜体*`、`~~删除线~~`、`` `行内代码` ``
public enum RichNoteParser {
    /// 暗黑主题下高可读性的常用英文色名映射。
    private static let namedColors: [String: String] = [
        "red": "#F87171",
        "crimson": "#FB7185",
        "pink": "#F472B6",
        "orange": "#FB923C",
        "amber": "#FBBF24",
        "yellow": "#FACC15",
        "gold": "#FACC15",
        "green": "#4ADE80",
        "emerald": "#34D399",
        "teal": "#2DD4BF",
        "cyan": "#22D3EE",
        "blue": "#60A5FA",
        "sky": "#38BDF8",
        "indigo": "#818CF8",
        "purple": "#C084FC",
        "violet": "#A78BFA",
        "gray": "#9CA3AF",
        "grey": "#9CA3AF",
        "silver": "#CBD5E1",
        "white": "#F1F5F9",
        "black": "#0F172A",
    ]

    /// 将多行 Markdown / 安全内联 HTML 文本解析为结构化富文本行。
    public static func parse(_ raw: String, baseFontSize: Double = 12.5) -> [RichNoteLine] {
        // 将 <br> / <br/> 归一化为换行符
        let normalized = normalizeLineBreaks(raw)
        let rawLines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        return rawLines.map { line in
            let (kind, content, lineBaseStyle) = parseLinePrefix(line, baseFontSize: baseFontSize)
            let runs = parseInlineHTMLAndMarkdown(content, baseStyle: lineBaseStyle, baseFontSize: baseFontSize)
            return RichNoteLine(kind: kind, runs: runs)
        }
    }

    /// 归一化颜色值（支持 `#RGB`、`#RRGGBB` 与常用英文色名）。
    public static func normalizeColor(_ raw: String) -> String? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        if let mapped = namedColors[clean] {
            return mapped
        }
        if clean.hasPrefix("#") {
            let hex = String(clean.dropFirst())
            guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
            if hex.count == 3 {
                let expanded = hex.map { "\($0)\($0)" }.joined().uppercased()
                return "#\(expanded)"
            }
            if hex.count == 6 {
                return "#\(hex.uppercased())"
            }
        }
        return nil
    }

    /// 解析字号值（支持 `16px` / `16pt` / `16` / `small` / `large` 等），并限制在安全可读范围内。
    public static func parseFontSize(_ raw: String, baseFontSize: Double = 12.5) -> Double? {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        switch clean {
        case "xx-small", "x-small": return max(9, baseFontSize - 3)
        case "small", "smaller": return max(9, baseFontSize - 1.5)
        case "medium": return baseFontSize
        case "large", "larger": return min(36, baseFontSize + 3.5)
        case "x-large": return min(36, baseFontSize + 6.5)
        case "xx-large": return min(36, baseFontSize + 10)
        default: break
        }
        var numStr = clean
        if numStr.hasSuffix("px") || numStr.hasSuffix("pt") {
            numStr = String(numStr.dropLast(2)).trimmingCharacters(in: .whitespaces)
        } else if numStr.hasSuffix("em"), let em = Double(numStr.dropLast(2)) {
            return min(36, max(9, baseFontSize * em))
        }
        if let value = Double(numStr), value.isFinite {
            return min(36, max(9, value))
        }
        return nil
    }

    // MARK: - 内部解析实现

    private static func normalizeLineBreaks(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        if let regex = try? NSRegularExpression(pattern: #"<br\s*/?>"#, options: [.caseInsensitive]) {
            let range = NSRange(location: 0, length: (s as NSString).length)
            s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "\n")
        }
        return s
    }

    private static func parseLinePrefix(_ line: String, baseFontSize: Double) -> (RichNoteLine.Kind, String, RichTextStyle) {
        if line.hasPrefix("#### ") {
            return (.heading(4), String(line.dropFirst(5)), RichTextStyle(fontSize: baseFontSize + 1.0, bold: true))
        }
        if line.hasPrefix("### ") {
            return (.heading(3), String(line.dropFirst(4)), RichTextStyle(fontSize: baseFontSize + 2.0, bold: true))
        }
        if line.hasPrefix("## ") {
            return (.heading(2), String(line.dropFirst(3)), RichTextStyle(fontSize: baseFontSize + 3.5, bold: true))
        }
        if line.hasPrefix("# ") {
            return (.heading(1), String(line.dropFirst(2)), RichTextStyle(fontSize: baseFontSize + 5.5, bold: true))
        }
        if line.hasPrefix("> ") {
            return (.quote, String(line.dropFirst(2)), RichTextStyle(colorHex: "#A8B0C2", italic: true))
        }
        if line.hasPrefix("- ") || line.hasPrefix("* ") {
            return (.bullet, String(line.dropFirst(2)), RichTextStyle())
        }
        return (.paragraph, line, RichTextStyle())
    }

    private static let supportedTags: Set<String> = [
        "span", "font", "mark", "b", "strong", "i", "em", "u", "s", "del", "small", "big", "code",
    ]

    private static func parseInlineHTMLAndMarkdown(
        _ line: String,
        baseStyle: RichTextStyle,
        baseFontSize: Double
    ) -> [RichTextRun] {
        guard !line.isEmpty else { return [] }
        let pattern = #"<(/?)([a-zA-Z][a-zA-Z0-9]*)([^>]*)>"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return parseInlineMarkdown(line, baseStyle: baseStyle)
        }

        let nsLine = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: nsLine.length))
        var styleStack: [(tag: String, style: RichTextStyle)] = [("root", baseStyle)]
        var runs: [RichTextRun] = []
        var cursor = 0

        for match in matches {
            let isClosing = nsLine.substring(with: match.range(at: 1)) == "/"
            let tagName = nsLine.substring(with: match.range(at: 2)).lowercased()
            let attrString = nsLine.substring(with: match.range(at: 3))

            // 非白名单标签（如 <script> 或普通尖括号说明 <user>）原样保留为纯文本
            guard supportedTags.contains(tagName) else { continue }

            if match.range.location > cursor {
                let textChunk = nsLine.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let curStyle = styleStack.last?.style ?? baseStyle
                runs.append(contentsOf: parseInlineMarkdown(textChunk, baseStyle: curStyle))
            }

            if isClosing {
                // 弹出栈顶起最近匹配的同名标签
                if let idx = styleStack.lastIndex(where: { $0.tag == tagName }), idx > 0 {
                    styleStack.remove(at: idx)
                }
            } else {
                let parentStyle = styleStack.last?.style ?? baseStyle
                let nextStyle = applyHTMLTag(tagName, attributes: attrString, onto: parentStyle, baseFontSize: baseFontSize)
                styleStack.append((tagName, nextStyle))
            }

            cursor = match.range.location + match.range.length
        }

        if cursor < nsLine.length {
            let tail = nsLine.substring(from: cursor)
            let curStyle = styleStack.last?.style ?? baseStyle
            runs.append(contentsOf: parseInlineMarkdown(tail, baseStyle: curStyle))
        }

        return mergeAdjacentRuns(runs)
    }

    private static func applyHTMLTag(
        _ tag: String,
        attributes rawAttrs: String,
        onto parent: RichTextStyle,
        baseFontSize: Double
    ) -> RichTextStyle {
        var next = parent
        let attrs = parseHTMLAttributes(rawAttrs)

        switch tag {
        case "b", "strong":
            next.bold = true
        case "i", "em":
            next.italic = true
        case "u":
            next.underline = true
        case "s", "del":
            next.strikethrough = true
        case "code":
            next.code = true
        case "small":
            let cur = next.fontSize ?? baseFontSize
            next.fontSize = max(9, cur - 2.0)
        case "big":
            let cur = next.fontSize ?? baseFontSize
            next.fontSize = min(36, cur + 3.0)
        case "mark":
            next.backgroundHex = "#FACC15"
            if next.colorHex == nil {
                next.colorHex = "#FEF08A"
            }
        case "font":
            if let col = attrs["color"], let hex = normalizeColor(col) {
                next.colorHex = hex
            }
            if let sz = attrs["size"] {
                let clean = sz.trimmingCharacters(in: .whitespacesAndNewlines)
                let htmlSizeMap: [String: Double] = [
                    "1": 10, "2": 11.5, "3": 13, "4": 15.5, "5": 18, "6": 22, "7": 26,
                ]
                if let mapped = htmlSizeMap[clean] {
                    next.fontSize = mapped
                } else if let parsed = parseFontSize(clean, baseFontSize: baseFontSize) {
                    next.fontSize = parsed
                }
            }
        case "span":
            break
        default:
            break
        }

        // 所有支持标签均允许附带 style="..." 覆盖颜色/背景/字号/字形
        if let styleAttr = attrs["style"] {
            applyInlineCSS(styleAttr, onto: &next, baseFontSize: baseFontSize)
        }
        return next
    }

    private static func parseHTMLAttributes(_ raw: String) -> [String: String] {
        var map: [String: String] = [:]
        let pattern = #"([a-zA-Z_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return map }
        let nsRaw = raw as NSString
        for match in regex.matches(in: raw, range: NSRange(location: 0, length: nsRaw.length)) {
            let key = nsRaw.substring(with: match.range(at: 1)).lowercased()
            let val: String
            if match.range(at: 2).location != NSNotFound {
                val = nsRaw.substring(with: match.range(at: 2))
            } else if match.range(at: 3).location != NSNotFound {
                val = nsRaw.substring(with: match.range(at: 3))
            } else if match.range(at: 4).location != NSNotFound {
                val = nsRaw.substring(with: match.range(at: 4))
            } else {
                continue
            }
            map[key] = val
        }
        return map
    }

    private static func applyInlineCSS(_ css: String, onto style: inout RichTextStyle, baseFontSize: Double) {
        let decls = css.split(separator: ";")
        for decl in decls {
            guard let colon = decl.firstIndex(of: ":") else { continue }
            let prop = decl[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let val = decl[decl.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            switch prop {
            case "color":
                if let hex = normalizeColor(val) { style.colorHex = hex }
            case "background", "background-color":
                if let hex = normalizeColor(val) { style.backgroundHex = hex }
            case "font-size":
                if let sz = parseFontSize(val, baseFontSize: baseFontSize) { style.fontSize = sz }
            case "font-weight":
                let lv = val.lowercased()
                if lv == "bold" || lv == "bolder" || (Int(lv) ?? 0) >= 600 {
                    style.bold = true
                }
            case "font-style":
                if val.lowercased() == "italic" || val.lowercased() == "oblique" {
                    style.italic = true
                }
            case "text-decoration", "text-decoration-line":
                let lv = val.lowercased()
                if lv.contains("underline") { style.underline = true }
                if lv.contains("line-through") { style.strikethrough = true }
            default:
                break
            }
        }
    }

    /// 在纯文本片段中叠加解析行内 Markdown（`` `code` ``、`$math$`、`**bold**`、`~~strike~~`、`*italic*`）。
    private static func parseInlineMarkdown(_ text: String, baseStyle: RichTextStyle) -> [RichTextRun] {
        guard !text.isEmpty else { return [] }
        if baseStyle.code {
            return [RichTextRun(text: text, style: baseStyle)]
        }

        let pattern = #"`([^`]+)`|\$([^\s\$](?:[^\$]*[^\s\$])?)\$|\*\*([^\*]+)\*\*|~~([^~]+)~~|\*([^\*\n]+)\*"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return [RichTextRun(text: text, style: baseStyle)]
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        guard !matches.isEmpty else {
            return [RichTextRun(text: text, style: baseStyle)]
        }

        var runs: [RichTextRun] = []
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                runs.append(RichTextRun(text: plain, style: baseStyle))
            }

            var styled = baseStyle
            let inner: String
            if match.range(at: 1).location != NSNotFound {
                inner = nsText.substring(with: match.range(at: 1))
                styled.code = true
            } else if match.range(at: 2).location != NSNotFound {
                let rawFormula = nsText.substring(with: match.range(at: 2))
                if let unicode = MathFormulaParser.inlineUnicodeIfSimple(rawFormula) {
                    inner = unicode
                    styled.italic = true
                } else {
                    // 含复杂结构的行内公式保底原样保留
                    inner = nsText.substring(with: match.range)
                }
            } else if match.range(at: 3).location != NSNotFound {
                inner = nsText.substring(with: match.range(at: 3))
                styled.bold = true
            } else if match.range(at: 4).location != NSNotFound {
                inner = nsText.substring(with: match.range(at: 4))
                styled.strikethrough = true
            } else {
                inner = nsText.substring(with: match.range(at: 5))
                styled.italic = true
            }
            runs.append(RichTextRun(text: inner, style: styled))
            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            runs.append(RichTextRun(text: tail, style: baseStyle))
        }
        return runs
    }

    private static func mergeAdjacentRuns(_ runs: [RichTextRun]) -> [RichTextRun] {
        var merged: [RichTextRun] = []
        for run in runs where !run.text.isEmpty {
            if let last = merged.last, last.style == run.style {
                merged[merged.count - 1].text += run.text
            } else {
                merged.append(run)
            }
        }
        return merged
    }
}
