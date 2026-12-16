import DiarioCore
import SwiftUI

// MARK: - 1. 「待办」主视图（正在做 + 高 / 中 / 无 简洁分组 + 同组/跨组拖拽）

public struct TodoBoardView: View {
    @Bindable var state: DiarioAppState
    @State private var hoveredDropGroup: BoardGroup? = nil

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        let doing = state.todoTasks(in: .doing)
        let high = state.todoTasks(in: .high)
        let med = state.todoTasks(in: .med)
        let none = state.todoTasks(in: .none)
        let allEmpty = doing.isEmpty && high.isEmpty && med.isEmpty && none.isEmpty

        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                // 顶部视图信息
                HStack(alignment: .firstTextBaseline) {
                    Text("待办")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                    Text("正在做 \(doing.count) · 待办 \(high.count + med.count + none.count)")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.textMuted)
                    Spacer()
                }

                if allEmpty {
                    emptyPlaceholder
                } else {
                    boardSection(group: .doing, tasks: doing)
                    boardSection(group: .high, tasks: high)
                    boardSection(group: .med, tasks: med)
                    boardSection(group: .none, tasks: none)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .padding(.bottom, state.batchMode || state.undoBanner != nil ? 76 : 24)
        }
        .diarioHideScrollEdgeEffect()
    }

    @ViewBuilder
    private func boardSection(group: BoardGroup, tasks: [TaskItem]) -> some View {
        let isTargeted = hoveredDropGroup == group
        // 即使某组当前为空，当拖拽悬停或为「正在做」以外且有其他组任务时仍保留轻落区支持跨组拖入
        let headerColor = theme.color(for: group)

        VStack(alignment: .leading, spacing: theme.rowSpacing) {
            HStack(spacing: 7) {
                if group == .doing {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(headerColor)
                }
                // 按定稿：简洁写「正在做」「高」「中」「无」，左侧合理加粗
                Text(group.title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(headerColor)
                Text("\(tasks.count)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textMuted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
                Spacer()
            }
            .padding(.horizontal, 4)

            if tasks.isEmpty {
                Text(isTargeted ? "松手移入「\(group.title)」" : "拖任务到这里进入「\(group.title)」")
                    .font(.system(size: 12))
                    .foregroundStyle(isTargeted ? headerColor : theme.textMuted.opacity(0.65))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .foregroundStyle(isTargeted ? headerColor.opacity(0.75) : theme.borderSubtle.opacity(0.6))
                    )
            } else {
                ForEach(tasks) { task in
                    TaskRowOrExpandedCard(state: state, task: task)
                        .dropDestination(for: String.self) { items, _ in
                            guard let first = items.first, let draggedID = Int64(first), draggedID != task.id else {
                                return false
                            }
                            state.moveTask(draggedID: draggedID, toGroup: group, before: task.id)
                            return true
                        }
                }
            }
        }
        .padding(isTargeted ? 8 : 0)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isTargeted ? headerColor.opacity(0.07) : .clear)
        )
        .dropDestination(for: String.self) { items, _ in
            guard let first = items.first, let draggedID = Int64(first) else { return false }
            state.moveTask(draggedID: draggedID, toGroup: group, before: nil)
            return true
        } isTargeted: { hovering in
            hoveredDropGroup = hovering ? group : (hoveredDropGroup == group ? nil : hoveredDropGroup)
        }
    }

    private var emptyPlaceholder: some View {
        VStack(spacing: 10) {
            MascotBadgeView(size: 46)
                .opacity(0.85)
            Text(state.filterQuery.isEmpty ? "暂无待办，按 \(state.hotkeyPrefix)Space 随手记一条" : "没有匹配的任务")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.textSecondary)
            if !state.filterQuery.isEmpty {
                Button("清除当前筛选") { state.clearFilters() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 64)
        .diarioGlassCard(theme: theme, cornerRadius: 16)
    }
}

// MARK: - 2. 「总览」视图（区间切换 + 顶部可折叠统计卡 + 全量按天时间线）

public struct ReviewTimelineView: View {
    @Bindable var state: DiarioAppState

    private var theme: DiarioTheme { state.theme }
    private var today: String { DateStamp.today() }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // 顶行：标题 + 区间分段切换
                HStack(alignment: .center, spacing: 12) {
                    Text("总览")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(theme.textPrimary)
                    Spacer()
                    rangeSwitcher
                }

                // 自定义起止日期条
                if case .custom = state.reviewRange {
                    customDateRangeBar
                }

                // 顶部可折叠紧凑玻璃统计卡（纯件数 + 点击联动过滤）
                collapsibleStatsCard

                // 按天纯时间线（含已完成 + 正在做 + 未开始纯待办）
                if state.reviewDayGroups.isEmpty {
                    VStack(spacing: 8) {
                        Text("当前区间没有匹配的任务")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(theme.textSecondary)
                        if state.reviewStatProjectFilter != nil || state.reviewStatTagFilter != nil {
                            Button("取消统计过滤") {
                                state.reviewStatProjectFilter = nil
                                state.reviewStatTagFilter = nil
                                state.refreshReview()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 54)
                    .diarioGlassCard(theme: theme, cornerRadius: 16)
                } else {
                    ForEach(state.reviewDayGroups) { dayGroup in
                        VStack(alignment: .leading, spacing: theme.rowSpacing) {
                            HStack(spacing: 8) {
                                Text(dayHeading(dayGroup.date, weekday: dayGroup.weekday))
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(dayGroup.date == today ? theme.accent : theme.textSecondary)
                                Text("\(dayGroup.tasks.count) 条")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textMuted)
                                Spacer()
                            }
                            .padding(.horizontal, 4)

                            ForEach(dayGroup.tasks) { task in
                                TaskRowOrExpandedCard(state: state, task: task, showArchiveSpan: true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .padding(.bottom, state.batchMode || state.undoBanner != nil ? 76 : 24)
        }
        .diarioHideScrollEdgeEffect()
        .onAppear { state.refreshReview() }
    }

    private var rangeSwitcher: some View {
        HStack(spacing: 4) {
            rangeButton("今天", isSelected: state.reviewRange == .today) {
                state.reviewRange = .today
                state.refreshReview()
            }
            rangeButton("本周", isSelected: state.reviewRange == .week) {
                state.reviewRange = .week
                state.refreshReview()
            }
            rangeButton("本月", isSelected: state.reviewRange == .month) {
                state.reviewRange = .month
                state.refreshReview()
            }
            rangeButton("全部", isSelected: state.reviewRange == .all) {
                state.reviewRange = .all
                state.refreshReview()
            }
            let isCustom: Bool = {
                if case .custom = state.reviewRange { return true }
                return false
            }()
            rangeButton("自定义", isSelected: isCustom) {
                state.reviewRange = .custom(start: state.customStartDate, end: state.customEndDate)
                state.refreshReview()
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private func rangeButton(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
            .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(isSelected ? theme.accentSoft : .clear))
    }

    private var customDateRangeBar: some View {
        HStack(spacing: 10) {
            Text("起止日期：")
                .font(.system(size: 12))
                .foregroundStyle(theme.textMuted)
            DatePicker("", selection: Binding(
                get: { DateStamp.date(from: state.customStartDate) ?? Date() },
                set: {
                    state.customStartDate = DateStamp.string(from: $0)
                    state.reviewRange = .custom(start: state.customStartDate, end: state.customEndDate)
                    state.refreshReview()
                }
            ), displayedComponents: .date)
            .labelsHidden()
            Text("至").foregroundStyle(theme.textMuted)
            DatePicker("", selection: Binding(
                get: { DateStamp.date(from: state.customEndDate) ?? Date() },
                set: {
                    state.customEndDate = DateStamp.string(from: $0)
                    state.reviewRange = .custom(start: state.customStartDate, end: state.customEndDate)
                    state.refreshReview()
                }
            ), displayedComponents: .date)
            .labelsHidden()
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .diarioGlassCard(theme: theme, cornerRadius: 11)
    }

    private var collapsibleStatsCard: some View {
        let stats = state.reviewStats
        let maxProj = max(1, stats.byProject.map(\.totalCount).max() ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            // 点击整行标题区直接展开/折叠统计明细（去掉独立「展开明细」按钮）
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Text("区间统计")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("共 \(stats.totalCount) 条 · 已完成 \(stats.doneCount) · 正在做 \(stats.doingCount) · 待办 \(stats.todoCount)" + (stats.multiDayCount > 0 ? " · 跨天 \(stats.multiDayCount)" : ""))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textSecondary)
                    Spacer(minLength: 0)
                    Image(systemName: state.reviewStatsExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.textMuted)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        state.reviewStatsExpanded.toggle()
                    }
                }

                if let pf = state.reviewStatProjectFilter {
                    activeStatChip("项目：\(pf) ×") {
                        state.reviewStatProjectFilter = nil
                        state.refreshReview()
                    }
                }
                if let tf = state.reviewStatTagFilter {
                    activeStatChip("#\(tf) ×") {
                        state.reviewStatTagFilter = nil
                        state.refreshReview()
                    }
                }
            }

            if !state.reviewStatsExpanded && !stats.byProject.isEmpty {
                // 折叠态一行紧凑项目胶囊
                FlowLayout(spacing: 6) {
                    ForEach(stats.byProject.prefix(6)) { item in
                        let selected = state.reviewStatProjectFilter == item.name
                        Button {
                            state.reviewStatProjectFilter = selected ? nil : item.name
                            state.refreshReview()
                        } label: {
                            Text("\(item.icon.isEmpty ? "" : item.icon + " ")\(item.name) · \(item.totalCount)")
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? theme.textPrimary : theme.textSecondary)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .background(RoundedRectangle(cornerRadius: 8).fill(selected ? theme.accentSoft : Color.white.opacity(0.055)))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? theme.accentBorder : .clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if state.reviewStatsExpanded {
                Divider().overlay(theme.hairline)
                HStack(alignment: .top, spacing: 18) {
                    // 左列：按项目纯件数进度条
                    VStack(alignment: .leading, spacing: 8) {
                        Text("按项目（点按过滤，再点取消）")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.textMuted)
                        ForEach(stats.byProject) { item in
                            let selected = state.reviewStatProjectFilter == item.name
                            let barColor = theme.accent.opacity(0.75)
                            Button {
                                state.reviewStatProjectFilter = selected ? nil : item.name
                                state.refreshReview()
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("\(item.icon.isEmpty ? "" : item.icon + " ")\(item.name)")
                                            .foregroundStyle(theme.textPrimary)
                                        Spacer()
                                        Text("\(item.totalCount) 条" + (item.multiDayCount > 0 ? "（跨天 \(item.multiDayCount)）" : ""))
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    .font(.system(size: 12))
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(Color.white.opacity(0.07))
                                            Capsule()
                                                .fill(barColor)
                                                .frame(width: max(8, geo.size.width * CGFloat(item.totalCount) / CGFloat(maxProj)))
                                        }
                                    }
                                    .frame(height: 5)
                                }
                                .padding(8)
                                .background(RoundedRectangle(cornerRadius: 9).fill(selected ? theme.accentSoft : Color.white.opacity(0.035)))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? theme.accentBorder : .clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // 右列：按标签纯件数
                    VStack(alignment: .leading, spacing: 8) {
                        Text("按标签")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.textMuted)
                        if stats.byTag.isEmpty {
                            Text("当前区间暂无标签数据")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textMuted)
                        } else {
                            ForEach(stats.byTag) { item in
                                let selected = state.reviewStatTagFilter == item.name
                                let customCol = Color(hex: item.color)
                                Button {
                                    state.reviewStatTagFilter = selected ? nil : item.name
                                    state.refreshReview()
                                } label: {
                                    HStack {
                                        Text("#\(item.name)")
                                            .foregroundStyle(customCol ?? theme.textSecondary)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 2)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(customCol?.opacity(0.14) ?? Color.white.opacity(0.075)))
                                        Spacer()
                                        Text("\(item.totalCount) 条")
                                            .foregroundStyle(theme.textSecondary)
                                    }
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(selected ? theme.accentSoft : Color.white.opacity(0.035)))
                                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? theme.accentBorder : .clear, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(14)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }

    private func activeStatChip(_ text: String, action: @escaping () -> Void) -> some View {
        Button(text, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(RoundedRectangle(cornerRadius: 7).fill(theme.accentSoft))
    }

    private func dayHeading(_ stamp: String, weekday: String) -> String {
        if stamp == today { return "\(stamp) · 今天（\(weekday)）" }
        if stamp == DateStamp.addingDays(-1, to: today) { return "\(stamp) · 昨天（\(weekday)）" }
        return "\(stamp) · \(weekday)"
    }
}

// MARK: - 3. 「管理」视图（方式 A：顶部分段子区 + 自由取色暗黑强调色）

public struct ManageView: View {
    @Bindable var state: DiarioAppState

    // 项目管理状态
    @State private var newProjName = ""
    @State private var newProjIcon = ""
    @State private var editingProject: Project? = nil
    @State private var deleteTargetProject: Project? = nil

    // 标签管理状态
    @State private var newTagName = ""
    @State private var newTagColor: Color = Color(hex: "#9CB8FF")!
    @State private var useNewTagColor = false
    @State private var editingTag: Tag? = nil

    // 筛选器表单状态
    @State private var newFilterName = ""
    @State private var newFilterProject = ""
    @State private var newFilterTag = ""
    @State private var newFilterPri = ""
    @State private var newFilterKeyword = ""

    // 回收站确认
    @State private var confirmEmptyTrash = false
    @State private var purgeTargetTask: TaskItem? = nil

    // 偏好设置：自由取色强调色
    @State private var accentPickerColor: Color = Color(hex: AppSettings.defaultAccentHex)!
    @State private var accentHexDraft: String = AppSettings.defaultAccentHex

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("管理与偏好")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(theme.textPrimary)

                // 方式 A：顶部分段子区胶囊
                HStack(spacing: 6) {
                    ForEach(ManageSection.allCases) { sec in
                        let selected = state.selectedManageSection == sec
                        Button {
                            state.selectedManageSection = sec
                        } label: {
                            Text(sectionLabel(sec))
                                .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                .foregroundStyle(selected ? theme.textPrimary : theme.textSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 9).fill(selected ? theme.accentSoft : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                }
                .padding(4)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.borderSubtle, lineWidth: 1))

                switch state.selectedManageSection {
                case .projects: projectsPanel
                case .tags: tagsPanel
                case .filters: filtersPanel
                case .trash: trashPanel
                case .settings: settingsPanel
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
        }
        .diarioHideScrollEdgeEffect()
        .onAppear {
            accentHexDraft = state.settings.accentColor
            accentPickerColor = Color(hex: state.settings.accentColor) ?? Color(hex: AppSettings.defaultAccentHex)!
        }
        .sheet(item: $editingProject) { proj in
            ProjectEditSheet(project: proj, theme: theme) { name, icon in
                if state.updateProject(id: proj.id, name: name, color: "", icon: icon) {
                    editingProject = nil
                }
            }
        }
        .sheet(item: $editingTag) { tag in
            TagEditSheet(tag: tag, theme: theme) { name, colorHex in
                if state.updateTag(id: tag.id, name: name, color: colorHex) {
                    editingTag = nil
                }
            }
        }
        .confirmationDialog(
            "删除项目「\(deleteTargetProject?.name ?? "")」",
            isPresented: Binding(get: { deleteTargetProject != nil }, set: { if !$0 { deleteTargetProject = nil } }),
            titleVisibility: .visible
        ) {
            if let proj = deleteTargetProject {
                Button("仅解除任务归属（保留任务）") {
                    state.deleteProject(id: proj.id, cascade: false)
                    deleteTargetProject = nil
                }
                Button("级联移入回收站（关联任务一并软删）", role: .destructive) {
                    state.deleteProject(id: proj.id, cascade: true)
                    deleteTargetProject = nil
                }
            }
            Button("取消", role: .cancel) { deleteTargetProject = nil }
        }
        .confirmationDialog("确定清空回收站？（不可恢复，关联本地附图将一并删除）", isPresented: $confirmEmptyTrash, titleVisibility: .visible) {
            Button("彻底清空回收站", role: .destructive) { state.emptyTrash() }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog(
            "彻底删除「\(purgeTargetTask?.title ?? "")」？（不可恢复）",
            isPresented: Binding(get: { purgeTargetTask != nil }, set: { if !$0 { purgeTargetTask = nil } }),
            titleVisibility: .visible
        ) {
            if let task = purgeTargetTask {
                Button("彻底删除", role: .destructive) {
                    state.purgeTask(id: task.id)
                    purgeTargetTask = nil
                }
            }
            Button("取消", role: .cancel) { purgeTargetTask = nil }
        }
    }

    private func sectionLabel(_ sec: ManageSection) -> String {
        switch sec {
        case .projects: return "项目 (\(state.allProjects.count))"
        case .tags: return "标签 (\(state.allTags.count))"
        case .filters: return "保存的筛选 (\(state.savedFilters.count))"
        case .trash: return "回收站 (\(state.trashTasks.count))"
        case .settings: return "偏好设置"
        }
    }

    // MARK: - 子区 1：项目

    private var projectsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            // 新建项目条
            HStack(spacing: 8) {
                TextField("新项目名称", text: $newProjName)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
                TextField("徽标 (emoji 或 ≤6字)", text: $newProjIcon)
                    .textFieldStyle(.plain)
                    .frame(width: 140)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
                Button("＋ 新建项目") {
                    if state.createProject(name: newProjName, color: "", icon: newProjIcon) {
                        newProjName = ""
                        newProjIcon = ""
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                .controlSize(.regular)
            }

            if state.allProjects.isEmpty {
                Text("暂无项目，可在上方新建或录入时直接写 ¥项目名")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textMuted)
                    .padding(.vertical, 16)
            } else {
                ForEach(state.allProjects) { proj in
                    HStack(spacing: 12) {
                        ProjectSquareBadge(name: proj.name, colorHex: "", icon: proj.icon, size: 34, theme: theme)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(proj.name)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(theme.textPrimary)
                            Text("\(proj.taskCount) 个活跃任务")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        Button("编辑") { editingProject = proj }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        Button("删除") { deleteTargetProject = proj }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.danger)
                            .padding(.horizontal, 6)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.035)))
                }
            }
        }
        .padding(16)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }

    // MARK: - 子区 2：标签

    private var tagsPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                TextField("新标签名（支持 key:value 如 阶段:联调）", text: $newTagName)
                    .textFieldStyle(.plain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.06)))
                Toggle("自定义色", isOn: $useNewTagColor)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                if useNewTagColor {
                    ColorPicker("", selection: $newTagColor, supportsOpacity: false)
                        .labelsHidden()
                }
                Button("＋ 新建标签") {
                    let hex = useNewTagColor ? (newTagColor.toHexString() ?? "") : ""
                    if state.createTag(name: newTagName, color: hex) {
                        newTagName = ""
                        useNewTagColor = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
            }

            if state.allTags.isEmpty {
                Text("暂无标签，录入时写 #标签名 也会自动创建")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textMuted)
                    .padding(.vertical, 16)
            } else {
                FlowLayout(spacing: 8) {
                    ForEach(state.allTags) { tag in
                        let customCol = Color(hex: tag.color)
                        HStack(spacing: 7) {
                            Circle().fill(customCol ?? theme.textMuted).frame(width: 7, height: 7)
                            Text("#\(tag.name) (\(tag.taskCount))")
                                .font(.system(size: 12.5))
                                .foregroundStyle(theme.textPrimary)
                            Button { editingTag = tag } label: {
                                Image(systemName: "pencil").font(.system(size: 11))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(theme.textSecondary)
                            Button { state.deleteTag(id: tag.id) } label: {
                                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(theme.danger)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 10).fill(customCol?.opacity(0.13) ?? Color.white.opacity(0.07)))
                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(customCol?.opacity(0.28) ?? theme.borderSubtle, lineWidth: 1))
                    }
                }
            }
        }
        .padding(16)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }

    // MARK: - 子区 3：保存的筛选

    private var filtersPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text("新建筛选视图")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                HStack(spacing: 8) {
                    TextField("名称（留空自动拼）", text: $newFilterName)
                    TextField("项目", text: $newFilterProject)
                    TextField("标签", text: $newFilterTag)
                    TextField("优先级(高/中/无)", text: $newFilterPri)
                    TextField("关键词", text: $newFilterKeyword)
                    Button("添加") {
                        let parsedPri = TaskPriority.parse(newFilterPri)?.rawValue ?? ""
                        let q = FilterQuery(
                            project: newFilterProject.trimmingCharacters(in: .whitespaces),
                            tag: newFilterTag.trimmingCharacters(in: .whitespaces),
                            priority: newFilterPri.trimmingCharacters(in: .whitespaces).isEmpty ? "" : parsedPri,
                            keyword: newFilterKeyword.trimmingCharacters(in: .whitespaces)
                        )
                        state.createFilter(name: newFilterName, query: q)
                        newFilterName = ""
                        newFilterProject = ""
                        newFilterTag = ""
                        newFilterPri = ""
                        newFilterKeyword = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.accent)
                }
                .textFieldStyle(.roundedBorder)
            }

            if state.savedFilters.isEmpty {
                Text("暂无保存的筛选，可在侧边栏选中条件后点击「存筛选」或在此新建")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textMuted)
                    .padding(.vertical, 12)
            } else {
                ForEach(state.savedFilters) { sf in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("★ \(sf.name)")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(theme.textPrimary)
                            Text(sf.query.autoSummary)
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        Button("应用") {
                            state.applySavedFilter(sf)
                            state.selectedTab = .todo
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        Button("删除") { state.deleteFilter(id: sf.id) }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.danger)
                            .padding(.horizontal, 6)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.035)))
                }
            }
        }
        .padding(16)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }

    // MARK: - 子区 4：回收站

    private var trashPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("回收站（软删保护，彻底删除将同步清理本地附图）")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                if !state.trashTasks.isEmpty {
                    Button("清空回收站") { confirmEmptyTrash = true }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                }
            }

            if state.trashTasks.isEmpty {
                Text("回收站是空的")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textMuted)
                    .padding(.vertical, 18)
            } else {
                ForEach(state.trashTasks) { task in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(task.title)
                                .font(.system(size: 13.5))
                                .foregroundStyle(theme.textSecondary)
                            Text("创建于 \(task.created)" + (task.attachments.isEmpty ? "" : " · 含 \(task.attachments.count) 张附图"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.textMuted)
                        }
                        Spacer()
                        Button("恢复") { state.restoreTask(id: task.id) }
                            .buttonStyle(.bordered)
                            .tint(theme.success)
                            .controlSize(.small)
                        Button("彻底删除") { purgeTargetTask = task }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .controlSize(.small)
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.035)))
                }
            }
        }
        .padding(16)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }

    // MARK: - 子区 5：偏好设置（纯净 2 项：自由取色强调色 / 悬浮条默认暗度带实时预览）

    private var settingsPanel: some View {
        VStack(alignment: .leading, spacing: 20) {
            // 1. 自由取色暗黑强调色（色轮 + Hex + 一键恢复默认紫，无快捷参考点）
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("暗黑强调色")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("同步驱动主窗口、\(state.hotkeyPrefix)Space 速记窗与 \(state.hotkeyPrefix)D 悬浮条")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textMuted)
                }
                Spacer()
                ColorPicker("", selection: $accentPickerColor, supportsOpacity: false)
                    .labelsHidden()
                    .onChange(of: accentPickerColor) { _, newColor in
                        if let hex = newColor.toHexString() {
                            accentHexDraft = hex
                            state.updateAccentHex(hex)
                        }
                    }
                TextField("#A794FF", text: $accentHexDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, design: .monospaced))
                    .frame(width: 82)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))
                    .onSubmit {
                        if let valid = try? AppSettings.validateOptionalHexColor(accentHexDraft), !valid.isEmpty {
                            accentHexDraft = valid
                            accentPickerColor = Color(hex: valid) ?? accentPickerColor
                            state.updateAccentHex(valid)
                        }
                    }
                Button("恢复默认") {
                    let def = AppSettings.defaultAccentHex
                    accentHexDraft = def
                    accentPickerColor = Color(hex: def)!
                    state.updateAccentHex(def)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Divider().overlay(theme.hairline)

            // 2. ⌥D 悬浮条默认背景暗度（附实时透视预览，且与已打开的悬浮条即时联动）
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(state.hotkeyPrefix)D 悬浮条默认背景暗度")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.textPrimary)
                        Text("拖动下方滑杆可实时预览背景遮罩透明度")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.textMuted)
                    }
                    Spacer()
                    Slider(
                        value: Binding(
                            get: { max(0.08, min(0.85, state.settings.pinShade)) },
                            set: { state.updatePinShade($0) }
                        ),
                        in: 0.08...0.85
                    )
                    .tint(theme.accent)
                    .frame(width: 170)
                    Text("\(Int(round(max(0.08, min(0.85, state.settings.pinShade)) * 100)))%")
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(theme.textSecondary)
                        .frame(width: 40, alignment: .trailing)
                }

                // 实时可视化预览：模拟彩色暗黑壁纸 + 实时暗度的悬浮条卡片
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.22, green: 0.16, blue: 0.42),
                            Color(red: 0.10, green: 0.24, blue: 0.36),
                            Color(red: 0.26, green: 0.14, blue: 0.28),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    // 模拟背后文字线条，直观看出不同暗度的透出程度
                    VStack(alignment: .leading, spacing: 6) {
                        Text("背后桌面窗口文字透视参照 · Diario Preview")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.45))
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 6).fill(theme.accent.opacity(0.45)).frame(width: 72, height: 22)
                            RoundedRectangle(cornerRadius: 6).fill(Color.cyan.opacity(0.35)).frame(width: 96, height: 22)
                            RoundedRectangle(cornerRadius: 6).fill(Color.pink.opacity(0.30)).frame(width: 64, height: 22)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)

                    // 叠在上面的实时暗度悬浮条样本（全程保留完整磨砂毛玻璃，仅调暗色遮罩）
                    let s = max(0.08, min(0.85, state.settings.pinShade))
                    HStack(spacing: 10) {
                        Circle().fill(theme.accent).frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("正在做 · 悬浮条实时暗度预览")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(theme.textPrimary)
                            Text("当前暗度 \(Int(round(s * 100)))% · 全程保留毛玻璃柔化")
                                .font(.system(size: 11))
                                .foregroundStyle(theme.textSecondary)
                        }
                        Spacer()
                        Text("✓")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.success)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(theme.successSoft))
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: 320)
                    .background(
                        ZStack {
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(.ultraThinMaterial)
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .fill(Color(red: 0.055, green: 0.065, blue: 0.105).opacity(s))
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
                    )
                }
                .frame(height: 86)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))
            }
        }
        .padding(18)
        .diarioGlassCard(theme: theme, cornerRadius: 14)
    }
}

/// 项目编辑弹窗（改名与 emoji / ≤6字徽标）。
private struct ProjectEditSheet: View {
    let project: Project
    let theme: DiarioTheme
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var icon: String

    init(project: Project, theme: DiarioTheme, onSave: @escaping (String, String) -> Void) {
        self.project = project
        self.theme = theme
        self.onSave = onSave
        self._name = State(initialValue: project.name)
        self._icon = State(initialValue: project.icon)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("编辑项目").font(.headline)
            TextField("项目名", text: $name).textFieldStyle(.roundedBorder)
            TextField("徽标（emoji 或 ≤6 字符，留空取前三字）", text: $icon).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    onSave(name, icon)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}

/// 标签编辑弹窗（自由改名、自由取色）。
private struct TagEditSheet: View {
    let tag: Tag
    let theme: DiarioTheme
    let onSave: (String, String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var color: Color
    @State private var hasColor: Bool

    init(tag: Tag, theme: DiarioTheme, onSave: @escaping (String, String) -> Void) {
        self.tag = tag
        self.theme = theme
        self.onSave = onSave
        self._name = State(initialValue: tag.name)
        self._hasColor = State(initialValue: !tag.color.isEmpty)
        self._color = State(initialValue: Color(hex: tag.color) ?? theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("编辑标签").font(.headline)
            TextField("标签名", text: $name).textFieldStyle(.roundedBorder)
            HStack {
                Toggle("自定义标签色", isOn: $hasColor).toggleStyle(.checkbox)
                if hasColor {
                    ColorPicker("", selection: $color, supportsOpacity: false).labelsHidden()
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                Button("保存") {
                    let hex = hasColor ? (color.toHexString() ?? "") : ""
                    onSave(name, hex)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 320)
    }
}
