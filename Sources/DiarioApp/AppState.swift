import AppKit
import DiarioCore
import Foundation
import Observation

/// 管理页子分区（方式 A：顶部分段子区）。
public enum ManageSection: String, CaseIterable, Identifiable, Sendable {
    case projects
    case tags
    case filters
    case trash
    case settings

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .projects: return "项目"
        case .tags: return "标签"
        case .filters: return "保存的筛选"
        case .trash: return "回收站"
        case .settings: return "偏好设置"
        }
    }
}

/// 6 秒撤销条承载状态。
public struct UndoBannerState: Sendable, Equatable {
    public var message: String
    public var snapshots: [TaskSnapshot]
    public var remainingSeconds: Int
}

/// 全应用唯一内存状态中心（主窗口、速记窗与悬浮条 0ms 共享同步）。
@MainActor
@Observable
public final class DiarioAppState {
    public let store: DiarioStore
    public let isTestMode: Bool

    /// 当前连接的 SQLite 数据库路径（用于测试模式提示与排障核对）。
    public var databasePath: String { store.databaseURL.path }

    /// 全局快捷键修饰前缀（正式版 `⌥`，测试版 `⌥⇧` 避开正式版与 macOS 输入法 `⌃⌥Space` 冲突）。
    public var hotkeyPrefix: String { isTestMode ? "⌥⇧" : "⌥" }

    // 视图与导航状态
    public var selectedTab: MainNavTab = .todo
    public var selectedManageSection: ManageSection = .projects
    public var sidebarCollapsed: Bool = false
    public var sidebarWidth: CGFloat = 248

    // 数据快照
    public var allTasks: [TaskItem] = []
    public var trashTasks: [TaskItem] = []
    public var activeProjects: [Project] = []
    public var allProjects: [Project] = []
    public var activeTags: [Tag] = []
    public var allTags: [Tag] = []
    public var savedFilters: [SavedFilter] = []
    public var settings: AppSettings = AppSettings()

    // 筛选与搜索
    public var filterQuery: FilterQuery = FilterQuery()
    public var selectedFilterID: Int64? = nil
    public var searchFocusTrigger: Int = 0

    // 行内展开与键盘焦点
    public var expandedTaskID: Int64? = nil
    public var focusedTaskID: Int64? = nil

    // 批量操作与 6 秒撤销
    public var batchMode: Bool = false
    public var selectedBatchIDs: Set<Int64> = []
    public var showBatchEditSheet: Bool = false
    public var undoBanner: UndoBannerState? = nil

    // 总览时间线状态
    public var reviewRange: ReviewRange = .week
    public var customStartDate: String = DateStamp.today()
    public var customEndDate: String = DateStamp.today()
    public var reviewStatsExpanded: Bool = false
    public var reviewStatProjectFilter: String? = nil
    public var reviewStatTagFilter: String? = nil
    public var reviewDayGroups: [ReviewDayGroup] = []
    public var reviewStats: ReviewStats = ReviewStats()

    // 弹层与全局提示
    public var showComposerSheet: Bool = false
    public var lightboxAttachment: TaskAttachment? = nil
    public var errorMessage: String? = nil

    private var dbObserver: NSObjectProtocol?
    private var undoCountdownTask: Task<Void, Never>?

    public init(store: DiarioStore, isTestMode: Bool = false) {
        self.store = store
        self.isTestMode = isTestMode
        loadInitial()
        observeExternalChanges()
    }

    public var theme: DiarioTheme {
        DiarioTheme(accentHex: settings.accentColor, density: settings.density)
    }

    /// 待办页当前「正在做」任务（不受筛选影响时供菜单栏与悬浮条展示）。
    public var doingTasksUnfiltered: [TaskItem] {
        let today = DateStamp.today()
        return allTasks.filter { $0.status(asOf: today) == .doing }
    }

    /// 侧边栏「待办」红点/计数（全部未完成任务条数）。
    public var unfinishedCount: Int {
        let today = DateStamp.today()
        return allTasks.filter { $0.status(asOf: today) != .done }.count
    }

    /// 经当前侧边栏筛选与搜索过滤后的待办页分组任务。
    public func todoTasks(in group: BoardGroup) -> [TaskItem] {
        let today = DateStamp.today()
        return allTasks.filter { task in
            task.status(asOf: today) != .done
                && task.boardGroup(asOf: today) == group
                && filterQuery.matches(task)
        }
    }

    /// 当前激活视图内可见的任务 ID 顺序（供 j/k / ↑↓ 键盘导航使用，切视图不串台）。
    public var visibleOrderedTaskIDs: [Int64] {
        switch selectedTab {
        case .todo:
            return BoardGroup.allCases.flatMap { todoTasks(in: $0).map(\.id) }
        case .review:
            return reviewDayGroups.flatMap { $0.tasks.map(\.id) }
        case .manage:
            return []
        }
    }

    // MARK: - 数据加载与跨进程监听

    private func loadInitial() {
        do {
            let loaded = try store.loadSettings()
            self.settings = loaded
            self.sidebarCollapsed = loaded.sidebarCollapsed
            self.sidebarWidth = CGFloat(loaded.sidebarWidth)
        } catch {
            self.errorMessage = error.localizedDescription
        }
        reloadAll()
    }

    private func observeExternalChanges() {
        dbObserver = ChangeNotifier.observeDatabaseChanged(databaseURL: store.databaseURL) { [weak self] in
            Task { @MainActor [weak self] in
                self?.reloadAll()
            }
        }
    }

    /// 全量刷新内存数据（同步更新待办、总览、管理页元数据）。
    public func reloadAll() {
        do {
            let today = DateStamp.today()
            self.allTasks = try store.listTasks(asOf: today)
            self.trashTasks = try store.listTrash()
            self.activeProjects = try store.activeProjects()
            self.allProjects = try store.allProjects()
            self.activeTags = try store.activeTags()
            self.allTags = try store.allTags()
            self.savedFilters = try store.listFilters()
            self.settings = try store.loadSettings()
            refreshReview()
            // 清理已不存在的选中 ID
            let validIDs = Set(allTasks.map(\.id))
            selectedBatchIDs = selectedBatchIDs.intersection(validIDs)
            if let exp = expandedTaskID, !validIDs.contains(exp) {
                expandedTaskID = nil
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    /// 重新计算总览时间线与统计（跟随区间、侧边栏筛选、以及统计点击过滤）。
    public func refreshReview() {
        do {
            let today = DateStamp.today()
            // 统计基于「区间 + 侧栏筛选/搜索」计算，列表再叠加「统计行点击过滤」
            let base = try store.reviewData(range: effectiveReviewRange, filter: filterQuery, asOf: today)
            self.reviewStats = base.stats

            if reviewStatProjectFilter != nil || reviewStatTagFilter != nil {
                var narrowed = filterQuery
                if let pf = reviewStatProjectFilter {
                    narrowed.project = (pf == "无项目") ? "" : pf
                }
                if let tf = reviewStatTagFilter {
                    narrowed.tag = tf
                }
                if reviewStatProjectFilter == "无项目" {
                    let groups = base.groups.compactMap { grp -> ReviewDayGroup? in
                        let kept = grp.tasks.filter { $0.projectName.isEmpty }
                        return kept.isEmpty ? nil : ReviewDayGroup(date: grp.date, weekday: grp.weekday, tasks: kept)
                    }
                    self.reviewDayGroups = groups
                } else {
                    let filtered = try store.reviewData(range: effectiveReviewRange, filter: narrowed, asOf: today)
                    self.reviewDayGroups = filtered.groups
                }
            } else {
                self.reviewDayGroups = base.groups
            }
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    private var effectiveReviewRange: ReviewRange {
        if case .custom = reviewRange {
            return .custom(start: customStartDate, end: customEndDate)
        }
        return reviewRange
    }

    // MARK: - 任务写操作

    @discardableResult
    public func createTaskFromComposer(
        rawText: String,
        pastedImages: [(token: String, data: Data, name: String)] = []
    ) -> Bool {
        do {
            let created = try store.createFromInput(rawText)
            if !pastedImages.isEmpty {
                var tokenToFilename: [String: String] = [:]
                for item in pastedImages {
                    let needle = "(pending:\(item.token))"
                    let targetSubtaskID: Int64?
                    if let matchedSub = created.subtasks.first(where: { $0.note.contains(needle) }) {
                        targetSubtaskID = matchedSub.id
                    } else if created.note.contains(needle) || created.subtasks.isEmpty {
                        targetSubtaskID = nil
                    } else {
                        targetSubtaskID = created.subtasks.first?.id
                    }
                    let att = try store.addAttachment(
                        taskID: created.id,
                        subtaskID: targetSubtaskID,
                        data: item.data,
                        originalName: item.name
                    )
                    tokenToFilename[item.token] = att.filename
                }

                // 将临时 (pending:<token>) 替换为落库后的 (attachment:<filename>)
                let replacedNote = InlineMarkdownParser.replacePendingTokens(in: created.note, mapping: tokenToFilename)
                if replacedNote != created.note {
                    _ = try store.updateTask(id: created.id, patch: TaskPatch(note: replacedNote))
                }
                for sub in created.subtasks {
                    let replaced = InlineMarkdownParser.replacePendingTokens(in: sub.note, mapping: tokenToFilename)
                    if replaced != sub.note {
                        try store.updateSubtask(id: sub.id, title: sub.title, note: replaced)
                    }
                }
            }
            reloadAll()
            focusedTaskID = created.id
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func updateTask(id: Int64, patch: TaskPatch) {
        do {
            _ = try store.updateTask(id: id, patch: patch)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func beginTask(id: Int64) {
        do {
            _ = try store.beginTask(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func completeTask(id: Int64) {
        do {
            _ = try store.completeTask(id: id)
            if expandedTaskID == id && selectedTab == .todo {
                expandedTaskID = nil
            }
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func reopenTask(id: Int64) {
        do {
            _ = try store.reopenTask(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func setPriority(id: Int64, priority: TaskPriority) {
        updateTask(id: id, patch: TaskPatch(priority: priority))
    }

    public func softDeleteTask(id: Int64) {
        do {
            let snaps = try store.batchSoftDelete(taskIDs: [id])
            if expandedTaskID == id { expandedTaskID = nil }
            reloadAll()
            presentUndoBanner(message: "已移入回收站", snapshots: snaps)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func restoreTask(id: Int64) {
        do {
            _ = try store.restoreTask(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func purgeTask(id: Int64) {
        do {
            try store.purgeTask(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func emptyTrash() {
        do {
            _ = try store.emptyTrash()
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// 拖拽移动任务至目标分组的指定目标行前（targetTaskID 为 nil 时放到目标分组末尾）。
    public func moveTask(draggedID: Int64, toGroup group: BoardGroup, before targetTaskID: Int64?) {
        var ids = todoTasks(in: group).map(\.id).filter { $0 != draggedID }
        if let targetTaskID, let idx = ids.firstIndex(of: targetTaskID) {
            ids.insert(draggedID, at: idx)
        } else {
            ids.append(draggedID)
        }
        do {
            try store.reorderGroup(orderedIDs: ids, targetGroup: group)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 子任务与附图

    public func addSubtask(taskID: Int64, title: String, note: String = "") {
        do {
            _ = try store.addSubtask(taskID: taskID, title: title, note: note)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleSubtask(id: Int64, done: Bool) {
        do {
            try store.toggleSubtask(id: id, done: done)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func updateSubtask(id: Int64, title: String? = nil, note: String? = nil) {
        do {
            try store.updateSubtask(id: id, title: title, note: note)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteSubtask(id: Int64) {
        do {
            try store.deleteSubtask(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    public func addAttachment(taskID: Int64, subtaskID: Int64? = nil, data: Data, originalName: String) -> TaskAttachment? {
        do {
            let att = try store.addAttachment(taskID: taskID, subtaskID: subtaskID, data: data, originalName: originalName)
            reloadAll()
            return att
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    public func deleteAttachment(id: Int64) {
        do {
            if lightboxAttachment?.id == id { lightboxAttachment = nil }
            try store.deleteAttachment(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func attachmentFileURL(_ attachment: TaskAttachment) -> URL {
        store.fileURL(for: attachment)
    }

    // MARK: - 批量操作与 6 秒撤销

    public func toggleBatchMode() {
        batchMode.toggle()
        if !batchMode { selectedBatchIDs.removeAll() }
    }

    public func toggleBatchSelection(id: Int64) {
        if selectedBatchIDs.contains(id) {
            selectedBatchIDs.remove(id)
        } else {
            selectedBatchIDs.insert(id)
        }
    }

    public func applyBatchComplete() {
        let ids = Array(selectedBatchIDs)
        guard !ids.isEmpty else { return }
        do {
            let snaps = try store.batchComplete(taskIDs: ids)
            selectedBatchIDs.removeAll()
            batchMode = false
            reloadAll()
            presentUndoBanner(message: "已将 \(ids.count) 项标记为完成", snapshots: snaps)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func applyBatchSoftDelete() {
        let ids = Array(selectedBatchIDs)
        guard !ids.isEmpty else { return }
        do {
            let snaps = try store.batchSoftDelete(taskIDs: ids)
            selectedBatchIDs.removeAll()
            batchMode = false
            reloadAll()
            presentUndoBanner(message: "已将 \(ids.count) 项移入回收站", snapshots: snaps)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func applyBatchEdit(_ patch: BatchEditPatch) {
        let ids = Array(selectedBatchIDs)
        guard !ids.isEmpty else { return }
        do {
            let snaps = try store.batchEdit(taskIDs: ids, patch: patch)
            showBatchEditSheet = false
            selectedBatchIDs.removeAll()
            batchMode = false
            reloadAll()
            presentUndoBanner(message: "已批量更新 \(ids.count) 项任务", snapshots: snaps)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func undoLastBatch() {
        guard let banner = undoBanner else { return }
        undoCountdownTask?.cancel()
        undoCountdownTask = nil
        undoBanner = nil
        do {
            try store.restoreSnapshots(banner.snapshots)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func presentUndoBanner(message: String, snapshots: [TaskSnapshot]) {
        undoCountdownTask?.cancel()
        undoBanner = UndoBannerState(message: message, snapshots: snapshots, remainingSeconds: 5)
        undoCountdownTask = Task { @MainActor [weak self] in
            while let self, var current = self.undoBanner, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                if current.remainingSeconds <= 1 {
                    self.undoBanner = nil
                    self.undoCountdownTask = nil
                    return
                }
                current.remainingSeconds -= 1
                self.undoBanner = current
            }
        }
    }

    // MARK: - 筛选、项目、标签、设置

    public func applySavedFilter(_ saved: SavedFilter) {
        if selectedFilterID == saved.id {
            selectedFilterID = nil
            filterQuery = FilterQuery()
        } else {
            selectedFilterID = saved.id
            filterQuery = saved.query
        }
        refreshReview()
    }

    public func clearFilters() {
        selectedFilterID = nil
        filterQuery = FilterQuery()
        reviewStatProjectFilter = nil
        reviewStatTagFilter = nil
        refreshReview()
    }

    public func saveCurrentFilter(name: String) {
        guard !filterQuery.isEmpty else { return }
        do {
            let created = try store.createFilter(name: name, query: filterQuery)
            selectedFilterID = created.id
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createFilter(name: String, query: FilterQuery) {
        do {
            _ = try store.createFilter(name: name, query: query)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func updateFilter(id: Int64, name: String, query: FilterQuery) {
        do {
            _ = try store.updateFilter(id: id, name: name, query: query)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func deleteFilter(id: Int64) {
        do {
            try store.deleteFilter(id: id)
            if selectedFilterID == id { selectedFilterID = nil }
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createProject(name: String, color: String, icon: String) -> Bool {
        do {
            _ = try store.createProject(name: name, color: color, icon: icon)
            reloadAll()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func updateProject(id: Int64, name: String? = nil, color: String? = nil, icon: String? = nil) -> Bool {
        do {
            _ = try store.updateProject(id: id, name: name, color: color, icon: icon)
            reloadAll()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func deleteProject(id: Int64, cascade: Bool) {
        do {
            try store.deleteProject(id: id, cascade: cascade)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func createTag(name: String, color: String) -> Bool {
        do {
            _ = try store.createTag(name: name, color: color)
            reloadAll()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func updateTag(id: Int64, name: String? = nil, color: String? = nil) -> Bool {
        do {
            _ = try store.updateTag(id: id, name: name, color: color)
            reloadAll()
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    public func deleteTag(id: Int64) {
        do {
            try store.deleteTag(id: id)
            reloadAll()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    public func toggleSidebar() {
        sidebarCollapsed.toggle()
        settings.sidebarCollapsed = sidebarCollapsed
        persistSettingsQuietly()
    }

    public func updateSidebarWidth(_ width: CGFloat) {
        let clamped = min(360, max(200, width))
        sidebarWidth = clamped
        settings.sidebarWidth = Double(clamped)
        persistSettingsQuietly()
    }

    public func updateAccentHex(_ hex: String) {
        settings.accentColor = hex
        persistSettingsQuietly()
    }

    public func updatePinShade(_ shade: Double) {
        settings.pinShade = min(0.85, max(0.08, shade))
        persistSettingsQuietly()
    }

    public func saveQuickFrame(_ frame: NSRect) {
        settings.quickX = Double(frame.origin.x)
        settings.quickY = Double(frame.origin.y)
        settings.quickW = Double(frame.size.width)
        settings.quickH = Double(frame.size.height)
        persistSettingsQuietly()
    }

    public func savePinGeometry(frame: NSRect, saveSize: Bool, dockedEdge: String) {
        settings.pinX = Double(frame.origin.x)
        settings.pinY = Double(frame.origin.y)
        if saveSize {
            settings.pinW = Double(frame.size.width)
            settings.pinH = Double(frame.size.height)
        }
        settings.pinDockedEdge = dockedEdge
        persistSettingsQuietly()
    }

    private func persistSettingsQuietly() {
        do {
            try store.saveSettings(settings)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - 键盘导航辅助（严格限定当前激活视图，绝不串台）

    public func moveFocus(delta: Int) {
        let ids = visibleOrderedTaskIDs
        guard !ids.isEmpty else { return }
        if let cur = focusedTaskID, let idx = ids.firstIndex(of: cur) {
            let next = max(0, min(ids.count - 1, idx + delta))
            focusedTaskID = ids[next]
        } else {
            focusedTaskID = delta >= 0 ? ids.first : ids.last
        }
    }
}
