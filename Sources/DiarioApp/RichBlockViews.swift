import AppKit
import DiarioCore
import SwiftUI

/// 原生暗黑玻璃 GFM Markdown 表格渲染视图（单元格支持行内代码/HTML 颜色/自由划选复制，宽表支持横向滚动）。
public struct MarkdownTableRenderedView: View {
    let table: MarkdownTable
    let theme: DiarioTheme
    let accentHex: String
    var fontSize: CGFloat = 12

    public init(
        table: MarkdownTable,
        theme: DiarioTheme,
        accentHex: String,
        fontSize: CGFloat = 12
    ) {
        self.table = table
        self.theme = theme
        self.accentHex = accentHex
        self.fontSize = fontSize
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                // 表头行
                GridRow {
                    ForEach(Array(table.headers.enumerated()), id: \.offset) { colIdx, header in
                        tableCell(
                            text: header,
                            alignment: alignment(for: colIdx),
                            isHeader: true,
                            isLastCol: colIdx == table.headers.count - 1
                        )
                    }
                }
                .background(Color.white.opacity(0.065))

                // 数据行
                ForEach(Array(table.rows.enumerated()), id: \.offset) { rowIdx, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { colIdx, cell in
                            tableCell(
                                text: cell,
                                alignment: alignment(for: colIdx),
                                isHeader: false,
                                isLastCol: colIdx == table.headers.count - 1
                            )
                        }
                    }
                    .background(rowIdx % 2 == 1 ? Color.white.opacity(0.025) : Color.clear)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(theme.borderSubtle)
                            .frame(height: 1)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(theme.borderMedium, lineWidth: 1)
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func alignment(for colIdx: Int) -> Alignment {
        guard colIdx < table.alignments.count else { return .leading }
        switch table.alignments[colIdx] {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    private func tableCell(text: String, alignment: Alignment, isHeader: Bool, isLastCol: Bool) -> some View {
        SelectableMarkdownTextView(
            text: text.isEmpty ? " " : text,
            accentHex: accentHex,
            fontSize: fontSize,
            fontWeight: isHeader ? .semibold : .regular,
            parseMarkdown: true
        )
        .frame(minWidth: 72, maxWidth: 260, alignment: alignment)
        .padding(.horizontal, 9)
        .padding(.vertical, isHeader ? 7 : 6)
        .overlay(alignment: .trailing) {
            if !isLastCol {
                Rectangle()
                    .fill(theme.borderSubtle)
                    .frame(width: 1)
            }
        }
    }
}

/// 原生 LaTeX 数学公式二维排版视图（零 WebView，衬线数学字体 + 分数线 + 根号 + 上下标 + 自适应括号）。
public struct MathFormulaRenderedView: View {
    let formula: String
    let theme: DiarioTheme
    var fontSize: CGFloat = 15

    @State private var isHovered = false
    @State private var copied = false

    public init(formula: String, theme: DiarioTheme, fontSize: CGFloat = 15) {
        self.formula = formula
        self.theme = theme
        self.fontSize = fontSize
    }

    public var body: some View {
        let ast = MathFormulaParser.parse(formula)

        ZStack(alignment: .topTrailing) {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 0) {
                    Spacer(minLength: 0)
                    MathNodeView(node: ast, fontSize: fontSize, color: theme.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                    Spacer(minLength: 0)
                }
                .frame(minWidth: 160)
            }
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.045)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))

            if isHovered || copied {
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(formula, forType: .string)
                    copied = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(1200))
                        copied = false
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5))
                        Text(copied ? "已复制" : "TeX")
                            .font(.system(size: 10, weight: .medium))
                    }
                    .foregroundStyle(copied ? theme.success : theme.textMuted)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .padding(6)
                .help("复制 LaTeX 公式源码")
            }
        }
        .onHover { isHovered = $0 }
    }
}

/// 递归渲染 `MathNode` 抽象语法树。
private struct MathNodeView: View {
    let node: MathNode
    let fontSize: CGFloat
    let color: Color

    var body: some View {
        switch node {
        case .sequence(let items):
            HStack(alignment: .center, spacing: 1) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, child in
                    MathNodeView(node: child, fontSize: fontSize, color: color)
                }
            }

        case .identifier(let s):
            Text(s)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .italic()
                .foregroundStyle(color)
                .fixedSize()

        case .number(let s):
            Text(s)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .foregroundStyle(color)
                .fixedSize()

        case .text(let s, let bold):
            Text(s)
                .font(.system(size: fontSize, weight: bold ? .bold : .regular, design: .serif))
                .foregroundStyle(color)
                .fixedSize()

        case .operatorSymbol(let op):
            Text(op)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .foregroundStyle(color.opacity(0.92))
                .padding(.horizontal, max(2.5, fontSize * 0.22))
                .fixedSize()

        case .punctuation(let p):
            Text(p)
                .font(.system(size: fontSize, weight: .regular, design: .serif))
                .foregroundStyle(color)
                .padding(.trailing, max(2.5, fontSize * 0.2))
                .fixedSize()

        case .space(let pt):
            Spacer()
                .frame(width: CGFloat(pt))

        case .fraction(let num, let den):
            let subSize = max(10, fontSize * 0.88)
            VStack(spacing: 2.5) {
                MathNodeView(node: num, fontSize: subSize, color: color)
                    .padding(.horizontal, 4)
                Rectangle()
                    .fill(color.opacity(0.85))
                    .frame(height: 1)
                MathNodeView(node: den, fontSize: subSize, color: color)
                    .padding(.horizontal, 4)
            }
            .fixedSize()
            .padding(.horizontal, 3)

        case .sqrt(let optIndex, let radicand):
            HStack(alignment: .center, spacing: 0) {
                if let optIndex {
                    MathNodeView(node: optIndex, fontSize: max(8, fontSize * 0.6), color: color)
                        .offset(x: 3, y: -fontSize * 0.28)
                }
                Text("√")
                    .font(.system(size: hasTallStructure(radicand) ? fontSize * 1.45 : fontSize * 1.12, weight: .light, design: .serif))
                    .foregroundStyle(color)
                MathNodeView(node: radicand, fontSize: fontSize, color: color)
                    .padding(.horizontal, 3)
                    .padding(.top, 2)
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(color.opacity(0.85))
                            .frame(height: 1)
                    }
            }
            .fixedSize()

        case .script(let base, let sub, let sup):
            let scriptSize = max(9, fontSize * 0.72)
            HStack(alignment: .center, spacing: 0.5) {
                MathNodeView(node: base, fontSize: fontSize, color: color)
                VStack(alignment: .leading, spacing: 0) {
                    if let sup {
                        MathNodeView(node: sup, fontSize: scriptSize, color: color)
                            .offset(y: -fontSize * 0.16)
                    }
                    if let sub {
                        MathNodeView(node: sub, fontSize: scriptSize, color: color)
                            .offset(y: fontSize * 0.14)
                    }
                }
            }
            .fixedSize()

        case .bigOperator(let sym, let sub, let sup):
            let limitSize = max(9, fontSize * 0.68)
            VStack(spacing: 1) {
                if let sup {
                    MathNodeView(node: sup, fontSize: limitSize, color: color)
                }
                Text(sym)
                    .font(.system(size: sym == "lim" ? fontSize : fontSize * 1.45, weight: .regular, design: .serif))
                    .foregroundStyle(color)
                if let sub {
                    MathNodeView(node: sub, fontSize: limitSize, color: color)
                }
            }
            .fixedSize()
            .padding(.horizontal, 3)

        case .delimited(let open, let close, let body):
            let tall = hasTallStructure(body)
            let delimFontSize: CGFloat = tall ? fontSize * 1.75 : fontSize * 1.05
            let delimWeight: Font.Weight = tall ? .ultraLight : .regular
            HStack(alignment: .center, spacing: 1) {
                if !open.isEmpty {
                    Text(open)
                        .font(.system(size: delimFontSize, weight: delimWeight, design: .serif))
                        .foregroundStyle(color.opacity(0.92))
                        .fixedSize()
                }
                MathNodeView(node: body, fontSize: fontSize, color: color)
                if !close.isEmpty {
                    Text(close)
                        .font(.system(size: delimFontSize, weight: delimWeight, design: .serif))
                        .foregroundStyle(color.opacity(0.92))
                        .fixedSize()
                }
            }
            .fixedSize()
        }
    }

    private func hasTallStructure(_ n: MathNode) -> Bool {
        switch n {
        case .fraction, .bigOperator:
            return true
        case .sqrt(_, let r):
            return hasTallStructure(r)
        case .delimited(_, _, let b):
            return hasTallStructure(b)
        case .script(let base, _, _):
            return hasTallStructure(base)
        case .sequence(let arr):
            return arr.contains { hasTallStructure($0) }
        default:
            return false
        }
    }
}
