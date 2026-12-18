import DiarioCore
import SwiftUI

/// 主窗口左侧毛玻璃侧边栏（支持折叠与拖拽调宽；三大导航大字号+彩色可爱图标；已按定稿移除左下角「今日已完成」）。
public struct SidebarView: View {
    @Bindable var state: DiarioAppState

    @State private var showSaveFilterInput = false
    @State private var newFilterName = ""
    @State private var showProjectsExpanded = true
    @State private var showTagsExpanded = true

    public init(state: DiarioAppState) {
        self.state = state
    }

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // 一、三大主导航（放大字号 + 彩色可爱图标）
                VStack(spacing: 6) {
                    ForEach(MainNavTab.allCases) { tab in
                        navButton(for: tab)
                    }
                }

                Divider().overlay(theme.hairline)

                // 二、活跃筛选状态提示 + 存筛选
                if !state.filterQuery.isEmpty {
                    activeFilterBanner
                }

                // 三、优先级快筛（简洁写「高 / 中 / 无」，低饱和灰调橘/黄/灰）
                VStack(alignment: .leading, spacing: 8) {
                    sectionHeader("优先级")
                    HStack(spacing: 6) {
                        ForEach(TaskPriority.allCases, id: \.self) { pri in
                            priorityChip(pri)
                        }
                    }
                }

                // 四、保存的筛选
                if !state.savedFilters.isEmpty || !state.filterQuery.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            sectionHeader("保存的筛选")
                            Spacer()
                            if !state.filterQuery.isEmpty && !showSaveFilterInput {
                                Button("存筛选") {
                                    newFilterName = ""
                                    showSaveFilterInput = true
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(theme.accent)
                            }
                        }

                        if showSaveFilterInput {
                            HStack(spacing: 6) {
                                TextField(state.filterQuery.autoSummary, text: $newFilterName)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))
                                    .onSubmit { commitSaveFilter() }
                                Button("存") { commitSaveFilter() }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(theme.accentSoft))
                                    .foregroundStyle(theme.accent)
                                Button("×") { showSaveFilterInput = false }
                                    .buttonStyle(.plain)
                                    .foregroundStyle(theme.textMuted)
                            }
                        }

                        ForEach(state.savedFilters) { sf in
                            let selected = state.selectedFilterID == sf.id
                            Button {
                                state.applySavedFilter(sf)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: selected ? "star.fill" : "star")
                                        .font(.system(size: 11))
                                        .foregroundStyle(selected ? theme.accent : theme.textMuted)
                                    Text(sf.name)
                                        .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                        .foregroundStyle(selected ? theme.textPrimary : theme.textSecondary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? theme.accentSoft : .clear)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 五、在用项目（严格过滤软删）
                if !state.activeProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) { showProjectsExpanded.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                sectionHeader("项目")
                                Image(systemName: showProjectsExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.textMuted)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        if showProjectsExpanded {
                            ForEach(state.activeProjects) { proj in
                                projectFilterRow(proj)
                            }
                        }
                    }
                }

                // 六、在用标签（支持 key:value 自动分组，严格过滤软删）
                if !state.activeTags.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) { showTagsExpanded.toggle() }
                        } label: {
                            HStack(spacing: 4) {
                                sectionHeader("标签")
                                Image(systemName: showTagsExpanded ? "chevron.down" : "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.textMuted)
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)

                        if showTagsExpanded {
                            flatTagsView
                        }
                    }
                }

                Spacer(minLength: 16)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 16)
        }
        .diarioHideScrollEdgeEffect()
        // 与顶栏、主内容区共用整窗同一块底层毛玻璃，仅用极轻暗度差区分层次，彻底消除断层
        .background(theme.sidebarFill)
        .focusEffectDisabled()
    }

    // MARK: - 子组件

    private func navButton(for tab: MainNavTab) -> some View {
        let isSelected = state.selectedTab == tab
        return Button {
            state.selectedTab = tab
            if tab == .review { state.refreshReview() }
        } label: {
            HStack(spacing: 11) {
                SidebarNavIcon(tab: tab, size: 26)
                Text(tab.title)
                    .font(.system(size: 16, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
                Spacer()
                if tab == .todo && state.unfinishedCount > 0 {
                    Text("\(state.unfinishedCount)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(isSelected ? theme.textPrimary : theme.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isSelected ? theme.accent.opacity(0.28) : Color.white.opacity(0.08))
                        )
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? theme.accentSoft : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: isSelected
                                ? [Color.white.opacity(0.28), theme.accentBorder]
                                : [.clear, .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 1
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(theme.textMuted)
            .padding(.horizontal, 4)
    }

    private var activeFilterBanner: some View {
        HStack(spacing: 6) {
            Text(state.filterQuery.autoSummary)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.accent)
                .lineLimit(1)
            Spacer()
            Button("清除") {
                state.clearFilters()
                showSaveFilterInput = false
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(theme.textSecondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 9).fill(theme.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.accentBorder, lineWidth: 1))
    }

    private func priorityChip(_ pri: TaskPriority) -> some View {
        let active = state.filterQuery.priority == pri.rawValue
        let tint = theme.color(for: pri)
        return Button {
            state.selectedFilterID = nil
            state.filterQuery.priority = active ? "" : pri.rawValue
            state.refreshReview()
        } label: {
            Text(pri.shortLabel)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(active ? theme.textPrimary : tint)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(active ? tint.opacity(0.28) : tint.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(active ? tint.opacity(0.65) : Color.clear, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func projectFilterRow(_ proj: Project) -> some View {
        let active = state.filterQuery.project.caseInsensitiveCompare(proj.name) == .orderedSame
        return Button {
            state.selectedFilterID = nil
            state.filterQuery.project = active ? "" : proj.name
            state.refreshReview()
        } label: {
            HStack(spacing: 8) {
                if proj.isEmojiBadge {
                    Text(proj.badgeText)
                        .font(.system(size: 14))
                } else {
                    Circle()
                        .fill(active ? theme.accent : theme.textMuted)
                        .frame(width: 8, height: 8)
                }
                Text(proj.name)
                    .font(.system(size: 13, weight: active ? .semibold : .regular))
                    .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
                    .lineLimit(1)
                Spacer()
                Text("\(proj.taskCount)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textMuted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(active ? Color.white.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 取消冒号拆分子标题，所有标签完整平铺、流式占满整行。
    private var flatTagsView: some View {
        FlowLayout(spacing: 6) {
            ForEach(state.activeTags) { tag in
                tagFilterChip(tag)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func tagFilterChip(_ tag: Tag) -> some View {
        let active = state.filterQuery.tag.caseInsensitiveCompare(tag.name) == .orderedSame
        let customColor = Color(hex: tag.color)
        let fg: Color = active ? theme.textPrimary : (customColor?.opacity(0.92) ?? theme.textSecondary)
        let bg: Color = customColor != nil
            ? customColor!.opacity(active ? 0.30 : 0.14)
            : Color.white.opacity(active ? 0.16 : 0.07)
        let stroke: Color = active ? (customColor?.opacity(0.75) ?? Color.white.opacity(0.32)) : Color.clear
        return Button {
            state.selectedFilterID = nil
            state.filterQuery.tag = active ? "" : tag.name
            state.refreshReview()
        } label: {
            HStack(spacing: 3) {
                Text(tag.name)
                Text("\(tag.taskCount)")
                    .opacity(0.65)
            }
            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(bg))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func commitSaveFilter() {
        state.saveCurrentFilter(name: newFilterName)
        showSaveFilterInput = false
        newFilterName = ""
    }
}

/// 轻量级自动换行流式布局（用于标签胶囊与快捷插入片，行内子项垂直居中对齐）。
public struct FlowLayout: Layout {
    public var spacing: CGFloat = 6

    public init(spacing: CGFloat = 6) {
        self.spacing = spacing
    }

    private struct Row {
        var items: [(subview: LayoutSubview, size: CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for sub in subviews {
            let sz = sub.sizeThatFits(.unspecified)
            if !current.items.isEmpty && current.width + spacing + sz.width > maxWidth {
                rows.append(current)
                current = Row()
            }
            if !current.items.isEmpty {
                current.width += spacing
            }
            current.items.append((sub, sz))
            current.width += sz.width
            current.height = max(current.height, sz.height)
        }
        if !current.items.isEmpty {
            rows.append(current)
        }
        return rows
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        let rows = computeRows(maxWidth: maxW, subviews: subviews)
        let totalH = rows.enumerated().reduce(CGFloat(0)) { acc, entry in
            acc + entry.element.height + (entry.offset > 0 ? spacing : 0)
        }
        let maxUsedW = rows.map(\.width).max() ?? 0
        let resolvedW = proposal.width.map { $0.isFinite ? $0 : maxUsedW } ?? maxUsedW
        return CGSize(width: resolvedW, height: totalH)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(maxWidth: bounds.width, subviews: subviews)
        var curY = bounds.minY
        for row in rows {
            var curX = bounds.minX
            for item in row.items {
                let centeredY = curY + (row.height - item.size.height) / 2
                item.subview.place(at: CGPoint(x: curX, y: centeredY), proposal: ProposedViewSize(item.size))
                curX += item.size.width + spacing
            }
            curY += row.height + spacing
        }
    }
}
