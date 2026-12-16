import Foundation

/// Diario 核心领域错误类型，所有存储与解析失败均附带可读上下文。
public enum DiarioError: Error, LocalizedError, Sendable, Equatable {
    case invalidInput(String)
    case notFound(String)
    case conflict(String)
    case database(String)
    case io(String)

    public var errorDescription: String? {
        switch self {
        case .invalidInput(let msg): return msg
        case .notFound(let msg): return msg
        case .conflict(let msg): return msg
        case .database(let msg): return msg
        case .io(let msg): return msg
        }
    }
}

/// 纯日期（YYYY-MM-DD）工具集合，严格使用本机时区，避免 UTC 跨天偏差。
public enum DateStamp {
    /// 获取指定时间对应的本地纯日期字符串。
    public static func string(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    /// 返回今天（本地时区）的纯日期字符串。
    public static func today(calendar: Calendar = .current) -> String {
        string(from: Date(), calendar: calendar)
    }

    /// 将 YYYY-MM-DD 解析为本地时区当天零点 Date。
    public static func date(from stamp: String, calendar: Calendar = .current) -> Date? {
        let trimmed = stamp.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 10 else { return nil }
        let parts = trimmed.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d)
        else { return nil }

        var comps = DateComponents()
        comps.calendar = calendar
        comps.timeZone = calendar.timeZone
        comps.year = y
        comps.month = m
        comps.day = d
        guard let dt = calendar.date(from: comps) else { return nil }
        // 反向校验防止 2026-02-30 被 Calendar 自动溢出进 3 月
        let check = calendar.dateComponents([.year, .month, .day], from: dt)
        guard check.year == y, check.month == m, check.day == d else { return nil }
        return dt
    }

    /// 校验并规范化纯日期输入（空串允许表示清空，非空必须为合法 YYYY-MM-DD）。
    public static func validateOptional(_ raw: String) throws -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        guard date(from: s) != nil else {
            throw DiarioError.invalidInput("无效日期格式（需 YYYY-MM-DD）：\(raw)")
        }
        return s
    }

    /// 增减天数并返回新的纯日期字符串。
    public static func addingDays(_ days: Int, to stamp: String, calendar: Calendar = .current) -> String? {
        guard let base = date(from: stamp, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: base)
        else { return nil }
        return string(from: moved, calendar: calendar)
    }

    /// 计算两个纯日期的包含式跨天日数（同一天=1，跨两天=2）。
    public static func inclusiveDaySpan(from start: String, to end: String, calendar: Calendar = .current) -> Int {
        guard !start.isEmpty, !end.isEmpty,
              let d1 = date(from: start, calendar: calendar),
              let d2 = date(from: end, calendar: calendar)
        else { return 1 }
        let diff = calendar.dateComponents([.day], from: d1, to: d2).day ?? 0
        return max(1, diff + 1)
    }

    /// 返回本地中文周几标签（周一..周日）。
    public static func weekdayLabel(for stamp: String, calendar: Calendar = .current) -> String {
        guard let dt = date(from: stamp, calendar: calendar) else { return "" }
        let weekday = calendar.component(.weekday, from: dt) // 1=Sun .. 7=Sat
        switch weekday {
        case 1: return "周日"
        case 2: return "周一"
        case 3: return "周二"
        case 4: return "周三"
        case 5: return "周四"
        case 6: return "周五"
        case 7: return "周六"
        default: return ""
        }
    }

    /// 返回本周一（本地时区，周一为一周起始）到周日的纯日期边界。
    public static func weekBounds(around stamp: String, calendar: Calendar = .current) -> (start: String, end: String) {
        guard let dt = date(from: stamp, calendar: calendar) else { return (stamp, stamp) }
        let wd = calendar.component(.weekday, from: dt) // 1=Sun, 2=Mon .. 7=Sat
        let offsetToMon = (wd == 1) ? -6 : (2 - wd)
        let start = addingDays(offsetToMon, to: stamp, calendar: calendar) ?? stamp
        let end = addingDays(6, to: start, calendar: calendar) ?? stamp
        return (start, end)
    }

    /// 返回所在月份的月初与月末纯日期边界。
    public static func monthBounds(around stamp: String, calendar: Calendar = .current) -> (start: String, end: String) {
        guard let dt = date(from: stamp, calendar: calendar),
              let range = calendar.range(of: .day, in: .month, for: dt)
        else { return (stamp, stamp) }
        let comps = calendar.dateComponents([.year, .month], from: dt)
        let y = comps.year ?? 1970
        let m = comps.month ?? 1
        let start = String(format: "%04d-%02d-01", y, m)
        let end = String(format: "%04d-%02d-%02d", y, m, range.count)
        return (start, end)
    }
}

/// 任务优先级（三档：高 / 中 / 无）。
public enum TaskPriority: String, Codable, Sendable, CaseIterable, Hashable {
    case high
    case med
    case none

    /// 分组标题简洁中文（遵循定稿：仅写「高 / 中 / 无」）。
    public var shortLabel: String {
        switch self {
        case .high: return "高"
        case .med: return "中"
        case .none: return "无"
        }
    }

    /// 从常见中英文写法解析优先级。
    public static func parse(_ raw: String) -> TaskPriority? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "high", "高", "h", "1": return .high
        case "med", "medium", "中", "m", "2": return .med
        case "none", "low", "无", "低", "n", "3", "": return TaskPriority.none
        default: return nil
        }
    }
}

/// 任务推导状态（不单独落库，由时间戳推导）。
public enum TaskStatus: String, Codable, Sendable, CaseIterable, Hashable {
    case todo
    case doing
    case done

    public var label: String {
        switch self {
        case .todo: return "待办"
        case .doing: return "正在做"
        case .done: return "已完成"
        }
    }
}

/// 列表与拖拽分组标识（正在做 + 高/中/无三档待办）。
public enum BoardGroup: String, Codable, Sendable, CaseIterable, Hashable {
    case doing
    case high
    case med
    case none

    public var title: String {
        switch self {
        case .doing: return "正在做"
        case .high: return "高"
        case .med: return "中"
        case .none: return "无"
        }
    }
}

/// 扁平项目实体（无层级，支持自由色与 emoji/短文字徽标）。
public struct Project: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var name: String
    public var color: String
    public var icon: String
    public var taskCount: Int

    public init(id: Int64, name: String, color: String = "", icon: String = "", taskCount: Int = 0) {
        self.id = id
        self.name = name
        self.color = color
        self.icon = icon
        self.taskCount = taskCount
    }

    /// 徽标显示文本：优先自定义 icon，留空则取项目名前三个字符（Unicode 字符安全截断）。
    public var badgeText: String {
        let trimmed = icon.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return String(name.prefix(3))
    }

    /// 判断徽标是否为纯 Emoji（用于无底色放大展示）。
    public var isEmojiBadge: Bool {
        let s = badgeText
        guard !s.isEmpty, s.count <= 2 else { return false }
        return s.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.properties.isEmoji }
            && !s.unicodeScalars.contains { $0.isASCII && ($0.properties.isAlphabetic || CharacterSet.decimalDigits.contains($0)) }
    }
}

/// 自由标签实体（支持 key:value 写法按前缀分组）。
public struct Tag: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var name: String
    public var color: String
    public var taskCount: Int

    public init(id: Int64, name: String, color: String = "", taskCount: Int = 0) {
        self.id = id
        self.name = name
        self.color = color
        self.taskCount = taskCount
    }

    /// 若符合 `key:value` 返回分组键，否则返回 nil（归入未分组标签）。
    public var groupKey: String? {
        guard let idx = name.firstIndex(of: ":"), idx != name.startIndex else { return nil }
        let key = String(name[..<idx]).trimmingCharacters(in: .whitespaces)
        return key.isEmpty ? nil : key
    }

    /// 组内短显示值（有冒号时返回冒号后的部分）。
    public var groupValue: String {
        guard let idx = name.firstIndex(of: ":") else { return name }
        let rest = String(name[name.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? name : rest
    }
}

/// 任务内子任务检查清单项（支持可选描述与子任务专属附图）。
public struct Subtask: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var taskID: Int64
    public var title: String
    public var note: String
    public var done: Bool
    public var sort: Int
    public var attachments: [TaskAttachment]

    public init(
        id: Int64,
        taskID: Int64,
        title: String,
        note: String = "",
        done: Bool = false,
        sort: Int = 0,
        attachments: [TaskAttachment] = []
    ) {
        self.id = id
        self.taskID = taskID
        self.title = title
        self.note = note
        self.done = done
        self.sort = sort
        self.attachments = attachments
    }

    /// 是否包含可选描述文本或子任务附图（决定只读态是否可点展开）。
    public var hasDetail: Bool {
        !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty
    }
}

/// 任务或子任务本地图片附件元数据（文件存于数据库同级 attachments/ 目录；subtaskID 为空表示普通备注附图）。
public struct TaskAttachment: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var taskID: Int64
    public var subtaskID: Int64?
    public var filename: String
    public var originalName: String
    public var createdAt: String
    public var sort: Int

    public init(
        id: Int64,
        taskID: Int64,
        subtaskID: Int64? = nil,
        filename: String,
        originalName: String,
        createdAt: String,
        sort: Int = 0
    ) {
        self.id = id
        self.taskID = taskID
        self.subtaskID = subtaskID
        self.filename = filename
        self.originalName = originalName
        self.createdAt = createdAt
        self.sort = sort
    }
}

/// 任务完整领域模型。
public struct TaskItem: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var title: String
    public var priority: TaskPriority
    public var projectID: Int64?
    public var projectName: String
    public var projectColor: String
    public var projectIcon: String
    public var tags: [Tag]
    public var subtasks: [Subtask]
    public var attachments: [TaskAttachment]
    public var note: String
    public var created: String
    public var started: String
    public var ended: String
    public var doneAt: String
    public var sort: Int
    public var deleted: Bool

    public init(
        id: Int64,
        title: String,
        priority: TaskPriority = .none,
        projectID: Int64? = nil,
        projectName: String = "",
        projectColor: String = "",
        projectIcon: String = "",
        tags: [Tag] = [],
        subtasks: [Subtask] = [],
        attachments: [TaskAttachment] = [],
        note: String = "",
        created: String = "",
        started: String = "",
        ended: String = "",
        doneAt: String = "",
        sort: Int = 0,
        deleted: Bool = false
    ) {
        self.id = id
        self.title = title
        self.priority = priority
        self.projectID = projectID
        self.projectName = projectName
        self.projectColor = projectColor
        self.projectIcon = projectIcon
        self.tags = tags
        self.subtasks = subtasks
        self.attachments = attachments
        self.note = note
        self.created = created
        self.started = started
        self.ended = ended
        self.doneAt = doneAt
        self.sort = sort
        self.deleted = deleted
    }

    /// 由时间戳推导任务状态（done_at -> done；started <= today -> doing；其余 -> todo）。
    public func status(asOf today: String = DateStamp.today()) -> TaskStatus {
        if !doneAt.isEmpty { return .done }
        if !started.isEmpty && started <= today { return .doing }
        return .todo
    }

    /// 是否存在未来开始日期（显示 ⏳ 待开始）。
    public func isFutureStart(asOf today: String = DateStamp.today()) -> Bool {
        doneAt.isEmpty && !started.isEmpty && started > today
    }

    /// 是否已过截止日期且尚未完成（显示红标 ⏱）。
    public func isOverdue(asOf today: String = DateStamp.today()) -> Bool {
        doneAt.isEmpty && !ended.isEmpty && ended < today
    }

    /// 图片附件总数（备注附图 + 各子任务附图）。
    public var totalAttachmentCount: Int {
        attachments.count + subtasks.reduce(0) { $0 + $1.attachments.count }
    }

    /// 总览按天归属日期：优先级 完成日 done_at > 开始日 started > 记录日 created。
    public var primaryArchiveDate: String {
        if !doneAt.isEmpty { return doneAt }
        if !started.isEmpty { return started }
        return created
    }

    /// 跨天跨度（从开始日到完成日或今天，无开始日则为 1）。
    public func spanDays(asOf today: String = DateStamp.today()) -> Int {
        guard !started.isEmpty else { return 1 }
        let endStamp = !doneAt.isEmpty ? doneAt : (started <= today ? today : started)
        return DateStamp.inclusiveDaySpan(from: started, to: endStamp)
    }

    /// 待办页分组归属（仅用于未完成任务）。
    public func boardGroup(asOf today: String = DateStamp.today()) -> BoardGroup {
        if status(asOf: today) == .doing { return .doing }
        switch priority {
        case .high: return .high
        case .med: return .med
        case .none: return .none
        }
    }

    /// 已完成子任务数。
    public var completedSubtaskCount: Int {
        subtasks.reduce(0) { $0 + ($1.done ? 1 : 0) }
    }
}

/// 三态字段变更，明确区分“保持不变 / 设为新值 / 清空”。
public enum FieldChange<Value: Sendable & Equatable>: Sendable, Equatable {
    case unchanged
    case set(Value)
    case clear
}

/// 单条任务增量补丁（created 全局不可改，故不提供）。
public struct TaskPatch: Sendable, Equatable {
    public var title: String?
    public var priority: TaskPriority?
    public var projectName: FieldChange<String>
    public var tags: [String]?
    public var note: String?
    public var started: FieldChange<String>
    public var ended: FieldChange<String>
    public var doneAt: FieldChange<String>

    public init(
        title: String? = nil,
        priority: TaskPriority? = nil,
        projectName: FieldChange<String> = .unchanged,
        tags: [String]? = nil,
        note: String? = nil,
        started: FieldChange<String> = .unchanged,
        ended: FieldChange<String> = .unchanged,
        doneAt: FieldChange<String> = .unchanged
    ) {
        self.title = title
        self.priority = priority
        self.projectName = projectName
        self.tags = tags
        self.note = note
        self.started = started
        self.ended = ended
        self.doneAt = doneAt
    }
}

/// 批量编辑中标签的三种操作模式。
public enum BatchTagMode: String, Codable, Sendable {
    case unchanged
    case add
    case remove
    case replace
}

/// 批量编辑请求（填了才改，留空不动；不含标题/备注/创建时间）。
public struct BatchEditPatch: Sendable, Equatable {
    public var priority: TaskPriority?
    public var projectName: FieldChange<String>
    public var tagMode: BatchTagMode
    public var tags: [String]
    public var started: FieldChange<String>
    public var ended: FieldChange<String>
    public var doneAt: FieldChange<String>

    public init(
        priority: TaskPriority? = nil,
        projectName: FieldChange<String> = .unchanged,
        tagMode: BatchTagMode = .unchanged,
        tags: [String] = [],
        started: FieldChange<String> = .unchanged,
        ended: FieldChange<String> = .unchanged,
        doneAt: FieldChange<String> = .unchanged
    ) {
        self.priority = priority
        self.projectName = projectName
        self.tagMode = tagMode
        self.tags = tags
        self.started = started
        self.ended = ended
        self.doneAt = doneAt
    }
}

/// 用于 6 秒撤销气泡还原的任务完整快照。
public struct TaskSnapshot: Sendable, Equatable {
    public var id: Int64
    public var priority: TaskPriority
    public var projectID: Int64?
    public var tagIDs: [Int64]
    public var started: String
    public var ended: String
    public var doneAt: String
    public var deleted: Bool

    public init(
        id: Int64,
        priority: TaskPriority,
        projectID: Int64?,
        tagIDs: [Int64],
        started: String,
        ended: String,
        doneAt: String,
        deleted: Bool
    ) {
        self.id = id
        self.priority = priority
        self.projectID = projectID
        self.tagIDs = tagIDs
        self.started = started
        self.ended = ended
        self.doneAt = doneAt
        self.deleted = deleted
    }
}

/// 结构化筛选条件（供侧边栏、搜索与保存的筛选共用）。
public struct FilterQuery: Codable, Sendable, Equatable, Hashable {
    public var project: String
    public var tag: String
    public var priority: String
    public var keyword: String

    public init(project: String = "", tag: String = "", priority: String = "", keyword: String = "") {
        self.project = project
        self.tag = tag
        self.priority = priority
        self.keyword = keyword
    }

    public var isEmpty: Bool {
        project.isEmpty && tag.isEmpty && priority.isEmpty && keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 供「保存筛选」留空名称时自动生成简明标题（上限 20 字）。
    public var autoSummary: String {
        var parts: [String] = []
        if !priority.isEmpty, let p = TaskPriority.parse(priority) { parts.append(p.shortLabel) }
        if !project.isEmpty { parts.append(project) }
        if !tag.isEmpty { parts.append("#\(tag)") }
        let kw = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        if !kw.isEmpty { parts.append(kw) }
        let joined = parts.joined(separator: " · ")
        if joined.isEmpty { return "自定义筛选" }
        return String(joined.prefix(20))
    }

    /// 判断任务是否命中当前筛选与空格分词搜索（仅匹配标题 / 项目 / 标签，不匹配备注）。
    public func matches(_ task: TaskItem) -> Bool {
        if !priority.isEmpty, let p = TaskPriority.parse(priority), task.priority != p {
            return false
        }
        if !project.isEmpty, task.projectName.caseInsensitiveCompare(project) != .orderedSame {
            return false
        }
        if !tag.isEmpty {
            let hitTag = task.tags.contains { $0.name.caseInsensitiveCompare(tag) == .orderedSame }
            if !hitTag { return false }
        }
        let tokens = keyword
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map { $0.lowercased() }
        if !tokens.isEmpty {
            let haystack = ([task.title, task.projectName] + task.tags.map(\.name))
                .joined(separator: " ")
                .lowercased()
            for token in tokens where !haystack.contains(token) {
                return false
            }
        }
        return true
    }
}

/// 保存的筛选视图实体。
public struct SavedFilter: Identifiable, Codable, Sendable, Hashable {
    public var id: Int64
    public var name: String
    public var query: FilterQuery

    public init(id: Int64, name: String, query: FilterQuery) {
        self.id = id
        self.name = name
        self.query = query
    }
}

/// 总览页时间区间选项。
public enum ReviewRange: Sendable, Equatable, Hashable {
    case today
    case week
    case month
    case all
    case custom(start: String, end: String)
}

/// 总览页按天时间线分组。
public struct ReviewDayGroup: Identifiable, Sendable, Equatable {
    public var id: String { date }
    public var date: String
    public var weekday: String
    public var tasks: [TaskItem]

    public init(date: String, weekday: String, tasks: [TaskItem]) {
        self.date = date
        self.weekday = weekday
        self.tasks = tasks
    }
}

/// 总览统计项（纯件数 + 跨天条数，绝不展示时长）。
public struct StatCountItem: Identifiable, Sendable, Equatable {
    public var id: String { name }
    public var name: String
    public var color: String
    public var icon: String
    public var totalCount: Int
    public var doneCount: Int
    public var multiDayCount: Int

    public init(name: String, color: String = "", icon: String = "", totalCount: Int, doneCount: Int, multiDayCount: Int) {
        self.name = name
        self.color = color
        self.icon = icon
        self.totalCount = totalCount
        self.doneCount = doneCount
        self.multiDayCount = multiDayCount
    }
}

/// 总览区间统计汇总。
public struct ReviewStats: Sendable, Equatable {
    public var totalCount: Int
    public var doneCount: Int
    public var doingCount: Int
    public var todoCount: Int
    public var multiDayCount: Int
    public var byProject: [StatCountItem]
    public var byTag: [StatCountItem]

    public init(
        totalCount: Int = 0,
        doneCount: Int = 0,
        doingCount: Int = 0,
        todoCount: Int = 0,
        multiDayCount: Int = 0,
        byProject: [StatCountItem] = [],
        byTag: [StatCountItem] = []
    ) {
        self.totalCount = totalCount
        self.doneCount = doneCount
        self.doingCount = doingCount
        self.todoCount = todoCount
        self.multiDayCount = multiDayCount
        self.byProject = byProject
        self.byTag = byTag
    }
}

/// 应用偏好设置（纯暗黑强调色支持任意 Hex，字号密度保留后台配置项默认 standard）。
public struct AppSettings: Codable, Sendable, Equatable {
    public static let defaultAccentHex = "#A794FF"

    public var accentColor: String
    public var pinShade: Double
    public var density: String
    public var launchAtLogin: Bool
    public var sidebarCollapsed: Bool
    public var sidebarWidth: Double
    public var quickX: Double?
    public var quickY: Double?
    public var quickW: Double?
    public var quickH: Double?
    public var pinX: Double?
    public var pinY: Double?
    public var pinW: Double?
    public var pinH: Double?
    public var pinDockedEdge: String

    public init(
        accentColor: String = AppSettings.defaultAccentHex,
        pinShade: Double = 0.54,
        density: String = "standard",
        launchAtLogin: Bool = false,
        sidebarCollapsed: Bool = false,
        sidebarWidth: Double = 248,
        quickX: Double? = nil,
        quickY: Double? = nil,
        quickW: Double? = nil,
        quickH: Double? = nil,
        pinX: Double? = nil,
        pinY: Double? = nil,
        pinW: Double? = nil,
        pinH: Double? = nil,
        pinDockedEdge: String = ""
    ) {
        self.accentColor = accentColor
        self.pinShade = pinShade
        self.density = density
        self.launchAtLogin = launchAtLogin
        self.sidebarCollapsed = sidebarCollapsed
        self.sidebarWidth = sidebarWidth
        self.quickX = quickX
        self.quickY = quickY
        self.quickW = quickW
        self.quickH = quickH
        self.pinX = pinX
        self.pinY = pinY
        self.pinW = pinW
        self.pinH = pinH
        self.pinDockedEdge = pinDockedEdge
    }

    /// 校验 Hex 颜色字符串（允许空串表示清除/默认，非空须为 `#RRGGBB`）。
    public static func validateOptionalHexColor(_ raw: String) throws -> String {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return "" }
        guard s.count == 7, s.first == "#",
              s.dropFirst().allSatisfy({ $0.isHexDigit })
        else {
            throw DiarioError.invalidInput("颜色格式无效（需 #RRGGBB）：\(raw)")
        }
        return s.uppercased()
    }
}

/// 跨进程默认路径与隔离环境辅助。
public enum DiarioPaths {
    /// 生产库默认路径（开发测试切勿直接写入）。
    public static var productionDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("io/app-data/Diario/diario-v2.db")
    }

    /// 根据数据库路径推导同级本地附图目录。
    public static func attachmentsDirectory(for databaseURL: URL) -> URL {
        databaseURL.deletingLastPathComponent().appendingPathComponent("attachments", isDirectory: true)
    }
}
