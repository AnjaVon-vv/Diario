import Foundation

/// 速记语法解析出的单条子任务草稿。
public struct ParsedSubtask: Sendable, Equatable {
    public var title: String
    public var note: String
    public var done: Bool

    public init(title: String, note: String = "", done: Bool = false) {
        self.title = title
        self.note = note
        self.done = done
    }
}

/// 输入语法解析结果（App 与 CLI 唯一共享模型）。
public struct ParsedInput: Sendable, Equatable {
    public var title: String
    public var note: String
    public var subtasks: [ParsedSubtask]
    public var project: String
    public var tags: [String]
    public var priority: TaskPriority?
    public var started: String

    public init(
        title: String,
        note: String = "",
        subtasks: [ParsedSubtask] = [],
        project: String = "",
        tags: [String] = [],
        priority: TaskPriority? = nil,
        started: String = ""
    ) {
        self.title = title
        self.note = note
        self.subtasks = subtasks
        self.project = project
        self.tags = tags
        self.priority = priority
        self.started = started
    }
}

/// 单一权威输入语法解析器：
/// - 首行解析 `¥项目`（末个生效）、`#标签`（多个，去重）、`@高/@中/@无/@低`、`&日期`（仅首个合法日期词生效）
/// - 其余行支持备注与子任务同时存在：首个复选框行（`- [ ] ` / `- [x] ` / `[] ` / `[x] `）之前的行作普通备注，复选框行及其缩进行作子任务清单与描述
/// - 根治旧版问题：已有合法 `&日期` 后不吞掉后续 `&xxx`（如 `Q&A`）；`&31号` 小月顺延到下一个含 31 号的月份；新增 `&明天`/`&后天`
public enum InputParser {
    /// 解析多行录入文本。
    public static func parse(_ raw: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedInput {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let firstLine: String
        let rawBody: String
        if let newlineIdx = normalized.firstIndex(of: "\n") {
            firstLine = String(normalized[..<newlineIdx])
            rawBody = String(normalized[normalized.index(after: newlineIdx)...])
        } else {
            firstLine = normalized
            rawBody = ""
        }
        let (note, subtasks) = parseBody(rawBody)

        let tokens = firstLine.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var titleParts: [String] = []
        var project = ""
        var tags: [String] = []
        var seenTagsLower: Set<String> = []
        var priority: TaskPriority? = nil
        var started = ""

        for token in tokens {
            if token.hasPrefix("¥"), token.count > 1 {
                project = String(token.dropFirst())
                continue
            }

            if token.hasPrefix("#"), token.count > 1 {
                let name = String(token.dropFirst())
                let key = name.lowercased()
                if seenTagsLower.insert(key).inserted {
                    tags.append(name)
                }
                continue
            }

            if token.hasPrefix("@"), token.count == 2 {
                switch token {
                case "@高":
                    priority = .high
                    continue
                case "@中":
                    priority = .med
                    continue
                case "@无", "@低":
                    priority = TaskPriority.none
                    continue
                default:
                    break
                }
            }

            // 仅当尚未解析出开始日期，且以 `&` 开头且后面匹配合法日期词时才消费；
            // 已解析出日期后的 `&xxx` 以及单词内部的 `&`（如 Q&A）一律原样留在标题中。
            if started.isEmpty, token.hasPrefix("&"), token.count > 1 {
                let expr = String(token.dropFirst())
                if let resolved = parseDateToken(expr, now: now, calendar: calendar) {
                    started = resolved
                    continue
                }
            }

            titleParts.append(token)
        }

        let title = titleParts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedInput(
            title: title,
            note: note,
            subtasks: subtasks,
            project: project,
            tags: tags,
            priority: priority,
            started: started
        )
    }

    /// 解析第 2 行起的正文：支持备注与子任务同时存在；首个复选框行（`- [ ]` / `- [x]` / `[]` / `[x]`）之前的行作备注，复选框行及其缩进描述作子任务。
    private static func parseBody(_ rawBody: String) -> (note: String, subtasks: [ParsedSubtask]) {
        guard !rawBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ("", [])
        }
        let lines = rawBody.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let firstCheckboxIdx = lines.firstIndex(where: { line in
            !line.hasPrefix("  ") && !line.hasPrefix("\t")
                && parseCheckboxLine(line.trimmingCharacters(in: .whitespaces)) != nil
        }) else {
            return (rawBody, [])
        }

        var noteLines = Array(lines[..<firstCheckboxIdx])
        while let first = noteLines.first, first.trimmingCharacters(in: .whitespaces).isEmpty {
            noteLines.removeFirst()
        }
        while let last = noteLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            noteLines.removeLast()
        }
        let note = noteLines.joined(separator: "\n")

        var items: [ParsedSubtask] = []
        var noteLinesPerItem: [[String]] = []

        for line in lines[firstCheckboxIdx...] {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if !items.isEmpty, !noteLinesPerItem[noteLinesPerItem.count - 1].isEmpty {
                    noteLinesPerItem[noteLinesPerItem.count - 1].append("")
                }
                continue
            }

            // 缩进行（≥2 空格或 Tab）归属上一条子任务的描述
            if !items.isEmpty, line.hasPrefix("  ") || line.hasPrefix("\t") {
                let dedented = stripSingleIndent(line)
                noteLinesPerItem[noteLinesPerItem.count - 1].append(dedented)
                continue
            }

            if let parsed = parseCheckboxLine(trimmed) {
                if !parsed.title.isEmpty {
                    items.append(ParsedSubtask(title: parsed.title, note: "", done: parsed.done))
                    noteLinesPerItem.append([])
                }
            } else {
                // 复选框区域内未缩进的普通行收容为未勾选子任务，避免丢字
                items.append(ParsedSubtask(title: trimmed, note: "", done: false))
                noteLinesPerItem.append([])
            }
        }

        for idx in items.indices {
            var nLines = noteLinesPerItem[idx]
            while let last = nLines.last, last.isEmpty {
                nLines.removeLast()
            }
            items[idx].note = nLines.joined(separator: "\n")
        }

        return items.isEmpty ? (rawBody, []) : (note, items)
    }

    private static func parseCheckboxLine(_ trimmed: String) -> (title: String, done: Bool)? {
        let prefixes: [(String, Bool)] = [
            ("- [x] ", true), ("- [X] ", true), ("* [x] ", true), ("* [X] ", true),
            ("- [ ] ", false), ("* [ ] ", false),
            ("- [] ", false), ("* [] ", false),
            ("[x] ", true), ("[X] ", true),
            ("[ ] ", false), ("[] ", false),
        ]
        for (prefix, done) in prefixes {
            if trimmed.hasPrefix(prefix) {
                let title = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                return (title, done)
            }
        }
        return nil
    }

    private static func stripSingleIndent(_ line: String) -> String {
        if line.hasPrefix("\t") {
            return String(line.dropFirst())
        }
        var count = 0
        var idx = line.startIndex
        while idx < line.endIndex && count < 4 && line[idx] == " " {
            idx = line.index(after: idx)
            count += 1
        }
        return String(line[idx...])
    }

    /// 解析 `&` 后的日期前缀词（后缀文字如时刻会被忽略，例如 `昨天15:00` -> 昨天；同时支持 `&YYYY-MM-DD`、`&M-D`、`&M月D日/号`）。
    static func parseDateToken(_ expr: String, now: Date, calendar: Calendar) -> String? {
        let todayStamp = DateStamp.string(from: now, calendar: calendar)

        // 0. 显式绝对日期：YYYY-MM-DD / YYYY/M/D / M-D / M/D / M月D日 / M月D号
        if let explicit = parseExplicitDate(from: expr, now: now, calendar: calendar) {
            return explicit
        }

        // 1. 相对日词（今天 / 明天 / 后天 / 昨天 / 前天）
        let relativeDays: [(prefix: String, offset: Int)] = [
            ("今天", 0),
            ("明天", 1),
            ("后天", 2),
            ("昨天", -1),
            ("前天", -2),
        ]
        for item in relativeDays where expr.hasPrefix(item.prefix) {
            return DateStamp.addingDays(item.offset, to: todayStamp, calendar: calendar)
        }

        // 2. 周X / 星期X（取从今天起最近的未来含今天；早于今天则 +7 天）
        let weekPrefixes = ["星期", "周"]
        for wp in weekPrefixes where expr.hasPrefix(wp) {
            let after = expr.dropFirst(wp.count)
            guard let ch = after.first, let targetWeekday = chineseWeekday(ch) else {
                return nil
            }
            // Calendar weekday: 1=Sun, 2=Mon .. 7=Sat；转为周一=0..周日=6 统一算偏移
            let cur = (calendar.component(.weekday, from: now) + 5) % 7
            let tgt = (targetWeekday + 5) % 7
            var delta = tgt - cur
            if delta < 0 { delta += 7 }
            return DateStamp.addingDays(delta, to: todayStamp, calendar: calendar)
        }

        // 3. N号（取从今天起最近的合法 N 号；若本月已过或本月无该日如 31 号，则顺延至下个包含该日的月份）
        if let dayNum = extractLeadingDayNumber(from: expr), (1...31).contains(dayNum) {
            let comps = calendar.dateComponents([.year, .month, .day], from: now)
            guard let curYear = comps.year, let curMonth = comps.month, let curDay = comps.day else {
                return nil
            }
            // 从本月起最多向后扫描 48 个月（覆盖闰年 2 月 29 日）
            for monthOffset in 0...48 {
                let totalMonths = (curYear * 12 + (curMonth - 1)) + monthOffset
                let y = totalMonths / 12
                let m = (totalMonths % 12) + 1
                if monthOffset == 0 && dayNum < curDay {
                    continue
                }
                let candidate = String(format: "%04d-%02d-%02d", y, m, dayNum)
                if DateStamp.date(from: candidate, calendar: calendar) != nil {
                    return candidate
                }
            }
            return nil
        }

        return nil
    }

    /// 解析中文星期字符到 Calendar.weekday（1=周日, 2=周一 .. 7=周六）。
    private static func chineseWeekday(_ ch: Character) -> Int? {
        switch ch {
        case "日", "天": return 1
        case "一": return 2
        case "二": return 3
        case "三": return 4
        case "四": return 5
        case "五": return 6
        case "六": return 7
        default: return nil
        }
    }

    /// 提取开头的 `<1..2位数字>号` 中的日号（如 `11号3点` -> 11，`32号` -> 32 后由上层范围拦截）。
    private static func extractLeadingDayNumber(from expr: String) -> Int? {
        var digits = ""
        var idx = expr.startIndex
        while idx < expr.endIndex, digits.count < 3 {
            let ch = expr[idx]
            if ch.isASCII && ch.isNumber {
                digits.append(ch)
                idx = expr.index(after: idx)
            } else {
                break
            }
        }
        guard !digits.isEmpty, idx < expr.endIndex, expr[idx] == "号" else {
            return nil
        }
        return Int(digits)
    }

    /// 解析显式公历日期：`YYYY-MM-DD`、`YYYY/M/D`、`M-D`、`M/D`、`M月D日`/`M月D号`。
    /// 避免误匹配时间段（如 `9:30-11:00`），要求段内纯 ASCII 数字且构成合法公历日期。
    private static func parseExplicitDate(from expr: String, now: Date, calendar: Calendar) -> String? {
        // 形式 A：M月D日 或 M月D号（如 12月25日、5月1号）
        if let monthIdx = expr.firstIndex(of: "月") {
            let mStr = String(expr[..<monthIdx])
            let afterMonth = expr[expr.index(after: monthIdx)...]
            if let dayEnd = afterMonth.firstIndex(where: { $0 == "日" || $0 == "号" }) {
                let dStr = String(afterMonth[..<dayEnd])
                if mStr.allSatisfy({ $0.isASCII && $0.isNumber }),
                   dStr.allSatisfy({ $0.isASCII && $0.isNumber }),
                   let m = Int(mStr), let d = Int(dStr),
                   (1...12).contains(m), (1...31).contains(d) {
                    let y = calendar.component(.year, from: now)
                    let candidate = String(format: "%04d-%02d-%02d", y, m, d)
                    return DateStamp.date(from: candidate, calendar: calendar) != nil ? candidate : nil
                }
            }
        }

        // 形式 B：YYYY-MM-DD / YYYY/M/D / M-D / M/D（整词仅由数字和单一分隔符组成）
        let sep: Character? = expr.contains("-") ? "-" : (expr.contains("/") ? "/" : nil)
        guard let sep, !expr.contains(":") else { return nil }
        let parts = expr.split(separator: sep, omittingEmptySubsequences: false).map(String.init)
        guard parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy({ $0.isASCII && $0.isNumber }) }) else {
            return nil
        }
        if parts.count == 3, parts[0].count == 4,
           let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
           (1970...2999).contains(y), (1...12).contains(m), (1...31).contains(d) {
            let candidate = String(format: "%04d-%02d-%02d", y, m, d)
            return DateStamp.date(from: candidate, calendar: calendar) != nil ? candidate : nil
        }
        if parts.count == 2,
           let m = Int(parts[0]), let d = Int(parts[1]),
           (1...12).contains(m), (1...31).contains(d) {
            let y = calendar.component(.year, from: now)
            let candidate = String(format: "%04d-%02d-%02d", y, m, d)
            return DateStamp.date(from: candidate, calendar: calendar) != nil ? candidate : nil
        }
        return nil
    }
}

/// Markdown 表格列对齐方式。
public enum MarkdownTableAlignment: Equatable, Sendable {
    case leading
    case center
    case trailing
}

/// 解析后的 GFM Markdown 表格结构。
public struct MarkdownTable: Equatable, Sendable {
    public var headers: [String]
    public var alignments: [MarkdownTableAlignment]
    public var rows: [[String]]

    public init(headers: [String], alignments: [MarkdownTableAlignment], rows: [[String]]) {
        self.headers = headers
        self.alignments = alignments
        self.rows = rows
    }
}

/// 内联 Markdown 块级混排片段（文本段、内联附图、GFM 表格与 LaTeX 数学公式块交替排列）。
public enum InlineContentSegment: Equatable, Sendable {
    case text(String)
    case image(alt: String, attachment: TaskAttachment)
    case table(MarkdownTable)
    case mathBlock(String)
}

/// Markdown 内联附图、表格与数学公式拆分工具：
/// - 拆分正文为文字段、内联图片块、GFM 表格块与 `$$...$$`/`\[...\]` 数学公式块
/// - 兜底返回正文中未引用的存量附图，确保历史数据与 CLI 添加的附图零丢失
public enum InlineMarkdownParser {
    /// 生成标准内联附图 Markdown 标签。
    public static func markdownTag(alt: String, filename: String) -> String {
        let cleanAlt = alt
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "\n", with: " ")
        return "![\(cleanAlt)](attachment:\(filename))"
    }

    /// 生成速记窗未落库前的临时内联附图占位标签。
    public static func pendingMarkdownTag(alt: String, token: String) -> String {
        let cleanAlt = alt
            .replacingOccurrences(of: "[", with: "")
            .replacingOccurrences(of: "]", with: "")
            .replacingOccurrences(of: "\n", with: " ")
        return "![\(cleanAlt)](pending:\(token))"
    }

    /// 按内联图片、Markdown 表格与数学公式块拆分正文，同时返回未被引用的兜底附图列表。
    public static func parse(
        text: String,
        attachments: [TaskAttachment]
    ) -> (segments: [InlineContentSegment], unreferenced: [TaskAttachment]) {
        guard !attachments.isEmpty else {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed.isEmpty ? [] : splitStructuredBlocks(from: text), [])
        }

        let byFilename = Dictionary(uniqueKeysWithValues: attachments.map { ($0.filename, $0) })
        let pattern = #"!\[([^\]]*)\]\(attachment:([^)\s]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return (text.isEmpty ? [] : splitStructuredBlocks(from: text), attachments)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: nsText.length))
        var segments: [InlineContentSegment] = []
        var referencedFilenames: Set<String> = []
        var cursor = 0

        for match in matches {
            let altRange = match.range(at: 1)
            let fileRange = match.range(at: 2)
            let filename = nsText.substring(with: fileRange)
            guard let att = byFilename[filename] else { continue }

            if match.range.location > cursor {
                let chunk = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                let cleaned = trimBoundaryNewlines(chunk)
                if !cleaned.isEmpty {
                    segments.append(contentsOf: splitStructuredBlocks(from: cleaned))
                }
            }

            let alt = nsText.substring(with: altRange)
            segments.append(.image(alt: alt, attachment: att))
            referencedFilenames.insert(filename)
            cursor = match.range.location + match.range.length
        }

        if cursor < nsText.length {
            let tail = nsText.substring(from: cursor)
            let cleaned = trimBoundaryNewlines(tail)
            if !cleaned.isEmpty {
                segments.append(contentsOf: splitStructuredBlocks(from: cleaned))
            }
        }

        let unreferenced = attachments.filter { !referencedFilenames.contains($0.filename) }
        return (segments, unreferenced)
    }

    /// 从纯文本块中进一步拆分 `$$...$$` / `\[...\]` 块级数学公式与 GFM Markdown 表格。
    private static func splitStructuredBlocks(from raw: String) -> [InlineContentSegment] {
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var result: [InlineContentSegment] = []
        var textBuffer: [String] = []

        func flushTextBuffer() {
            let joined = trimBoundaryNewlines(textBuffer.joined(separator: "\n"))
            if !joined.isEmpty {
                result.append(.text(joined))
            }
            textBuffer.removeAll()
        }

        var i = 0
        while i < lines.count {
            let trimmed = lines[i].trimmingCharacters(in: .whitespaces)

            // 1. 单行块级公式：$$ ... $$ 或 \[ ... \]
            if trimmed.hasPrefix("$$"), trimmed.hasSuffix("$$"), trimmed.count > 4 {
                let formula = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                if !formula.isEmpty {
                    flushTextBuffer()
                    result.append(.mathBlock(formula))
                    i += 1
                    continue
                }
            }
            if trimmed.hasPrefix(#"\["#), trimmed.hasSuffix(#"\]"#), trimmed.count > 4 {
                let formula = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                if !formula.isEmpty {
                    flushTextBuffer()
                    result.append(.mathBlock(formula))
                    i += 1
                    continue
                }
            }

            // 2. 多行块级公式：$$ ... $$ 或 \[ ... \]
            if trimmed == "$$" || trimmed == #"\["# {
                let closer = trimmed == "$$" ? "$$" : #"\]"#
                if let endIdx = ((i + 1)..<lines.count).first(where: { lines[$0].trimmingCharacters(in: .whitespaces) == closer }) {
                    let formula = lines[(i + 1)..<endIdx].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !formula.isEmpty {
                        flushTextBuffer()
                        result.append(.mathBlock(formula))
                        i = endIdx + 1
                        continue
                    }
                }
            }

            // 3. 独立成行的复杂行内公式（如整行仅含 $...$ 且含 \frac/\sqrt/\sum 等二维结构）自动升格为公式块
            if trimmed.hasPrefix("$"), trimmed.hasSuffix("$"), trimmed.count > 2, !trimmed.hasPrefix("$$") {
                let inner = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if !inner.isEmpty, !inner.contains("$"), MathFormulaParser.inlineUnicodeIfSimple(inner) == nil {
                    flushTextBuffer()
                    result.append(.mathBlock(inner))
                    i += 1
                    continue
                }
            }

            // 4. GFM Markdown 表格：表头行 + 分隔行（| --- | :---: | ---: |）+ 连续数据行
            if i + 1 < lines.count,
               let headerCells = parseTableRowCells(lines[i]),
               let alignments = parseTableSeparatorRow(lines[i + 1], expectedCols: headerCells.count) {
                flushTextBuffer()
                var rows: [[String]] = []
                var j = i + 2
                while j < lines.count {
                    let rowTrimmed = lines[j].trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowTrimmed.contains("|") { break }
                    guard var cells = parseTableRowCells(lines[j]) else { break }
                    if cells.count < headerCells.count {
                        cells.append(contentsOf: Array(repeating: "", count: headerCells.count - cells.count))
                    } else if cells.count > headerCells.count {
                        cells = Array(cells.prefix(headerCells.count))
                    }
                    rows.append(cells)
                    j += 1
                }
                result.append(.table(MarkdownTable(headers: headerCells, alignments: alignments, rows: rows)))
                i = j
                continue
            }

            textBuffer.append(lines[i])
            i += 1
        }

        flushTextBuffer()
        return result
    }

    /// 拆分一行 GFM 表格单元格，正确跳过反引号代码片段与转义 `\|`。
    private static func parseTableRowCells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }

        var raw = trimmed
        if raw.hasPrefix("|") { raw.removeFirst() }
        if raw.hasSuffix("|") && !raw.hasSuffix(#"\|"#) { raw.removeLast() }

        var cells: [String] = []
        var current = ""
        var inBackticks = false
        var escaped = false

        for ch in raw {
            if escaped {
                current.append(ch)
                escaped = false
                continue
            }
            if ch == "\\" {
                escaped = true
                continue
            }
            if ch == "`" {
                inBackticks.toggle()
                current.append(ch)
                continue
            }
            if ch == "|" && !inBackticks {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                continue
            }
            current.append(ch)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells.count >= 2 ? cells : nil
    }

    /// 校验第二行是否为合法 GFM 分隔行（每列为 `---` / `:---` / `:---:` / `---:`），并提取列对齐方式。
    private static func parseTableSeparatorRow(_ line: String, expectedCols: Int) -> [MarkdownTableAlignment]? {
        guard let cells = parseTableRowCells(line), cells.count == expectedCols else { return nil }
        var aligns: [MarkdownTableAlignment] = []
        for cell in cells {
            let s = cell.trimmingCharacters(in: .whitespaces)
            guard !s.isEmpty else { return nil }
            let leftColon = s.hasPrefix(":")
            let rightColon = s.hasSuffix(":")
            var core = s
            if leftColon { core.removeFirst() }
            if rightColon && !core.isEmpty { core.removeLast() }
            guard core.count >= 3, core.allSatisfy({ $0 == "-" }) else { return nil }
            if leftColon && rightColon {
                aligns.append(.center)
            } else if rightColon {
                aligns.append(.trailing)
            } else {
                aligns.append(.leading)
            }
        }
        return aligns
    }

    /// 删除附件时同步清理正文中的 `![...](attachment:<filename>)` 引用。
    public static func removingReference(filename: String, from text: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: filename)
        let pattern = #"[ \t]*!\[[^\]]*\]\(attachment:"# + escaped + #"\)[ \t]*\n?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        let replaced = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        return replaced.trimmingCharacters(in: .newlines)
    }

    /// 删除速记窗暂存图时同步清理正文中的 `![...](pending:<token>)` 占位。
    public static func removingPendingReference(token: String, from text: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: token)
        let pattern = #"[ \t]*!\[[^\]]*\]\(pending:"# + escaped + #"\)[ \t]*\n?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let range = NSRange(location: 0, length: (text as NSString).length)
        let replaced = regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
        return replaced.trimmingCharacters(in: .newlines)
    }

    /// 将文本中的 `(pending:<token>)` 替换为落库后的 `(attachment:<filename>)`。
    public static func replacePendingTokens(in text: String, mapping: [String: String]) -> String {
        var result = text
        for (token, filename) in mapping {
            result = result.replacingOccurrences(of: "(pending:\(token))", with: "(attachment:\(filename))")
        }
        return result
    }

    private static func trimBoundaryNewlines(_ chunk: String) -> String {
        var s = chunk
        while s.hasPrefix("\n") { s.removeFirst() }
        while s.hasSuffix("\n") { s.removeLast() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "" : s
    }
}
