import Foundation

/// 原生 LaTeX 数学表达式抽象语法树节点（零 WebView、纯 Swift 递归下降解析）。
public indirect enum MathNode: Equatable, Sendable {
    /// 顺序排列的节点序列。
    case sequence([MathNode])
    /// 变量/字母（通常斜体衬线）。
    case identifier(String)
    /// 数字常量（正体衬线）。
    case number(String)
    /// 正体文本或函数名（如 `\text{...}`、`\max`、`round`）。
    case text(String, bold: Bool = false)
    /// 二元/关系运算符（自带左右呼吸间距，如 `=`、`+`、`×`、`≤`）。
    case operatorSymbol(String)
    /// 标点符号（如 `,`、`;`、`:`）。
    case punctuation(String)
    /// 分数 `\frac{numerator}{denominator}`。
    case fraction(numerator: MathNode, denominator: MathNode)
    /// 根号 `\sqrt[index]{radicand}`。
    case sqrt(index: MathNode?, radicand: MathNode)
    /// 上下标 `base_{sub}^{sup}`。
    case script(base: MathNode, sub: MathNode?, sup: MathNode?)
    /// 自动伸缩括号 `\left( ... \right)`。
    case delimited(open: String, close: String, body: MathNode)
    /// 大型运算符（如 `\sum_{i=1}^{n}`、`\int_0^1`）。
    case bigOperator(symbol: String, sub: MathNode?, sup: MathNode?)
    /// 显式水平间距（`\,`、`\;`、`\quad` 等，单位 pt）。
    case space(Double)
}

/// 纯 Swift 递归下降 LaTeX 数学公式解析器：
/// 支持 `\frac`、`\sqrt`、上下标 `^`/`_`、`\left...\right`、`\text`/`\mathrm`/`\mathbf`、
/// 常见函数名（`\max`/`\min`/`\log`/`round` 等）、希腊字母与运算关系符。
public enum MathFormulaParser {
    private static let greekAndSymbols: [String: String] = [
        // 希腊字母（小写）
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ϵ", "varepsilon": "ε",
        "zeta": "ζ", "eta": "η", "theta": "θ", "vartheta": "ϑ", "iota": "ι", "kappa": "κ",
        "lambda": "λ", "mu": "μ", "nu": "ν", "xi": "ξ", "pi": "π", "rho": "ρ",
        "sigma": "σ", "tau": "τ", "upsilon": "υ", "phi": "ϕ", "varphi": "φ", "chi": "χ",
        "psi": "ψ", "omega": "ω",
        // 希腊字母（大写）
        "Gamma": "Γ", "Delta": "Δ", "Theta": "Θ", "Lambda": "Λ", "Xi": "Ξ", "Pi": "Π",
        "Sigma": "Σ", "Upsilon": "Υ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω",
        // 常用常量与特殊符号
        "infty": "∞", "partial": "∂", "nabla": "∇", "ell": "ℓ", "emptyset": "∅",
        "dots": "…", "ldots": "…", "cdots": "⋯", "vdots": "⋮", "ddots": "⋱",
        "forall": "∀", "exists": "∃", "neg": "¬", "angle": "∠", "degree": "°",
    ]

    private static let operatorCommands: [String: String] = [
        "times": "×", "cdot": "·", "div": "÷", "pm": "±", "mp": "∓",
        "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥", "ne": "≠", "neq": "≠",
        "approx": "≈", "equiv": "≡", "sim": "∼", "simeq": "≃", "propto": "∝",
        "to": "→", "rightarrow": "→", "leftarrow": "←", "leftrightarrow": "↔",
        "Rightarrow": "⇒", "Leftarrow": "⇐", "Leftrightarrow": "⇔", "mapsto": "↦",
        "in": "∈", "notin": "∉", "subset": "⊂", "subseteq": "⊆", "supset": "⊃", "supseteq": "⊇",
        "cup": "∪", "cap": "∩", "land": "∧", "lor": "∨", "oplus": "⊕", "otimes": "⊗",
        "mid": "∣",
    ]

    private static let bigOperators: [String: String] = [
        "sum": "∑", "prod": "∏", "int": "∫", "iint": "∬", "oint": "∮",
        "bigcup": "⋃", "bigcap": "⋂", "lim": "lim",
    ]

    private static let functionNames: Set<String> = [
        "max", "min", "log", "ln", "exp", "sin", "cos", "tan", "cot", "sec", "csc",
        "arcsin", "arccos", "arctan", "sinh", "cosh", "tanh", "arg", "det", "dim",
        "gcd", "inf", "sup", "Pr", "round", "floor", "ceil", "abs", "clamp", "sigmoid", "softmax",
    ]

    /// 解析一段 LaTeX 数学表达式为 AST。
    public static func parse(_ raw: String) -> MathNode {
        var parser = ParserState(raw)
        let nodes = parser.parseSequence(stopAt: nil)
        return simplify(nodes)
    }

    /// 供行内 `$...$` 使用的轻量 Unicode 降级文本（仅当公式不含分数/根号/大型运算符时推荐行内内嵌）。
    public static func inlineUnicodeIfSimple(_ raw: String) -> String? {
        let ast = parse(raw)
        return renderSimpleUnicode(ast)
    }

    // MARK: - 内部递归下降解析器

    private struct ParserState {
        let chars: [Character]
        var index: Int = 0

        init(_ raw: String) {
            self.chars = Array(raw)
        }

        var isAtEnd: Bool { index >= chars.count }
        var current: Character? { isAtEnd ? nil : chars[index] }

        mutating func advance() -> Character? {
            guard !isAtEnd else { return nil }
            let c = chars[index]
            index += 1
            return c
        }

        mutating func skipWhitespace() {
            while let c = current, c.isWhitespace {
                index += 1
            }
        }

        mutating func parseSequence(stopAt: Character?, stopOnRight: Bool = false) -> [MathNode] {
            var items: [MathNode] = []
            while !isAtEnd {
                skipWhitespace()
                guard let c = current else { break }
                if let stopAt, c == stopAt {
                    index += 1
                    break
                }
                if stopOnRight && peekCommand() == "right" {
                    break
                }
                if let node = parseAtomWithScripts() {
                    items.append(node)
                }
            }
            return items
        }

        private func peekCommand() -> String? {
            guard current == "\\" else { return nil }
            var i = index + 1
            guard i < chars.count else { return nil }
            if !chars[i].isLetter { return String(chars[i]) }
            var name = ""
            while i < chars.count && chars[i].isLetter {
                name.append(chars[i])
                i += 1
            }
            return name
        }

        mutating func parseAtomWithScripts() -> MathNode? {
            guard var base = parsePrimary() else { return nil }

            var sub: MathNode? = nil
            var sup: MathNode? = nil
            while true {
                skipWhitespace()
                if current == "_" {
                    index += 1
                    sub = parseScriptArgument()
                } else if current == "^" {
                    index += 1
                    sup = parseScriptArgument()
                } else {
                    break
                }
            }

            if sub != nil || sup != nil {
                if case .bigOperator(let sym, nil, nil) = base {
                    base = .bigOperator(symbol: sym, sub: sub, sup: sup)
                } else {
                    base = .script(base: base, sub: sub, sup: sup)
                }
            }
            return base
        }

        mutating func parseScriptArgument() -> MathNode {
            skipWhitespace()
            if current == "{" {
                return parseGroup()
            }
            return parsePrimary() ?? .text("")
        }

        mutating func parseGroup() -> MathNode {
            skipWhitespace()
            if current == "{" {
                index += 1
                let nodes = parseSequence(stopAt: "}")
                return simplify(nodes)
            }
            return parsePrimary() ?? .text("")
        }

        mutating func parseRawBracedText() -> String {
            skipWhitespace()
            guard current == "{" else {
                return advance().map(String.init) ?? ""
            }
            index += 1
            var depth = 1
            var out = ""
            while let c = advance() {
                if c == "{" {
                    depth += 1
                    out.append(c)
                } else if c == "}" {
                    depth -= 1
                    if depth == 0 { break }
                    out.append(c)
                } else {
                    out.append(c)
                }
            }
            return out
        }

        mutating func parseDelimiterSymbol() -> String {
            skipWhitespace()
            guard let c = current else { return "" }
            if c == "." {
                index += 1
                return ""
            }
            if c == "\\" {
                index += 1
                if let next = advance() {
                    if next == "{" || next == "}" || next == "|" { return String(next) }
                    var cmd = String(next)
                    if next.isLetter {
                        while let ch = current, ch.isLetter {
                            cmd.append(ch)
                            index += 1
                        }
                    }
                    switch cmd {
                    case "langle": return "⟨"
                    case "rangle": return "⟩"
                    case "lfloor": return "⌊"
                    case "rfloor": return "⌋"
                    case "lceil": return "⌈"
                    case "rceil": return "⌉"
                    case "lvert", "rvert": return "|"
                    case "lVert", "rVert": return "‖"
                    default: return cmd
                    }
                }
                return ""
            }
            index += 1
            return String(c)
        }

        mutating func parsePrimary() -> MathNode? {
            skipWhitespace()
            guard let c = current else { return nil }

            if c == "{" {
                return parseGroup()
            }

            if c == "\\" {
                return parseCommand()
            }

            // 数字（含小数点）
            if c.isNumber {
                var num = ""
                while let ch = current, ch.isNumber || ch == "." {
                    num.append(ch)
                    index += 1
                }
                return .number(num)
            }

            // 连续英文单词（如 effectiveScore、rawScore、round）按整体标识符/函数名保留，更符合软件/产品公式习惯
            if c.isLetter {
                var word = ""
                while let ch = current, ch.isLetter || ch == "_" {
                    // 若下划线紧跟 { 或数字/短下标则留给下标解析
                    if ch == "_" { break }
                    word.append(ch)
                    index += 1
                }
                if functionNames.contains(word) || word.count > 1 {
                    return .text(word)
                }
                return .identifier(word)
            }

            index += 1
            switch c {
            case "+", "-", "=", "<", ">":
                return .operatorSymbol(c == "-" ? "−" : String(c))
            case "*", "×":
                return .operatorSymbol("×")
            case ",", ";", ":":
                return .punctuation(String(c))
            case "(", ")", "[", "]", "|", "/":
                return .text(String(c))
            default:
                return .text(String(c))
            }
        }

        mutating func parseCommand() -> MathNode? {
            index += 1 // skip '\'
            guard let first = current else { return nil }

            // 单符号转义命令：\, \; \: \! \{ \} \% \_
            if !first.isLetter {
                index += 1
                switch first {
                case ",": return .space(3.5)
                case ";": return .space(5.5)
                case ":": return .space(4.5)
                case " ": return .space(5.0)
                case "!": return .space(0)
                case "{", "}", "%", "_", "$", "#": return .text(String(first))
                case "\\": return .space(8)
                default: return .text(String(first))
                }
            }

            var cmd = ""
            while let ch = current, ch.isLetter {
                cmd.append(ch)
                index += 1
            }

            switch cmd {
            case "frac", "dfrac", "tfrac":
                let num = parseGroup()
                let den = parseGroup()
                return .fraction(numerator: num, denominator: den)

            case "sqrt":
                skipWhitespace()
                var optIdx: MathNode? = nil
                if current == "[" {
                    index += 1
                    optIdx = simplify(parseSequence(stopAt: "]"))
                }
                let rad = parseGroup()
                return .sqrt(index: optIdx, radicand: rad)

            case "left":
                let open = parseDelimiterSymbol()
                let bodyNodes = parseSequence(stopAt: nil, stopOnRight: true)
                var close = ""
                if peekCommand() == "right" {
                    index += 6 // "\right"
                    close = parseDelimiterSymbol()
                }
                return .delimited(open: open, close: close, body: simplify(bodyNodes))

            case "right":
                _ = parseDelimiterSymbol()
                return nil

            case "text", "mathrm", "operatorname", "textrm", "mathsf", "mathtt":
                return .text(parseRawBracedText())

            case "mathbf", "textbf", "boldsymbol":
                return .text(parseRawBracedText(), bold: true)

            case "quad":
                return .space(12)
            case "qquad":
                return .space(20)

            default:
                if let big = bigOperators[cmd] {
                    return .bigOperator(symbol: big, sub: nil, sup: nil)
                }
                if let op = operatorCommands[cmd] {
                    return .operatorSymbol(op)
                }
                if let sym = greekAndSymbols[cmd] {
                    return .identifier(sym)
                }
                if functionNames.contains(cmd) {
                    return .text(cmd)
                }
                return .text(cmd)
            }
        }
    }

    private static func simplify(_ nodes: [MathNode]) -> MathNode {
        if nodes.count == 1 { return nodes[0] }
        return .sequence(nodes)
    }

    private static let supDigits: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "=": "⁼", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ",
    ]
    private static let subDigits: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "=": "₌", "(": "₍", ")": "₎",
    ]

    private static func renderSimpleUnicode(_ node: MathNode) -> String? {
        switch node {
        case .sequence(let arr):
            var out = ""
            for n in arr {
                guard let part = renderSimpleUnicode(n) else { return nil }
                out += part
            }
            return out
        case .identifier(let s), .number(let s), .text(let s, _):
            return s
        case .operatorSymbol(let s):
            return " \(s) "
        case .punctuation(let s):
            return "\(s) "
        case .space(let pt):
            return pt > 0 ? " " : ""
        case .delimited(let open, let close, let body):
            guard let inner = renderSimpleUnicode(body) else { return nil }
            return "\(open)\(inner)\(close)"
        case .script(let base, let sub, let sup):
            guard var out = renderSimpleUnicode(base) else { return nil }
            if let sub {
                guard let s = renderSimpleUnicode(sub) else { return nil }
                let mapped = s.compactMap { subDigits[$0] }
                guard mapped.count == s.count else { return nil }
                out += String(mapped)
            }
            if let sup {
                guard let s = renderSimpleUnicode(sup) else { return nil }
                let mapped = s.compactMap { supDigits[$0] }
                guard mapped.count == s.count else { return nil }
                out += String(mapped)
            }
            return out
        case .fraction, .sqrt, .bigOperator:
            return nil
        }
    }
}
