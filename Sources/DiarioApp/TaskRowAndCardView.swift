import AppKit
import DiarioCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// 任务单项容器：未展开时呈「行样式 1」，单击后平滑原地展开为「Things 3 风格按需极简玻璃编辑卡（布局 A）」。
public struct TaskRowOrExpandedCard: View {
    @Bindable var state: DiarioAppState
    let task: TaskItem
    let showArchiveSpan: Bool

    public init(state: DiarioAppState, task: TaskItem, showArchiveSpan: Bool = false) {
        self.state = state
        self.task = task
        self.showArchiveSpan = showArchiveSpan
    }

    private var isExpanded: Bool {
        !state.batchMode && state.expandedTaskID == task.id
    }

    public var body: some View {
        Group {
            if isExpanded {
                TaskExpandedEditCard(state: state, task: task)
                    .transition(.opacity)
            } else {
                TaskCompactRowView(state: state, task: task, showArchiveSpan: showArchiveSpan)
                    .draggable(String(task.id))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 未展开任务行（定稿行样式 1）：行首正方形项目徽标（无项目虚线空位）+ 两行内容 + 右侧 ▶/✓ 动作按钮。
public struct TaskCompactRowView: View {
    @Bindable var state: DiarioAppState
    let task: TaskItem
    let showArchiveSpan: Bool

    @State private var isHovered = false
    @State private var showQuickAddTag = false

    private var theme: DiarioTheme { state.theme }
    private var today: String { DateStamp.today() }
    private var status: TaskStatus { task.status(asOf: today) }
    private var isFocused: Bool { state.focusedTaskID == task.id }
    private var isBatchSelected: Bool { state.selectedBatchIDs.contains(task.id) }

    public var body: some View {
        HStack(spacing: 12) {
            // 批量模式复选框
            if state.batchMode {
                Button {
                    state.toggleBatchSelection(id: task.id)
                } label: {
                    Image(systemName: isBatchSelected ? "checkmark.square.fill" : "square")
                        .font(.system(size: 16))
                        .foregroundStyle(isBatchSelected ? theme.accent : theme.textMuted)
                }
                .buttonStyle(.plain)
            }

            // 行首正方形项目徽标（点击即可按该项目过滤）
            ProjectSquareBadge(
                name: task.projectName,
                colorHex: task.projectColor,
                icon: task.projectIcon,
                size: theme.badgeSize,
                theme: theme
            ) {
                if !task.projectName.isEmpty {
                    state.selectedFilterID = nil
                    let same = state.filterQuery.project.caseInsensitiveCompare(task.projectName) == .orderedSame
                    state.filterQuery.project = same ? "" : task.projectName
                    state.refreshReview()
                }
            }

            // 中间两行：标题 + 元标/标签/新指标
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text(task.title)
                        .font(.system(size: theme.titleFontSize, weight: status == .doing ? .medium : .regular))
                        .foregroundStyle(status == .done ? theme.textSecondary : theme.textPrimary)
                        .strikethrough(status == .done, color: theme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    // 状态与日期微标
                    if status == .doing && !task.started.isEmpty {
                        miniBadge(
                            task.started == today ? "始于今天" : "始于 \(shortMD(task.started))",
                            fg: theme.accent,
                            bg: theme.accentSoft
                        )
                    } else if task.isFutureStart(asOf: today) {
                        miniBadge("⏳ \(shortMD(task.started)) 起", fg: theme.textSecondary, bg: Color.white.opacity(0.07))
                    }

                    if task.isOverdue(asOf: today) {
                        miniBadge("⏱ \(shortMD(task.ended))", fg: theme.danger, bg: theme.dangerSoft)
                    } else if !task.ended.isEmpty && status != .done {
                        miniBadge("⏱ \(shortMD(task.ended))", fg: theme.textSecondary, bg: Color.white.opacity(0.06))
                    }

                    if showArchiveSpan && task.spanDays(asOf: today) > 1 {
                        miniBadge("跨 \(task.spanDays(asOf: today)) 天", fg: theme.textSecondary, bg: Color.white.opacity(0.06))
                    }
                }

                // 第二行：标签（无标签时给虚线 ＋ 占位）+ 子任务进度 + 附图数 + 备注标记
                HStack(spacing: 6) {
                    if task.tags.isEmpty {
                        Button {
                            showQuickAddTag = true
                        } label: {
                            Text("＋ 标签")
                                .font(.system(size: theme.subFontSize - 0.5))
                                .foregroundStyle(theme.textMuted)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        .foregroundStyle(theme.borderSubtle)
                                )
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $showQuickAddTag, arrowEdge: .bottom) {
                            TaskTagPickerPopover(
                                title: "快速加标签",
                                existingTags: task.tags.map(\.name),
                                allTags: state.allTags,
                                theme: theme
                            ) { tagName in
                                let nextTags = mergedTagNames(existing: task.tags.map(\.name), adding: tagName)
                                state.updateTask(id: task.id, patch: TaskPatch(tags: nextTags))
                                showQuickAddTag = false
                            }
                        }
                    } else {
                        ForEach(task.tags) { tag in
                            let customColor = Color(hex: tag.color)
                            let fg = customColor?.opacity(0.92) ?? theme.textSecondary
                            let bg = customColor?.opacity(0.14) ?? Color.white.opacity(0.075)
                            Button {
                                state.selectedFilterID = nil
                                let same = state.filterQuery.tag.caseInsensitiveCompare(tag.name) == .orderedSame
                                state.filterQuery.tag = same ? "" : tag.name
                                state.refreshReview()
                            } label: {
                                Text(tag.name)
                                    .font(.system(size: theme.subFontSize - 0.5))
                                    .foregroundStyle(fg)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 1.5)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(bg))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !task.subtasks.isEmpty {
                        miniBadge(
                            "☑ \(task.completedSubtaskCount)/\(task.subtasks.count)",
                            fg: theme.textSecondary,
                            bg: Color.white.opacity(0.06)
                        )
                    }
                    if task.totalAttachmentCount > 0 {
                        miniBadge(
                            "🖼 \(task.totalAttachmentCount)",
                            fg: theme.textSecondary,
                            bg: Color.white.opacity(0.06)
                        )
                    }
                    if !task.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text("≡")
                            .font(.system(size: theme.subFontSize, weight: .semibold))
                            .foregroundStyle(theme.textMuted)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // 右侧动作按钮（▶ 开始 / ✓ 完成 / ↺ 重开）
            if !state.batchMode {
                HStack(spacing: 6) {
                    if status == .todo {
                        actionButton(icon: "play.fill", tint: theme.textSecondary, bg: Color.white.opacity(0.06), help: "开始做 (s)") {
                            state.beginTask(id: task.id)
                        }
                    }
                    if status == .done {
                        actionButton(icon: "arrow.uturn.backward", tint: theme.accent, bg: theme.accentSoft, help: "重新打开") {
                            state.reopenTask(id: task.id)
                        }
                    } else {
                        actionButton(
                            icon: "checkmark",
                            tint: status == .doing ? theme.success : theme.textSecondary,
                            bg: status == .doing ? theme.successSoft : Color.white.opacity(0.06),
                            help: "标记完成 (x)"
                        ) {
                            state.completeTask(id: task.id)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, theme.rowVerticalPadding)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            if status == .doing {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.accent)
                    .frame(width: 3)
                    .padding(.vertical, 8)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isFocused || isBatchSelected ? 1.2 : 1)
        )
        .opacity(status == .done ? 0.68 : 1.0)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .onTapGesture {
            if state.batchMode {
                state.toggleBatchSelection(id: task.id)
            } else {
                state.focusedTaskID = task.id
                withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                    state.expandedTaskID = task.id
                }
            }
        }
    }

    @ViewBuilder
    private var rowBackground: some View {
        if isBatchSelected {
            RoundedRectangle(cornerRadius: 13, style: .continuous).fill(theme.accentSoft)
        } else if status == .doing {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.16), theme.accent.opacity(0.04)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        } else {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(isHovered ? theme.surfaceHover : theme.surfaceFill)
        }
    }

    private var borderColor: Color {
        if isBatchSelected || isFocused { return theme.accentBorder }
        if status == .doing { return theme.accent.opacity(0.32) }
        return isHovered ? theme.borderMedium : theme.borderSubtle
    }

    private func miniBadge(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: theme.subFontSize - 0.5, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 5).fill(bg))
    }

    private func actionButton(icon: String, tint: Color, bg: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(bg))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func shortMD(_ stamp: String) -> String {
        stamp.count >= 10 ? String(stamp.dropFirst(5)) : stamp
    }
}

/// 行首正方形项目徽标（emoji 无底色放大；文字带项目色圆角方底；无项目虚线空位）。
public struct ProjectSquareBadge: View {
    let name: String
    let colorHex: String
    let icon: String
    let size: CGFloat
    let theme: DiarioTheme
    var onTap: (() -> Void)? = nil

    public init(
        name: String,
        colorHex: String,
        icon: String,
        size: CGFloat = 36,
        theme: DiarioTheme,
        onTap: (() -> Void)? = nil
    ) {
        self.name = name
        self.colorHex = colorHex
        self.icon = icon
        self.size = size
        self.theme = theme
        self.onTap = onTap
    }

    private var model: Project {
        Project(id: 0, name: name, color: colorHex, icon: icon)
    }

    public var body: some View {
        Group {
            if name.isEmpty {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2.5]))
                    .foregroundStyle(Color.white.opacity(0.16))
                    .overlay(Text("·").foregroundStyle(theme.textMuted))
                    .frame(width: size, height: size)
            } else if model.isEmojiBadge {
                Text(model.badgeText)
                    .font(.system(size: size * 0.62))
                    .frame(width: size, height: size)
            } else {
                let fillColor: Color = Color.white.opacity(0.08)
                let strokeColor: Color = Color.white.opacity(0.16)
                let textColor: Color = theme.textSecondary
                let label = model.badgeText
                let fontSize: CGFloat = label.count <= 2 ? 12.5 : (label.count <= 4 ? 10.5 : 9.5)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(fillColor)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(strokeColor, lineWidth: 1)
                    )
                    .overlay(
                        Text(label)
                            .font(.system(size: fontSize, weight: .semibold))
                            .foregroundStyle(textColor)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .padding(.horizontal, 3)
                    )
                    .frame(width: size, height: size)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }
}

/// 行内玻璃详情卡（查阅与编辑分离）：
/// - 默认展开为纯净只读态：全文标题、Markdown 备注、子任务与元信息均可直接选中复制，无多余快捷加区按钮
/// - 点击「编辑」后切入编辑态，开放标题/备注/子任务增删/附图增删/项目标签日期修改与移入回收站
public struct TaskExpandedEditCard: View {
    @Bindable var state: DiarioAppState
    let task: TaskItem

    @State private var isEditing: Bool = false
    @State private var copiedToast: Bool = false
    @State private var draftTitle: String = ""
    @State private var draftNote: String = ""
    @State private var draftPriority: TaskPriority = .none
    @State private var showNoteEditor: Bool = false
    @State private var showSubtasksEditor: Bool = false
    @State private var expandedSubtaskIDs: Set<Int64> = []
    @State private var editingSubtaskDetailID: Int64? = nil
    @State private var subtaskTitleDrafts: [Int64: String] = [:]
    @State private var subtaskNoteDrafts: [Int64: String] = [:]
    @State private var newSubtaskTitle: String = ""
    @State private var showProjectPicker: Bool = false
    @State private var showTagPicker: Bool = false
    @State private var showStartPicker: Bool = false
    @State private var showEndPicker: Bool = false
    @State private var showDonePicker: Bool = false
    @State private var isTrashHovered: Bool = false
    @State private var isDropTargeted: Bool = false
    @State private var noteEditorController = ComposerEditorController()
    @State private var subtaskEditorController = ComposerEditorController()
    @State private var cardContentWidth: CGFloat = 720
    @AppStorage("diario.noteSubtaskSplitRatio") private var splitRatio: Double = 0.62

    private var theme: DiarioTheme { state.theme }
    private var today: String { DateStamp.today() }
    private var status: TaskStatus { task.status(asOf: today) }
    private var hasNote: Bool { !task.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isEditing {
                editModeContent
            } else {
                readOnlyDetailContent
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            GeometryReader { geo in
                Color.clear
                    .onAppear { cardContentWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, w in
                        if abs(cardContentWidth - w) > 2 { cardContentWidth = w }
                    }
            }
        )
        .background(expandedCardBackground)
        .overlay(alignment: .leading) {
            if status == .doing {
                RoundedRectangle(cornerRadius: 2)
                    .fill(theme.accent)
                    .frame(width: 3)
                    .padding(.vertical, 10)
            }
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(expandedCardBorder, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.18), radius: 12, y: 6)
        .onAppear {
            draftTitle = task.title
            draftNote = task.note
            draftPriority = task.priority
            initEditorVisibility()
            syncSubtaskDrafts()
        }
        .onDisappear {
            // 中途退出（Esc / 切换任务 / 切页）自动保存中间编辑状态，避免丢失未点「完成编辑」的改动
            if isEditing {
                saveEdits()
            }
        }
        .onChange(of: task.title) { _, newVal in
            if !isEditing { draftTitle = newVal }
        }
        .onChange(of: task.note) { _, newVal in
            if !isEditing { draftNote = newVal }
        }
        .onChange(of: task.priority) { _, newVal in
            if !isEditing { draftPriority = newVal }
        }
        .onChange(of: task.subtasks) { _, _ in
            syncSubtaskDrafts()
        }
        .onDrop(of: [.fileURL, .image], isTargeted: $isDropTargeted) { providers in
            guard isEditing else { return false }
            if let subID = editingSubtaskDetailID {
                return handleDroppedImages(providers: providers, subtaskID: subID)
            }
            guard showNoteEditor else { return false }
            return handleDroppedImages(providers: providers, subtaskID: nil)
        }
        .overlay {
            if isEditing && isDropTargeted && (editingSubtaskDetailID != nil || showNoteEditor) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .background(RoundedRectangle(cornerRadius: 16).fill(theme.accent.opacity(0.08)))
            }
        }
    }

    // MARK: - 展开卡状态化通透玻璃底板与描边（与未展开任务行色系严格衔接）

    @ViewBuilder
    private var expandedCardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        ZStack {
            switch status {
            case .doing:
                shape.fill(
                    LinearGradient(
                        colors: [theme.accent.opacity(0.16), theme.accent.opacity(0.05)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            case .done:
                shape.fill(
                    LinearGradient(
                        colors: [theme.success.opacity(0.09), theme.surfaceFill],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
            case .todo:
                shape.fill(theme.surfaceFill)
            }
            shape.fill(
                LinearGradient(
                    colors: [Color.white.opacity(0.055), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private var expandedCardBorder: LinearGradient {
        switch status {
        case .doing:
            return diarioGlassStroke(theme: theme, elevated: false, highlighted: true)
        case .done:
            return LinearGradient(
                colors: [theme.success.opacity(0.45), theme.success.opacity(0.16), Color.white.opacity(0.08)],
                startPoint: .top,
                endPoint: .bottom
            )
        case .todo:
            return diarioGlassStroke(theme: theme, elevated: true, highlighted: false)
        }
    }

    // MARK: - 默认只读查阅态（全文本可选中复制，元信息严格分段区分，无编辑干扰）

    private var hasAnyDateMeta: Bool {
        !task.started.isEmpty || !task.ended.isEmpty || !task.doneAt.isEmpty
    }

    private func collapseCard() {
        withAnimation(.easeOut(duration: 0.16)) { state.expandedTaskID = nil }
    }

    private var readOnlyDetailContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. 顶栏：项目方标 + 左（可自由划选复制的标题、下方仅留标签）+ 右（固定格式日期 + 独立优先级标识 + 复制/编辑）
            HStack(alignment: .top, spacing: 12) {
                ProjectSquareBadge(
                    name: task.projectName,
                    colorHex: task.projectColor,
                    icon: task.projectIcon,
                    size: theme.badgeSize,
                    theme: theme
                ) {
                    collapseCard()
                }

                VStack(alignment: .leading, spacing: 7) {
                    // 标题：原生只读 NSTextView（拖选/双击自由复制；轻点一下直接收起）
                    SelectableMarkdownTextView(
                        text: task.title,
                        accentHex: state.settings.accentColor,
                        fontSize: theme.titleFontSize + 1,
                        fontWeight: .semibold,
                        parseMarkdown: false,
                        onSingleClick: { collapseCard() }
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // 标题下方只留标签（唯一使用圆角胶囊风格，与右上角日期和优先级彻底分离）
                    if !task.tags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(task.tags) { tag in
                                let tc = Color(hex: tag.color)
                                metaReadPill(
                                    tag.name,
                                    fg: tc ?? theme.textSecondary,
                                    bg: tc?.opacity(0.14) ?? Color.white.opacity(0.075)
                                )
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // 右上角固定位：固定格式时间（放在优先级旁）+ 优先级专属标识 + 复制 + 编辑
                HStack(spacing: 8) {
                    if hasAnyDateMeta {
                        HStack(spacing: 10) {
                            if !task.started.isEmpty {
                                dateMetaInline(
                                    icon: "play.fill",
                                    label: "始",
                                    value: task.started,
                                    color: status == .doing ? theme.accent : theme.textSecondary
                                )
                                .help("开始日期：\(task.started)")
                            }
                            if !task.ended.isEmpty {
                                let overdue = task.isOverdue(asOf: today)
                                dateMetaInline(
                                    icon: "clock",
                                    label: "止",
                                    value: task.ended,
                                    color: overdue ? theme.danger : theme.textSecondary
                                )
                                .help("截止日期：\(task.ended)")
                            }
                            if !task.doneAt.isEmpty {
                                dateMetaInline(
                                    icon: "checkmark.circle",
                                    label: "完",
                                    value: task.doneAt,
                                    color: theme.success
                                )
                                .help("完成日期：\(task.doneAt)")
                            }
                        }
                    }

                    priorityBadgeView

                    HStack(spacing: 6) {
                        // 一键复制完整任务内容（模板 A：极简纯文本）
                        Button {
                            TaskCopyFormatter.copyToPasteboard(task)
                            copiedToast = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .milliseconds(1500))
                                copiedToast = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: copiedToast ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11))
                                Text(copiedToast ? "已复制" : "复制")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(copiedToast ? theme.success : theme.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(copiedToast ? theme.successSoft : Color.white.opacity(0.08)))
                        }
                        .buttonStyle(.plain)
                        .help("一键复制完整任务内容")

                        Button {
                            draftTitle = task.title
                            draftNote = task.note
                            draftPriority = task.priority
                            initEditorVisibility()
                            editingSubtaskDetailID = nil
                            syncSubtaskDrafts()
                            withAnimation(.easeInOut(duration: 0.16)) { isEditing = true }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "pencil").font(.system(size: 11))
                                Text("编辑")
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(theme.accentSoft))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .background(
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture { collapseCard() }
            )

            // 4. 内容区（备注与子任务可同时存在；仅一方有值时独占全宽，两者都有且宽度 ≥ 560pt 时左右分栏并排）
            let hasNoteBlock = hasNote || !task.attachments.isEmpty
            let hasSubtaskBlock = !task.subtasks.isEmpty

            if hasNoteBlock && hasSubtaskBlock && cardContentWidth >= 560 {
                let usableW = max(320, cardContentWidth - 46)
                let clamped = min(0.75, max(0.25, splitRatio))
                let rightColWidth = max(160, usableW * (1.0 - clamped))
                HStack(alignment: .top, spacing: 6) {
                    InlineMarkdownContentView(
                        state: state,
                        text: task.note,
                        attachments: task.attachments,
                        fontSize: 12.5,
                        maxImageWidth: max(200, usableW * clamped - 16),
                        maxImageHeight: 180
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)

                    ResizableSplitDivider(
                        ratio: $splitRatio,
                        totalWidth: usableW,
                        theme: theme
                    )

                    VStack(alignment: .leading, spacing: 5) {
                        Text("子任务 (\(task.completedSubtaskCount)/\(task.subtasks.count))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.textMuted)
                        VStack(spacing: 3) {
                            ForEach(task.subtasks) { st in
                                readOnlySubtaskRow(st)
                            }
                        }
                    }
                    .frame(width: rightColWidth, alignment: .leading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                if hasNoteBlock {
                    InlineMarkdownContentView(
                        state: state,
                        text: task.note,
                        attachments: task.attachments,
                        fontSize: 12.5,
                        maxImageWidth: 320,
                        maxImageHeight: 180
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 2)
                }

                if hasSubtaskBlock {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("子任务 (\(task.completedSubtaskCount)/\(task.subtasks.count))")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.textMuted)
                        VStack(spacing: 3) {
                            ForEach(task.subtasks) { st in
                                readOnlySubtaskRow(st)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            // 7. 底部栏：左下角纯灰无框创建时间 + 右下角状态动作
            HStack(alignment: .center, spacing: 8) {
                Text("创建于 \(task.created)")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textMuted)
                    .textSelection(.enabled)

                Spacer()

                if status == .todo {
                    Button("▶ 开始") { state.beginTask(id: task.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))
                }
                if status == .done {
                    Button("↺ 重开") { state.reopenTask(id: task.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(theme.accentSoft))
                } else {
                    Button("✓ 完成") { state.completeTask(id: task.id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.success)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(theme.successSoft))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 右上角独立优先级标识（旗标 + 描边风格，与实心标签胶囊清晰区分）。
    private var priorityBadgeView: some View {
        let col = theme.color(for: task.priority)
        return HStack(spacing: 4) {
            Image(systemName: task.priority == .none ? "flag" : "flag.fill")
                .font(.system(size: 10))
            Text(task.priority.shortLabel)
                .font(.system(size: 11.5, weight: .semibold))
        }
        .foregroundStyle(col)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .overlay(
            Capsule()
                .strokeBorder(col.opacity(task.priority == .none ? 0.35 : 0.65), lineWidth: 1)
        )
        .help("优先级：\(task.priority.shortLabel)")
    }

    /// 固定格式日期条目（无背景框，图标 + 语义前缀 + 等宽 YYYY-MM-DD）。
    private func dateMetaInline(icon: String, label: String, value: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(color.opacity(0.9))
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.textMuted)
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundStyle(color)
                .textSelection(.enabled)
        }
    }

    private func metaReadPill(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(fg)
            .textSelection(.enabled)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(RoundedRectangle(cornerRadius: 6).fill(bg))
    }

    // MARK: - 独立编辑态（点击「编辑」按钮进入）

    private var editModeContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ProjectSquareBadge(
                    name: task.projectName,
                    colorHex: task.projectColor,
                    icon: task.projectIcon,
                    size: theme.badgeSize,
                    theme: theme
                )
                VStack(alignment: .leading, spacing: 4) {
                    TextField("任务标题", text: $draftTitle, axis: .vertical)
                        .textFieldStyle(.plain)
                        .font(.system(size: theme.titleFontSize + 1, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                        .padding(7)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.accentBorder, lineWidth: 1))
                        .onSubmit { saveEdits() }
                    Text("编辑模式 · 创建于 \(task.created)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button("完成编辑") {
                    finishEditing()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent))
                .keyboardShortcut(.return, modifiers: .command)
                .help("完成编辑 (⌘⏎)")
            }

            // 内容编辑区：备注与子任务可同时存在，默认只展开有值的一方，另一方按需一键添加
            VStack(alignment: .leading, spacing: 10) {
                if showNoteEditor {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("备注")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textMuted)
                            Spacer()
                            if !showSubtasksEditor {
                                addSectionButton("＋ 添加子任务") {
                                    withAnimation(.easeInOut(duration: 0.16)) { showSubtasksEditor = true }
                                }
                            }
                        }
                        plainNoteEditorSection
                    }
                }

                if showSubtasksEditor {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text("子任务 (\(task.completedSubtaskCount)/\(task.subtasks.count))")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(theme.textMuted)
                            Spacer()
                            if !showNoteEditor {
                                addSectionButton("＋ 添加备注") {
                                    withAnimation(.easeInOut(duration: 0.16)) { showNoteEditor = true }
                                }
                            }
                        }
                        subtaskEditorSection
                    }
                }
            }

            Divider().overlay(theme.hairline)

            // 元信息编辑栏（项目 / 优先级 / 标签 / 日期 / 移入回收站）
            editMetaBar
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func addSectionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 6).fill(theme.accentSoft))
    }

    /// 只读态单条子任务行：默认单行折叠，有描述/附图时点击行内任意位置展开/收起，标题与描述均可自由划选复制。
    @ViewBuilder
    private func readOnlySubtaskRow(_ st: Subtask) -> some View {
        let isSubExpanded = expandedSubtaskIDs.contains(st.id)
        let hasSubNote = !st.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let toggleExpand: () -> Void = {
            guard st.hasDetail else { return }
            withAnimation(.easeInOut(duration: 0.16)) {
                if expandedSubtaskIDs.contains(st.id) {
                    expandedSubtaskIDs.remove(st.id)
                } else {
                    expandedSubtaskIDs.insert(st.id)
                }
            }
        }

        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Button {
                    state.toggleSubtask(id: st.id, done: !st.done)
                } label: {
                    Image(systemName: st.done ? "checkmark.square.fill" : "square")
                        .font(.system(size: 14))
                        .foregroundStyle(st.done ? theme.accent : theme.textMuted)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                SelectableMarkdownTextView(
                    text: st.title,
                    accentHex: state.settings.accentColor,
                    fontSize: 13,
                    parseMarkdown: false,
                    strikethrough: st.done,
                    muted: st.done,
                    onSingleClick: st.hasDetail ? toggleExpand : nil
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if st.hasDetail {
                    HStack(spacing: 5) {
                        if hasSubNote {
                            Text("≡")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        if !st.attachments.isEmpty {
                            Text("🖼 \(st.attachments.count)")
                                .font(.system(size: 11, weight: .medium))
                        }
                        Image(systemName: isSubExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                    }
                    .foregroundStyle(isSubExpanded ? theme.accent : theme.textMuted)
                    .padding(.top, 1.5)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSubExpanded ? Color.white.opacity(0.035) : .clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                if st.hasDetail { toggleExpand() }
            }

            if st.hasDetail && isSubExpanded {
                InlineMarkdownContentView(
                    state: state,
                    text: st.note,
                    attachments: st.attachments,
                    fontSize: 12,
                    maxImageWidth: 280,
                    maxImageHeight: 150
                )
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 10)
                .padding(.vertical, 2)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.borderMedium)
                        .frame(width: 2)
                }
                .padding(.leading, 26)
                .padding(.trailing, 8)
                .padding(.bottom, 4)
            }
        }
    }

    /// 普通备注编辑区（所见即所得内联图片 + 选中文字格式快捷条，支持 Markdown 与安全内联 HTML）。
    private var plainNoteEditorSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            IMEAwareComposerTextView(
                text: $draftNote,
                placeholder: "支持 Markdown / HTML（如 <span style=\"color:red\">）及 ⌘V 贴图…",
                fontSize: 13,
                monospaced: false,
                autoFocus: false,
                maxInlineImageSize: CGSize(width: 280, height: 150),
                controller: noteEditorController,
                onSubmit: { finishEditing() },
                resolveImage: { filename in
                    resolveAttachmentImage(filename: filename, in: task.attachments)
                },
                onPasteImage: { data, name in
                    guard let img = NSImage(data: data),
                          let att = state.addAttachment(taskID: task.id, subtaskID: nil, data: data, originalName: name)
                    else { return nil }
                    return (InlineMarkdownParser.markdownTag(alt: att.originalName, filename: att.filename), img)
                }
            )
            .frame(minHeight: 90, maxHeight: 220)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.borderMedium, lineWidth: 1))

            HStack(spacing: 6) {
                RichFormatToolbarView(controller: noteEditorController, theme: theme)
                Spacer(minLength: 4)
                Button("＋ 选择图片") { pickImageFromDisk(subtaskID: nil) }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
            }
        }
    }

    /// 子任务编辑区（每条子任务可选展开描述与子任务附图）。
    private var subtaskEditorSection: some View {
        VStack(spacing: 5) {
            ForEach(task.subtasks) { st in
                let isDetailOpen = editingSubtaskDetailID == st.id
                let hasSubNote = !(subtaskNoteDrafts[st.id] ?? st.note).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Button {
                            state.toggleSubtask(id: st.id, done: !st.done)
                        } label: {
                            Image(systemName: st.done ? "checkmark.square.fill" : "square")
                                .font(.system(size: 14))
                                .foregroundStyle(st.done ? theme.accent : theme.textMuted)
                        }
                        .buttonStyle(.plain)

                        TextField("子任务标题", text: subtaskTitleBinding(for: st))
                            .textFieldStyle(.plain)
                            .font(.system(size: 13))
                            .foregroundStyle(st.done ? theme.textMuted : theme.textPrimary)
                            .onSubmit { saveSubtask(st) }

                        Button {
                            saveSubtask(st)
                            withAnimation(.easeInOut(duration: 0.16)) {
                                editingSubtaskDetailID = isDetailOpen ? nil : st.id
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if hasSubNote || !st.attachments.isEmpty {
                                    if hasSubNote { Text("≡") }
                                    if !st.attachments.isEmpty { Text("🖼 \(st.attachments.count)") }
                                } else {
                                    Text("＋ 描述/图")
                                }
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(isDetailOpen || hasSubNote || !st.attachments.isEmpty ? theme.accent : theme.textMuted)
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6)
                                    .fill(isDetailOpen ? theme.accentSoft : Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                        .help(isDetailOpen ? "收起描述与附图编辑" : "添加或编辑此子任务的描述与附图")

                        Button {
                            if editingSubtaskDetailID == st.id { editingSubtaskDetailID = nil }
                            subtaskTitleDrafts.removeValue(forKey: st.id)
                            subtaskNoteDrafts.removeValue(forKey: st.id)
                            state.deleteSubtask(id: st.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)

                    if isDetailOpen {
                        VStack(alignment: .leading, spacing: 6) {
                            IMEAwareComposerTextView(
                                text: subtaskNoteBinding(for: st),
                                placeholder: "可选：添加子任务描述（支持 Markdown / HTML 样式与 ⌘V 贴图）…",
                                fontSize: 12,
                                monospaced: false,
                                autoFocus: false,
                                maxInlineImageSize: CGSize(width: 240, height: 130),
                                controller: subtaskEditorController,
                                onSubmit: { finishEditing() },
                                resolveImage: { filename in
                                    resolveAttachmentImage(filename: filename, in: st.attachments)
                                },
                                onPasteImage: { data, name in
                                    guard let img = NSImage(data: data),
                                          let att = state.addAttachment(taskID: task.id, subtaskID: st.id, data: data, originalName: name)
                                    else { return nil }
                                    return (InlineMarkdownParser.markdownTag(alt: att.originalName, filename: att.filename), img)
                                }
                            )
                            .frame(minHeight: 68, maxHeight: 170)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.055)))
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.borderMedium, lineWidth: 1))

                            HStack(spacing: 6) {
                                RichFormatToolbarView(controller: subtaskEditorController, theme: theme)
                                Spacer(minLength: 4)
                                Button("＋ 选择图片") { pickImageFromDisk(subtaskID: st.id) }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.textSecondary)
                                    .padding(.horizontal, 6.5)
                                    .padding(.vertical, 2)
                                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.07)))
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.white.opacity(0.035)))
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.accentBorder.opacity(0.45), lineWidth: 1))
                        .padding(.leading, 24)
                        .padding(.trailing, 8)
                        .padding(.bottom, 4)
                    }
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textMuted)
                TextField("添加一条子任务，回车确认…", text: $newSubtaskTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textPrimary)
                    .onSubmit {
                        let clean = newSubtaskTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty {
                            state.addSubtask(taskID: task.id, title: clean)
                            newSubtaskTitle = ""
                        }
                    }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.045)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private var editMetaBar: some View {
        let projectModel = Project(id: 0, name: task.projectName, color: task.projectColor, icon: task.projectIcon)
        let hasProject = !task.projectName.isEmpty
        let showGroupDividers = cardContentWidth >= (task.doneAt.isEmpty ? 490 : 580)

        return VStack(alignment: .leading, spacing: 9) {
            // 第 1 行：结构化单值属性（项目 / 优先级 / 日期），统一 28pt 高度基准与玻璃材质
            FlowLayout(spacing: 8) {
                Button {
                    showProjectPicker.toggle()
                } label: {
                    HStack(spacing: 5) {
                        if hasProject && projectModel.isEmojiBadge {
                            Text(projectModel.badgeText)
                                .font(.system(size: 12))
                        } else {
                            Image(systemName: hasProject ? "folder.fill" : "folder")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(hasProject ? theme.accent : theme.textMuted)
                        }
                        Text(hasProject ? task.projectName : "选择项目")
                            .font(.system(size: 12, weight: hasProject ? .medium : .regular))
                            .foregroundStyle(hasProject ? theme.textPrimary : theme.textMuted)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(theme.textMuted)
                    }
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(hasProject ? Color.white.opacity(0.085) : Color.white.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(hasProject ? theme.borderMedium : theme.borderSubtle, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .popover(isPresented: $showProjectPicker, arrowEdge: .bottom) {
                    TaskProjectPickerPopover(
                        currentProject: task.projectName,
                        projects: state.allProjects,
                        theme: theme
                    ) { selectedName in
                        if let selectedName, !selectedName.isEmpty {
                            state.updateTask(id: task.id, patch: TaskPatch(projectName: .set(selectedName)))
                        } else {
                            state.updateTask(id: task.id, patch: TaskPatch(projectName: .clear))
                        }
                        showProjectPicker = false
                    }
                }

                if showGroupDividers {
                    metaGroupDivider
                }

                HStack(spacing: 2) {
                    ForEach(TaskPriority.allCases, id: \.self) { pri in
                        let selected = draftPriority == pri
                        let tint = theme.color(for: pri)
                        Button(pri.shortLabel) {
                            // 编辑态仅修改草稿优先级，等「完成编辑」或中途退出时统一保存，避免卡片立即跳组打断编辑
                            draftPriority = pri
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .foregroundStyle(selected ? theme.textPrimary : tint.opacity(0.88))
                        .padding(.horizontal, 8.5)
                        .frame(height: 23)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? tint.opacity(0.28) : .clear)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(selected ? tint.opacity(0.45) : .clear, lineWidth: 0.5)
                        )
                    }
                }
                .padding(2.5)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.055)))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))

                if showGroupDividers {
                    metaGroupDivider
                }

                HStack(spacing: 6) {
                    editDateChipButton(
                        icon: "play.fill",
                        iconSize: 9,
                        prefix: "始",
                        value: task.started,
                        placeholder: "开始日期",
                        highlight: task.started.isEmpty ? nil : theme.accent,
                        isPresented: $showStartPicker
                    ) {
                        DateStampPickerPopover(title: "开始日期", current: task.started, theme: theme) { next in
                            state.updateTask(id: task.id, patch: TaskPatch(started: next.isEmpty ? .clear : .set(next)))
                            showStartPicker = false
                        }
                    }

                    editDateChipButton(
                        icon: "clock",
                        iconSize: 10.5,
                        prefix: "止",
                        value: task.ended,
                        placeholder: "截止日期",
                        highlight: task.isOverdue(asOf: today) ? theme.danger : (task.ended.isEmpty ? nil : theme.textPrimary),
                        isPresented: $showEndPicker
                    ) {
                        DateStampPickerPopover(title: "截止日期 (DDL)", current: task.ended, theme: theme) { next in
                            state.updateTask(id: task.id, patch: TaskPatch(ended: next.isEmpty ? .clear : .set(next)))
                            showEndPicker = false
                        }
                    }

                    if !task.doneAt.isEmpty {
                        editDateChipButton(
                            icon: "checkmark.circle",
                            iconSize: 10.5,
                            prefix: "完",
                            value: task.doneAt,
                            placeholder: "完成日期",
                            highlight: theme.success,
                            isPresented: $showDonePicker
                        ) {
                            DateStampPickerPopover(title: "完成日期（清空=重开）", current: task.doneAt, theme: theme) { next in
                                state.updateTask(id: task.id, patch: TaskPatch(doneAt: next.isEmpty ? .clear : .set(next)))
                                showDonePicker = false
                            }
                        }
                    }
                }
            }

            // 第 2 行：多值流式标签 + 右侧移入回收站
            HStack(alignment: .top, spacing: 8) {
                HStack(alignment: .top, spacing: 7) {
                    Image(systemName: "tag")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textMuted)
                        .frame(height: 24)

                    FlowLayout(spacing: 6) {
                        ForEach(task.tags) { tag in
                            let customColor = Color(hex: tag.color)
                            HStack(spacing: 4) {
                                Text(tag.name)
                                Button {
                                    let rest = task.tags.filter { $0.id != tag.id }.map(\.name)
                                    state.updateTask(id: task.id, patch: TaskPatch(tags: rest))
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 8.5, weight: .bold))
                                        .opacity(0.78)
                                }
                                .buttonStyle(.plain)
                                .focusEffectDisabled()
                            }
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(customColor ?? theme.textSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(customColor?.opacity(0.14) ?? Color.white.opacity(0.075))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(customColor?.opacity(0.28) ?? theme.borderSubtle, lineWidth: 1)
                            )
                        }

                        Button {
                            showTagPicker = true
                        } label: {
                            Text("＋ 标签")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.textSecondary)
                                .padding(.horizontal, 8)
                                .frame(height: 24)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                                        .foregroundStyle(theme.borderMedium)
                                )
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .popover(isPresented: $showTagPicker, arrowEdge: .bottom) {
                            TaskTagPickerPopover(
                                title: "添加标签",
                                existingTags: task.tags.map(\.name),
                                allTags: state.allTags,
                                theme: theme
                            ) { tagName in
                                let nextTags = mergedTagNames(existing: task.tags.map(\.name), adding: tagName)
                                state.updateTask(id: task.id, patch: TaskPatch(tags: nextTags))
                                showTagPicker = false
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Button {
                    state.softDeleteTask(id: task.id)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5))
                        Text("移入回收站")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(theme.danger.opacity(0.92))
                    .padding(.horizontal, 8)
                    .frame(height: 24)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isTrashHovered ? theme.dangerSoft : .clear)
                    )
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { isTrashHovered = $0 }
            }
        }
    }

    private var metaGroupDivider: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(width: 1, height: 14)
    }

    private func editDateChipButton<PopoverContent: View>(
        icon: String,
        iconSize: CGFloat,
        prefix: String,
        value: String,
        placeholder: String,
        highlight: Color?,
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> PopoverContent
    ) -> some View {
        Button {
            isPresented.wrappedValue = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: iconSize, weight: .semibold))
                    .foregroundStyle((highlight ?? theme.textMuted).opacity(value.isEmpty ? 0.85 : 0.95))
                if value.isEmpty {
                    Text(placeholder)
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(theme.textMuted)
                } else {
                    HStack(spacing: 3) {
                        Text(prefix)
                            .font(.system(size: 11.5))
                            .foregroundStyle((highlight ?? theme.textSecondary).opacity(0.75))
                        Text(shortMD(value))
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(highlight ?? theme.textPrimary)
                    }
                }
            }
            .padding(.horizontal, 9)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(highlight.map { $0.opacity(0.14) } ?? Color.white.opacity(0.05))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(highlight.map { $0.opacity(0.35) } ?? theme.borderSubtle, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .popover(isPresented: isPresented, arrowEdge: .bottom, content: content)
    }

    private func syncSubtaskDrafts() {
        var nextTitles: [Int64: String] = [:]
        var nextNotes: [Int64: String] = [:]
        for st in task.subtasks {
            nextTitles[st.id] = isEditing ? (subtaskTitleDrafts[st.id] ?? st.title) : st.title
            nextNotes[st.id] = isEditing ? (subtaskNoteDrafts[st.id] ?? st.note) : st.note
        }
        subtaskTitleDrafts = nextTitles
        subtaskNoteDrafts = nextNotes
    }

    private func subtaskTitleBinding(for st: Subtask) -> Binding<String> {
        Binding(
            get: { subtaskTitleDrafts[st.id] ?? st.title },
            set: { subtaskTitleDrafts[st.id] = $0 }
        )
    }

    private func subtaskNoteBinding(for st: Subtask) -> Binding<String> {
        Binding(
            get: { subtaskNoteDrafts[st.id] ?? st.note },
            set: { subtaskNoteDrafts[st.id] = $0 }
        )
    }

    private func saveSubtask(_ st: Subtask) {
        let nextTitle = (subtaskTitleDrafts[st.id] ?? st.title).trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = nextTitle.isEmpty ? st.title : nextTitle
        let nextNote = subtaskNoteDrafts[st.id] ?? st.note
        if resolvedTitle != st.title || nextNote != st.note {
            state.updateSubtask(id: st.id, title: resolvedTitle, note: nextNote)
        }
    }

    private func saveDirtySubtasks() {
        for st in task.subtasks {
            saveSubtask(st)
        }
    }

    /// 编辑态默认只展开有值的一方（若都为空则默认展开备注框，另一方通过按钮按需展开）。
    private func initEditorVisibility() {
        let hasAnyNote = hasNote || !task.attachments.isEmpty
        let hasAnySubtasks = !task.subtasks.isEmpty
        showNoteEditor = hasAnyNote || !hasAnySubtasks
        showSubtasksEditor = hasAnySubtasks
    }

    private func finishEditing() {
        guard isEditing else { return }
        saveEdits()
        withAnimation(.easeInOut(duration: 0.16)) { isEditing = false }
    }

    private func saveEdits() {
        let cleanTitle = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        var patch = TaskPatch()
        if !cleanTitle.isEmpty && cleanTitle != task.title { patch.title = cleanTitle }
        if draftPriority != task.priority { patch.priority = draftPriority }
        if draftNote != task.note { patch.note = draftNote }

        // 同步清理编辑框中已被 Backspace 删除的备注内联图片
        for att in task.attachments {
            let ref = "(attachment:\(att.filename))"
            if task.note.contains(ref) && !draftNote.contains(ref) {
                state.deleteAttachment(id: att.id)
            }
        }

        // 同时保存子任务草稿并清理被 Backspace 删除的子任务内联图片
        if !task.subtasks.isEmpty {
            saveDirtySubtasks()
            for st in task.subtasks {
                let nextNote = subtaskNoteDrafts[st.id] ?? st.note
                for att in st.attachments {
                    let ref = "(attachment:\(att.filename))"
                    if st.note.contains(ref) && !nextNote.contains(ref) {
                        state.deleteAttachment(id: att.id)
                    }
                }
            }
        }

        if patch.title != nil || patch.note != nil || patch.priority != nil {
            state.updateTask(id: task.id, patch: patch)
        }
        editingSubtaskDetailID = nil
    }

    private func resolveAttachmentImage(filename: String, in attachments: [TaskAttachment]) -> NSImage? {
        guard let att = attachments.first(where: { $0.filename == filename }) else { return nil }
        return NSImage(contentsOf: state.attachmentFileURL(att))
    }

    /// 追加一条内联图片 Markdown 标签到对应正文（备注或子任务描述），供选图/拖入图片共用。
    private func appendInlineImageTag(_ att: TaskAttachment, subtaskID: Int64?) {
        let tag = InlineMarkdownParser.markdownTag(alt: att.originalName, filename: att.filename)
        if let subID = subtaskID {
            let current = subtaskNoteDrafts[subID] ?? task.subtasks.first(where: { $0.id == subID })?.note ?? ""
            let next = current.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? tag
                : (current.hasSuffix("\n") ? "\(current)\(tag)" : "\(current)\n\(tag)")
            subtaskNoteDrafts[subID] = next
        } else {
            let next = draftNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? tag
                : (draftNote.hasSuffix("\n") ? "\(draftNote)\(tag)" : "\(draftNote)\n\(tag)")
            draftNote = next
        }
    }

    private func pickImageFromDisk(subtaskID: Int64?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK {
            for url in panel.urls {
                if let data = try? Data(contentsOf: url),
                   let att = state.addAttachment(taskID: task.id, subtaskID: subtaskID, data: data, originalName: url.lastPathComponent) {
                    appendInlineImageTag(att, subtaskID: subtaskID)
                }
            }
        }
    }

    private func handleDroppedImages(providers: [NSItemProvider], subtaskID: Int64?) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let data = try? Data(contentsOf: url), NSImage(data: data) != nil else { return }
                    Task { @MainActor in
                        if let att = state.addAttachment(taskID: task.id, subtaskID: subtaskID, data: data, originalName: url.lastPathComponent) {
                            appendInlineImageTag(att, subtaskID: subtaskID)
                        }
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                handled = true
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data, let img = NSImage(data: data),
                          let png = ClipboardImageHelper.pngData(from: img)
                    else { return }
                    Task { @MainActor in
                        if let att = state.addAttachment(taskID: task.id, subtaskID: subtaskID, data: png, originalName: "拖入图片.png") {
                            appendInlineImageTag(att, subtaskID: subtaskID)
                        }
                    }
                }
            }
        }
        return handled
    }

    private func shortMD(_ stamp: String) -> String {
        stamp.count >= 10 ? String(stamp.dropFirst(5)) : stamp
    }
}

/// 将新标签名合并到已有标签列表（忽略大小写去重，避免重复写入）。
private func mergedTagNames(existing: [String], adding: String) -> [String] {
    let clean = adding.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty else { return existing }
    if existing.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
        return existing
    }
    return existing + [clean]
}

/// 紧凑暗黑玻璃项目选择弹层（支持搜索筛选、一键清空归属及直接新建项目）。
private struct TaskProjectPickerPopover: View {
    let currentProject: String
    let projects: [Project]
    let theme: DiarioTheme
    let onSelect: (String?) -> Void

    @State private var query: String = ""
    @State private var hoveredID: Int64? = nil

    private var cleanQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [Project] {
        let q = cleanQuery.lowercased()
        if q.isEmpty { return projects }
        return projects.filter { $0.name.lowercased().contains(q) }
    }

    private var hasExactMatch: Bool {
        guard !cleanQuery.isEmpty else { return true }
        return projects.contains { $0.name.caseInsensitiveCompare(cleanQuery) == .orderedSame }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("所属项目")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                if !currentProject.isEmpty {
                    Button("清空") {
                        onSelect(nil)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.danger)
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.textMuted)
                TextField("搜索或新建项目…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textPrimary)
                    .onSubmit {
                        if let first = filtered.first {
                            onSelect(first.name)
                        } else if !cleanQuery.isEmpty {
                            onSelect(cleanQuery)
                        }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))

            if !cleanQuery.isEmpty && !hasExactMatch {
                createProjectButton(name: cleanQuery)
            }

            if !filtered.isEmpty {
                if filtered.count > 7 {
                    ScrollView(.vertical, showsIndicators: false) {
                        projectRows
                    }
                    .frame(maxHeight: 210)
                } else {
                    projectRows
                }
            } else if cleanQuery.isEmpty {
                Text("暂无项目，输入名称回车新建")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textMuted)
                    .padding(.vertical, 4)
            }
        }
        .padding(10)
        .frame(width: 224)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
    }

    private var projectRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(filtered) { proj in
                let isCurrent = !currentProject.isEmpty && proj.name.caseInsensitiveCompare(currentProject) == .orderedSame
                let isHovered = hoveredID == proj.id
                Button {
                    onSelect(proj.name)
                } label: {
                    HStack(spacing: 7) {
                        if proj.isEmojiBadge {
                            Text(proj.badgeText)
                                .font(.system(size: 12))
                                .frame(width: 15)
                        } else {
                            Image(systemName: "folder.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(isCurrent ? theme.accent : theme.textMuted)
                                .frame(width: 15)
                        }
                        Text(proj.name)
                            .font(.system(size: 12, weight: isCurrent || isHovered ? .medium : .regular))
                            .foregroundStyle(isCurrent ? theme.accent : theme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if isCurrent {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.accent)
                        }
                        Text("\(proj.taskCount)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.textMuted)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHovered ? theme.accentSoft : (isCurrent ? Color.white.opacity(0.06) : Color.white.opacity(0.025)))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isHovered ? theme.accentBorder : .clear, lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .onHover { inside in
                    hoveredID = inside ? proj.id : (hoveredID == proj.id ? nil : hoveredID)
                }
            }
        }
    }

    private func createProjectButton(name: String) -> some View {
        Button {
            onSelect(name)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 11.5))
                Text("新建「\(name)」")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Spacer()
            }
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.accentSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
    }
}

/// 紧凑暗黑玻璃标签添加弹层（固定窄宽 + 贴合内容高度，列表行与编辑态共用）。
private struct TaskTagPickerPopover: View {
    let title: String
    let existingTags: [String]
    let allTags: [Tag]
    let theme: DiarioTheme
    let onPick: (String) -> Void

    @State private var input: String = ""
    @State private var hoveredTagID: Int64? = nil

    private var cleanedInput: String {
        var trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasPrefix("#") {
            trimmed.removeFirst()
        }
        return trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var candidates: [Tag] {
        let q = cleanedInput.lowercased()
        let available = allTags.filter { tag in
            !existingTags.contains { $0.caseInsensitiveCompare(tag.name) == .orderedSame }
        }
        let filtered = q.isEmpty ? available : available.filter { $0.name.lowercased().contains(q) }
        return Array(filtered.prefix(16))
    }

    private var shouldOfferCreate: Bool {
        let clean = cleanedInput
        guard !clean.isEmpty else { return false }
        let existsInAll = allTags.contains { $0.name.caseInsensitiveCompare(clean) == .orderedSame }
        let existsOnTask = existingTags.contains { $0.caseInsensitiveCompare(clean) == .orderedSame }
        return !existsInAll && !existsOnTask
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Text("回车添加")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.textMuted)
            }

            HStack(spacing: 6) {
                Image(systemName: "tag")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.textMuted)
                TextField("输入或筛选标签…", text: $input)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textPrimary)
                    .onSubmit {
                        if !cleanedInput.isEmpty {
                            onPick(cleanedInput)
                        }
                    }
                if !input.isEmpty {
                    Button { input = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.textMuted)
                    }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))

            if shouldOfferCreate {
                Button {
                    onPick(cleanedInput)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 11.5))
                        Text("新建并添加「\(cleanedInput)」")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                        Spacer()
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.accentSoft))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
            }

            if !candidates.isEmpty {
                FlowLayout(spacing: 5) {
                    ForEach(candidates) { tag in
                        candidateTagButton(tag)
                    }
                }
                // 显式锁定候选区宽度，防止 NSPopover 探测最小尺寸时按单列竖排撑大弹层留白
                .frame(width: 214, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(11)
        .frame(width: 236)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
    }

    private func candidateTagButton(_ tag: Tag) -> some View {
        let customColor = Color(hex: tag.color)
        let isHovered = hoveredTagID == tag.id
        let fg: Color = customColor ?? (isHovered ? theme.textPrimary : theme.textSecondary)
        let bg: Color = isHovered
            ? (customColor?.opacity(0.24) ?? theme.accentSoft)
            : (customColor?.opacity(0.14) ?? Color.white.opacity(0.07))
        let stroke: Color = isHovered
            ? (customColor?.opacity(0.55) ?? theme.accentBorder)
            : (customColor?.opacity(0.25) ?? theme.borderSubtle)

        return Button {
            onPick(tag.name)
        } label: {
            Text(tag.name)
                .font(.system(size: 11.5, weight: isHovered ? .semibold : .medium))
                .foregroundStyle(fg)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(bg))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { inside in
            hoveredTagID = inside ? tag.id : (hoveredTagID == tag.id ? nil : hoveredTagID)
        }
    }
}

/// 纯日期选择浮层（支持日历点选、快捷「今天 / 明天」、以及「清空日期」）。
public struct DateStampPickerPopover: View {
    let title: String
    let current: String
    let theme: DiarioTheme
    let onCommit: (String) -> Void

    @State private var pickedDate: Date

    public init(title: String, current: String, theme: DiarioTheme = DiarioTheme(), onCommit: @escaping (String) -> Void) {
        self.title = title
        self.current = current
        self.theme = theme
        self.onCommit = onCommit
        self._pickedDate = State(initialValue: DateStamp.date(from: current) ?? Date())
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                Text(DateStamp.string(from: pickedDate))
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.accent)
            }

            DatePicker("", selection: $pickedDate, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(theme.accent)

            Divider().overlay(theme.hairline)

            HStack(spacing: 6) {
                dateQuickButton("今天") { onCommit(DateStamp.today()) }
                if let tomorrow = DateStamp.addingDays(1, to: DateStamp.today()) {
                    dateQuickButton("明天") { onCommit(tomorrow) }
                }
                Spacer()
                if !current.isEmpty {
                    Button("清空") { onCommit("") }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.danger)
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.dangerSoft))
                }
                Button("确定") { onCommit(DateStamp.string(from: pickedDate)) }
                    .buttonStyle(.plain)
                    .focusEffectDisabled()
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(theme.accent))
            }
        }
        .padding(12)
        .frame(width: 280)
        .fixedSize(horizontal: false, vertical: true)
        .preferredColorScheme(.dark)
    }

    private func dateQuickButton(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .focusEffectDisabled()
            .font(.system(size: 11.5))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

/// 模板 A：一键复制任务完整内容（极简纯文本，空项自动省略）。
public enum TaskCopyFormatter {
    public static func plainText(for task: TaskItem) -> String {
        var lines: [String] = [task.title]

        var metaParts: [String] = []
        if !task.projectName.isEmpty { metaParts.append("项目：\(task.projectName)") }
        if task.priority != .none { metaParts.append(task.priority.shortLabel) }
        if !task.tags.isEmpty {
            metaParts.append(task.tags.map { "#\($0.name)" }.joined(separator: " "))
        }
        if !task.started.isEmpty { metaParts.append("始 \(task.started)") }
        if !task.ended.isEmpty { metaParts.append("止 \(task.ended)") }
        if !task.doneAt.isEmpty { metaParts.append("完 \(task.doneAt)") }
        if !metaParts.isEmpty {
            lines.append(metaParts.joined(separator: " | "))
        }

        let trimmedNote = task.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            lines.append("备注：")
            lines.append(trimmedNote)
        }

        if !task.subtasks.isEmpty {
            lines.append("子任务：")
            for st in task.subtasks {
                lines.append("\(st.done ? "[x]" : "[ ]") \(st.title)")
                let subNote = st.note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !subNote.isEmpty {
                    for nl in subNote.split(separator: "\n", omittingEmptySubsequences: false) {
                        lines.append("    \(nl)")
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    public static func copyToPasteboard(_ task: TaskItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(plainText(for: task), forType: .string)
    }
}

/// 原生只读 NSTextView 文本/备注渲染器：
/// - 完整支持跨行自由拖拽选择、双击选词、⌘C 复制与右键菜单
/// - 可选渲染 Markdown 粗体/斜体/行内代码/列表项并自动识别可点击 URL 链接
/// - 可选 `onSingleClick`：轻点未划选文本时触发折叠（拖拽划选/双击选词绝不误触发）
public struct SelectableMarkdownTextView: NSViewRepresentable {
    let text: String
    let accentHex: String
    var fontSize: CGFloat = 12.5
    var fontWeight: NSFont.Weight = .regular
    var parseMarkdown: Bool = true
    var strikethrough: Bool = false
    var muted: Bool = false
    var onSingleClick: (() -> Void)? = nil

    public init(
        text: String,
        accentHex: String = AppSettings.defaultAccentHex,
        fontSize: CGFloat = 12.5,
        fontWeight: NSFont.Weight = .regular,
        parseMarkdown: Bool = true,
        strikethrough: Bool = false,
        muted: Bool = false,
        onSingleClick: (() -> Void)? = nil
    ) {
        self.text = text
        self.accentHex = accentHex
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.parseMarkdown = parseMarkdown
        self.strikethrough = strikethrough
        self.muted = muted
        self.onSingleClick = onSingleClick
    }

    public func makeNSView(context: Context) -> SelectableNoteNSTextView {
        let tv = SelectableNoteNSTextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isRichText = true
        tv.textContainerInset = .zero
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainer?.widthTracksTextView = true
        tv.isHorizontallyResizable = false
        tv.isVerticallyResizable = false
        tv.onSingleClick = onSingleClick
        tv.linkTextAttributes = [
            .foregroundColor: NSColor(red: 0.576, green: 0.773, blue: 0.992, alpha: 1.0),
            .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
        tv.textStorage?.setAttributedString(buildAttributedString())
        return tv
    }

    public func updateNSView(_ tv: SelectableNoteNSTextView, context: Context) {
        tv.onSingleClick = onSingleClick
        let next = buildAttributedString()
        if tv.attributedString() != next {
            tv.textStorage?.setAttributedString(next)
        }
    }

    public func sizeThatFits(_ proposal: ProposedViewSize, nsView tv: SelectableNoteNSTextView, context: Context) -> CGSize? {
        // 严格过滤 nil / 0 / .infinity，绝不把无穷大喂给 NSTextContainer 或返还给 SwiftUI 引发卡片收缩
        let proposedW = proposal.width
        let layoutW: CGFloat
        if let w = proposedW, w.isFinite, w > 1 {
            layoutW = w
        } else {
            layoutW = max(240, tv.bounds.width > 1 ? tv.bounds.width : 480)
        }
        guard let tc = tv.textContainer, let lm = tv.layoutManager else { return nil }
        tc.containerSize = NSSize(width: layoutW, height: .greatestFiniteMagnitude)
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc)
        let resolvedW: CGFloat
        if let w = proposedW, w.isFinite, w > 0 {
            resolvedW = w
        } else if proposedW == 0 {
            resolvedW = 80
        } else {
            resolvedW = min(layoutW, max(80, ceil(used.width) + 2))
        }
        return CGSize(width: resolvedW, height: max(18, ceil(used.height) + 2))
    }

    private func buildAttributedString() -> NSAttributedString {
        let result = NSMutableAttributedString()
        let baseFont = NSFont.systemFont(ofSize: fontSize, weight: fontWeight)
        let baseColor = muted
            ? NSColor(red: 0.56, green: 0.58, blue: 0.64, alpha: 1.0)
            : NSColor(red: 0.945, green: 0.953, blue: 0.973, alpha: 1.0)
        let accentNS = Color(hex: accentHex).map { NSColor($0) } ?? NSColor(red: 0.655, green: 0.580, blue: 1.0, alpha: 1.0)
        let para = NSMutableParagraphStyle()
        para.lineSpacing = parseMarkdown ? 3.5 : 2.0

        if !parseMarkdown {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: baseColor,
                .paragraphStyle: para,
            ]
            if strikethrough {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = baseColor
            }
            return NSAttributedString(string: text, attributes: attrs)
        }

        let parsedLines = RichNoteParser.parse(text, baseFontSize: Double(fontSize))
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

        for (idx, parsedLine) in parsedLines.enumerated() {
            if idx > 0 {
                result.append(NSAttributedString(string: "\n", attributes: [.font: baseFont, .paragraphStyle: para]))
            }

            let linePara = NSMutableParagraphStyle()
            linePara.lineSpacing = 3.5
            switch parsedLine.kind {
            case .heading(let level):
                linePara.paragraphSpacingBefore = idx > 0 ? (level <= 2 ? 5 : 3) : 0
                linePara.paragraphSpacing = 2
            case .quote:
                linePara.headIndent = 10
                linePara.firstLineHeadIndent = 0
            default:
                break
            }

            let lineAttr = NSMutableAttributedString()
            switch parsedLine.kind {
            case .bullet:
                lineAttr.append(NSAttributedString(
                    string: "• ",
                    attributes: [.font: baseFont, .foregroundColor: accentNS, .paragraphStyle: linePara]
                ))
            case .quote:
                lineAttr.append(NSAttributedString(
                    string: "│ ",
                    attributes: [.font: baseFont, .foregroundColor: accentNS.withAlphaComponent(0.7), .paragraphStyle: linePara]
                ))
            case .paragraph, .heading:
                break
            }

            for run in parsedLine.runs {
                let runSize = CGFloat(run.style.fontSize ?? Double(fontSize))
                var runFont: NSFont
                if run.style.code {
                    runFont = NSFont.monospacedSystemFont(ofSize: max(9, runSize - 0.5), weight: run.style.bold ? .semibold : .regular)
                } else {
                    runFont = NSFont.systemFont(ofSize: runSize, weight: run.style.bold ? .bold : fontWeight)
                }
                if run.style.italic {
                    runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask)
                }

                let fgColor: NSColor
                if let hex = run.style.colorHex, let c = Color(hex: hex) {
                    fgColor = NSColor(c)
                } else if run.style.code {
                    fgColor = accentNS
                } else {
                    fgColor = baseColor
                }

                var attrs: [NSAttributedString.Key: Any] = [
                    .font: runFont,
                    .foregroundColor: fgColor,
                    .paragraphStyle: linePara,
                ]
                if let bgHex = run.style.backgroundHex, let bgColor = Color(hex: bgHex) {
                    attrs[.backgroundColor] = NSColor(bgColor).withAlphaComponent(0.24)
                } else if run.style.code {
                    attrs[.backgroundColor] = NSColor.white.withAlphaComponent(0.08)
                }
                if run.style.underline {
                    attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
                }
                if run.style.strikethrough {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                    attrs[.strikethroughColor] = fgColor
                }
                lineAttr.append(NSAttributedString(string: run.text, attributes: attrs))
            }

            // 补全裸 URL 自动可点击链接
            if let detector {
                let nsStr = lineAttr.string as NSString
                for match in detector.matches(in: lineAttr.string, options: [], range: NSRange(location: 0, length: nsStr.length)) {
                    if let url = match.url {
                        lineAttr.addAttribute(.link, value: url, range: match.range)
                    }
                }
            }
            result.append(lineAttr)
        }
        return result
    }
}

/// 阻止父级窗口拖动抢走鼠标划选事件，确保在主窗与悬浮窗内都能流畅划选复制任意文字；
/// 并支持「纯轻点无选区时回调收起」，与拖拽划选/双击选词零冲突。
public final class SelectableNoteNSTextView: NSTextView {
    public var onSingleClick: (() -> Void)?

    public override var mouseDownCanMoveWindow: Bool { false }

    public override var intrinsicContentSize: NSSize {
        NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }

    public override func mouseDown(with event: NSEvent) {
        let hadSelection = selectedRange().length > 0
        let downPoint = convert(event.locationInWindow, from: nil)
        let clickCount = event.clickCount
        super.mouseDown(with: event)
        guard let onSingleClick, clickCount == 1, !hadSelection else { return }
        guard selectedRange().length == 0 else { return }
        if let upEvent = window?.currentEvent {
            let upPoint = convert(upEvent.locationInWindow, from: nil)
            if hypot(upPoint.x - downPoint.x, upPoint.y - downPoint.y) <= 4 {
                onSingleClick()
            }
        } else {
            onSingleClick()
        }
    }
}

/// 内联 Markdown 图文混排只读渲染器（主窗展开卡备注、子任务展开描述、`⌥D` 悬浮窗详情共用）：
/// - 按 `![alt](attachment:<filename>)` 在原文对应位置交错渲染可划选文本与高清等比图片块
/// - 点击任意图片打开高清大图查看器；未在正文中引用的存量附图自动在末尾兜底展示
public struct InlineMarkdownContentView: View {
    @Bindable var state: DiarioAppState
    let text: String
    let attachments: [TaskAttachment]
    var fontSize: CGFloat = 12.5
    var maxImageWidth: CGFloat = 320
    var maxImageHeight: CGFloat = 180
    var onOpenImage: ((TaskAttachment) -> Void)? = nil

    public init(
        state: DiarioAppState,
        text: String,
        attachments: [TaskAttachment],
        fontSize: CGFloat = 12.5,
        maxImageWidth: CGFloat = 320,
        maxImageHeight: CGFloat = 180,
        onOpenImage: ((TaskAttachment) -> Void)? = nil
    ) {
        self.state = state
        self.text = text
        self.attachments = attachments
        self.fontSize = fontSize
        self.maxImageWidth = maxImageWidth
        self.maxImageHeight = maxImageHeight
        self.onOpenImage = onOpenImage
    }

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        let parsed = InlineMarkdownParser.parse(text: text, attachments: attachments)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(parsed.segments.enumerated()), id: \.offset) { _, segment in
                switch segment {
                case .text(let chunk):
                    SelectableMarkdownTextView(
                        text: chunk,
                        accentHex: state.settings.accentColor,
                        fontSize: fontSize
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .image(_, let att):
                    inlineImageBlock(att)
                case .table(let table):
                    MarkdownTableRenderedView(
                        table: table,
                        theme: theme,
                        accentHex: state.settings.accentColor,
                        fontSize: max(11, fontSize - 0.5)
                    )
                case .mathBlock(let formula):
                    MathFormulaRenderedView(
                        formula: formula,
                        theme: theme,
                        fontSize: max(13.5, fontSize + 2.5)
                    )
                }
            }

            if !parsed.unreferenced.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(parsed.unreferenced) { att in
                            fallbackThumb(att)
                        }
                    }
                }
            }
        }
    }

    private func openLightbox(_ att: TaskAttachment) {
        if let onOpenImage {
            onOpenImage(att)
        } else {
            state.lightboxAttachment = att
        }
    }

    private func inlineImageBlock(_ att: TaskAttachment) -> some View {
        let url = state.attachmentFileURL(att)
        let screenScale = NSScreen.main?.backingScaleFactor ?? 2.0
        return Button {
            openLightbox(att)
        } label: {
            Group {
                if let loaded = ClipboardImageHelper.loadFullResolutionCGImage(from: url) {
                    let nativeW = loaded.pixelSize.width / screenScale
                    let nativeH = loaded.pixelSize.height / screenScale
                    let ratio = min(1.0, min(maxImageWidth / max(1, nativeW), maxImageHeight / max(1, nativeH)))
                    let w = max(48, nativeW * ratio)
                    let h = max(32, nativeH * ratio)
                    Image(decorative: loaded.cgImage, scale: screenScale, orientation: .up)
                        .interpolation(.high)
                        .resizable()
                        .aspectRatio(nativeW / max(1, nativeH), contentMode: .fit)
                        .frame(maxWidth: w, maxHeight: h)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(theme.borderMedium, lineWidth: 1)
                        )
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "photo")
                        Text(att.originalName)
                            .lineLimit(1)
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                }
            }
        }
        .buttonStyle(.plain)
        .help("点击查看高清大图（\(att.originalName)）")
    }

    private func fallbackThumb(_ att: TaskAttachment) -> some View {
        let url = state.attachmentFileURL(att)
        let screenScale = NSScreen.main?.backingScaleFactor ?? 2.0
        return Button {
            openLightbox(att)
        } label: {
            VStack(spacing: 0) {
                if let loaded = ClipboardImageHelper.loadFullResolutionCGImage(from: url) {
                    Image(decorative: loaded.cgImage, scale: screenScale, orientation: .up)
                        .interpolation(.high)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 96, height: 64)
                        .clipped()
                } else {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 96, height: 64)
                        .overlay(Image(systemName: "photo").foregroundStyle(theme.textMuted))
                }
                Text(att.originalName)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.textSecondary)
                    .lineLimit(1)
                    .frame(width: 92, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.45))
            }
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(theme.borderMedium, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help("点击查看高清大图（\(att.originalName)）")
    }
}

/// 备注与子任务双栏之间的可拖拽分隔线（悬停切左右缩放光标、拖拽实时调占比并持久化、双击恢复默认 62:38）。
public struct ResizableSplitDivider: View {
    @Binding var ratio: Double
    let totalWidth: CGFloat
    let theme: DiarioTheme

    @State private var isHovered = false
    @State private var cursorPushed = false
    @State private var dragStartRatio: Double? = nil

    public var body: some View {
        ZStack {
            Color.clear
            RoundedRectangle(cornerRadius: 1)
                .fill((isHovered || dragStartRatio != nil) ? theme.accent.opacity(0.75) : theme.hairline)
                .frame(width: (isHovered || dragStartRatio != nil) ? 2 : 1)
        }
        .frame(width: 10)
        .frame(minHeight: 36, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                if !cursorPushed {
                    NSCursor.resizeLeftRight.push()
                    cursorPushed = true
                }
            } else if cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .onDisappear {
            if cursorPushed {
                NSCursor.pop()
                cursorPushed = false
            }
        }
        .onTapGesture(count: 2) {
            withAnimation(.easeInOut(duration: 0.16)) {
                ratio = 0.62
            }
        }
        .gesture(
            // 必须使用全局坐标系：分隔线自身在拖拽中会随 ratio 横移，局部坐标会导致 translation 抖动
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    if dragStartRatio == nil {
                        dragStartRatio = ratio
                    }
                    let base = dragStartRatio ?? ratio
                    let deltaRatio = Double(value.translation.width / max(240, totalWidth))
                    ratio = min(0.75, max(0.25, base + deltaRatio))
                }
                .onEnded { _ in
                    dragStartRatio = nil
                }
        )
        .help("拖拽调整左右占比（双击恢复默认）")
    }
}

/// 保留原名别名，统一转发到原生可自由划选复制的 NSTextView 渲染器。
public struct MarkdownNoteRenderedView: View {
    let text: String
    let theme: DiarioTheme

    public init(text: String, theme: DiarioTheme) {
        self.text = text
        self.theme = theme
    }

    public var body: some View {
        SelectableMarkdownTextView(text: text, accentHex: theme.accentHex)
    }
}

/// 从 macOS 剪贴板无损提取图片原始字节（供展开卡与 ⌥Space 速记窗共用）：
/// 优先保留原图文件字节 / 原始 PNG 字节，绝不绕 NSImage.tiffRepresentation 降采样变糊。
public enum ClipboardImageHelper {
    private static let jpegType = NSPasteboard.PasteboardType("public.jpeg")
    private static let heicType = NSPasteboard.PasteboardType("public.heic")

    /// 检测剪贴板当前是否包含真实图片（本地图片文件或 PNG/JPEG/HEIC/TIFF 图像数据）。
    public static func hasImageOnPasteboard() -> Bool {
        let pb = NSPasteboard.general
        if firstImageFileURL(from: pb) != nil { return true }
        let imageTypes: [NSPasteboard.PasteboardType] = [.png, jpegType, heicType, .tiff]
        return pb.availableType(from: imageTypes) != nil
    }

    public static func readImageFromPasteboard() -> (data: Data, name: String)? {
        let pb = NSPasteboard.general

        // 1. 优先读取本地图片文件原始无损字节（访达复制图片文件时通常同时带文件名 .string）
        if let url = firstImageFileURL(from: pb), let data = try? Data(contentsOf: url) {
            return (data, url.lastPathComponent)
        }

        let stamp = timestampSuffix()

        // 2. 优先直接读取剪贴板原始 PNG 字节流（完整保留 Retina 2x 像素，零重编码损失）
        if let pngData = pb.data(forType: .png), !pngData.isEmpty {
            return (pngData, "剪贴板截图_\(stamp).png")
        }

        // 3. 读取 JPEG / HEIC 原始字节
        if let jpgData = pb.data(forType: jpegType), !jpgData.isEmpty {
            return (jpgData, "剪贴板图片_\(stamp).jpg")
        }
        if let heicData = pb.data(forType: heicType), !heicData.isEmpty {
            return (heicData, "剪贴板图片_\(stamp).heic")
        }

        // 4. 读取 TIFF 并直接通过 NSBitmapImageRep 转无损 PNG（保留原始像素尺寸）
        if let tiffData = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiffData),
           let png = rep.representation(using: .png, properties: [:]) {
            return (png, "剪贴板截图_\(stamp).png")
        }

        // 5. 最后兜底 NSImage
        if let img = NSImage(pasteboard: pb), let png = pngData(from: img) {
            return (png, "剪贴板截图_\(stamp).png")
        }
        return nil
    }

    public static func pngData(from image: NSImage) -> Data? {
        // 优先取最高像素密度的位图表示，避免按 1x point 尺寸降采样
        if let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let rep = NSBitmapImageRep(cgImage: cgImage)
            if let png = rep.representation(using: .png, properties: [:]) {
                return png
            }
        }
        guard let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff)
        else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private final class CachedCGImageEntry {
        let cgImage: CGImage
        let pixelSize: CGSize
        init(cgImage: CGImage, pixelSize: CGSize) {
            self.cgImage = cgImage
            self.pixelSize = pixelSize
        }
    }

    private nonisolated(unsafe) static let imageCache: NSCache<NSString, CachedCGImageEntry> = {
        let c = NSCache<NSString, CachedCGImageEntry>()
        c.countLimit = 48
        return c
    }()

    /// 无损加载本地图片文件的 CGImage 与真实像素尺寸（带内存缓存，避免窗口拖拽缩放时 60fps 反复同步磁盘解码导致卡顿抽搐）。
    public static func loadFullResolutionCGImage(from url: URL) -> (cgImage: CGImage, pixelSize: CGSize)? {
        let key = url.path as NSString
        if let cached = imageCache.object(forKey: key) {
            return (cached.cgImage, cached.pixelSize)
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let size = CGSize(width: cg.width, height: cg.height)
        imageCache.setObject(CachedCGImageEntry(cgImage: cg, pixelSize: size), forKey: key)
        return (cg, size)
    }

    private static func firstImageFileURL(from pb: NSPasteboard) -> URL? {
        guard let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] else {
            return nil
        }
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp"]
        for url in urls where url.isFileURL {
            if imageExts.contains(url.pathExtension.lowercased()) {
                return url
            }
        }
        return nil
    }

    private static func timestampSuffix() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HHmmss"
        return formatter.string(from: Date())
    }
}
