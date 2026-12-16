import DiarioCore
import SwiftUI

/// Diario 两栏 Liquid Glass 纯暗黑主窗口根视图：
/// - 顶栏搜索与「批量 / 新建」由原生 NSTitlebarAccessoryViewController 承载，与交通灯精确居中齐平且点击零拦截
/// - 左侧边栏通过边线中部的定制玻璃小按钮平滑折叠/展开（也支持 ⌥⌘S）
public struct MainWindowView: View {
    @Bindable var state: DiarioAppState

    @State private var draggingSidebarStartWidth: CGFloat? = nil
    @State private var isEdgeButtonHovered: Bool = false

    public init(state: DiarioAppState) {
        self.state = state
    }

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        ZStack {
            LiquidDarkCanvasBackground(theme: theme)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)

                // 两栏主体 + 边线居中折叠小按钮
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        if !state.sidebarCollapsed {
                            SidebarView(state: state)
                                .frame(width: state.sidebarWidth)
                                .transition(.move(edge: .leading).combined(with: .opacity))

                            // 分栏线（可拖拽调宽）
                            Rectangle()
                                .fill(theme.hairline)
                                .frame(width: 1)
                                .overlay(
                                    Rectangle()
                                        .fill(Color.clear)
                                        .frame(width: 8)
                                        .contentShape(Rectangle())
                                        .cursor(.resizeLeftRight)
                                        .gesture(
                                            DragGesture(minimumDistance: 1)
                                                .onChanged { val in
                                                    if draggingSidebarStartWidth == nil {
                                                        draggingSidebarStartWidth = state.sidebarWidth
                                                    }
                                                    let next = (draggingSidebarStartWidth ?? 248) + val.translation.width
                                                    state.sidebarWidth = min(360, max(200, next))
                                                }
                                                .onEnded { _ in
                                                    state.updateSidebarWidth(state.sidebarWidth)
                                                    draggingSidebarStartWidth = nil
                                                }
                                        )
                                )
                        }

                        // 右侧宽敞主画布
                        ZStack(alignment: .bottom) {
                            Group {
                                switch state.selectedTab {
                                case .todo:
                                    TodoBoardView(state: state)
                                case .review:
                                    ReviewTimelineView(state: state)
                                case .manage:
                                    ManageView(state: state)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)

                            // 底部浮层区：批量操作浮条 + 5 秒撤销气泡 + 错误提示
                            VStack(spacing: 8) {
                                if let err = state.errorMessage {
                                    errorToast(err)
                                }
                                if let undo = state.undoBanner {
                                    undoToast(undo)
                                }
                                if state.batchMode && state.selectedTab != .manage {
                                    batchBottomBar
                                }
                            }
                            .padding(.horizontal, 24)
                            .padding(.bottom, 16)
                        }
                    }

                    // 左栏边线中部的定制暗黑玻璃折叠/展开小按钮
                    sidebarEdgeToggleButton
                }
            }

            // 弹窗层 1：顶部「＋ 新建」轻弹窗（与 ⌥Space 速记共用同一组件）
            if state.showComposerSheet {
                Color.black.opacity(0.54)
                    .ignoresSafeArea()
                    .onTapGesture { state.showComposerSheet = false }
                QuickComposerView(state: state, headerSubtitle: "⌘N") {
                    state.showComposerSheet = false
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // 弹窗层 2：批量编辑弹层
            if state.showBatchEditSheet {
                Color.black.opacity(0.56)
                    .ignoresSafeArea()
                    .onTapGesture { state.showBatchEditSheet = false }
                BatchEditSheetView(state: state)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }

            // 弹窗层 3：附图大图预览
            if let att = state.lightboxAttachment {
                ImageLightboxOverlay(state: state, attachment: att)
                    .transition(.opacity)
            }
        }
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
    }

    // MARK: - 边线居中折叠/展开按钮（与暗黑玻璃风格一致）

    private var sidebarEdgeToggleButton: some View {
        let offsetX: CGFloat = state.sidebarCollapsed ? 0 : (state.sidebarWidth - 9)
        return Button {
            withAnimation(.spring(response: 0.24, dampingFraction: 0.86)) {
                state.toggleSidebar()
            }
        } label: {
            Image(systemName: state.sidebarCollapsed ? "chevron.right" : "chevron.left")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isEdgeButtonHovered ? theme.accent : theme.textSecondary)
                .frame(width: 18, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(theme.surfaceElevated.opacity(isEdgeButtonHovered ? 0.96 : 0.78))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(
                            isEdgeButtonHovered
                                ? diarioGlassStroke(theme: theme, elevated: true, highlighted: true)
                                : diarioGlassStroke(theme: theme, elevated: true, highlighted: false),
                            lineWidth: 1
                        )
                )
                .shadow(color: Color.black.opacity(0.28), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { isEdgeButtonHovered = $0 }
        .offset(x: offsetX)
        .help(state.sidebarCollapsed ? "展开侧边栏 (⌥⌘S)" : "收起侧边栏 (⌥⌘S)")
    }

    // MARK: - 底部浮层组件

    private var batchBottomBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(state.selectedBatchIDs.count) 项任务")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.accent)
            Spacer()
            Button("✓ 标记完成") { state.applyBatchComplete() }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.success)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.successSoft))
                .disabled(state.selectedBatchIDs.isEmpty)

            Button("✎ 批量编辑") { state.showBatchEditSheet = true }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent))
                .disabled(state.selectedBatchIDs.isEmpty)

            Button("移入回收站") { state.applyBatchSoftDelete() }
                .buttonStyle(.plain)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(theme.danger)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.dangerSoft))
                .disabled(state.selectedBatchIDs.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .diarioGlassCard(theme: theme, cornerRadius: 14, elevated: true, highlighted: true)
        .shadow(color: Color.black.opacity(0.45), radius: 22, y: 8)
    }

    private func undoToast(_ banner: UndoBannerState) -> some View {
        HStack(spacing: 12) {
            Text(banner.message)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.textPrimary)
            Spacer()
            Button("撤销 (\(banner.remainingSeconds)s)") {
                state.undoLastBatch()
            }
            .buttonStyle(.plain)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(theme.accentSoft))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 420)
        .diarioGlassCard(theme: theme, cornerRadius: 12, elevated: true, highlighted: true)
        .shadow(color: Color.black.opacity(0.42), radius: 18, y: 6)
    }

    private func errorToast(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(theme.danger)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.textPrimary)
            Spacer()
            Button("知道了") { state.errorMessage = nil }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.textSecondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(maxWidth: 480)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(red: 0.22, green: 0.10, blue: 0.12).opacity(0.95)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.danger.opacity(0.55), lineWidth: 1))
    }
}

private extension View {
    func cursor(_ cursor: NSCursor) -> some View {
        onHover { inside in
            if inside { cursor.push() } else { NSCursor.pop() }
        }
    }
}

/// 顶栏左侧原生 Titlebar Accessory：搜索胶囊，与交通灯垂直居中对齐且绝不被标题栏拦截点击。
public struct MainToolbarSearchView: View {
    @Bindable var state: DiarioAppState
    @FocusState private var isSearchFocused: Bool

    public init(state: DiarioAppState) {
        self.state = state
    }

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        HStack(spacing: 8) {
            if state.isTestMode {
                Text("TEST")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(red: 0.98, green: 0.75, blue: 0.30))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color(red: 0.98, green: 0.72, blue: 0.25).opacity(0.18)))
                    .overlay(Capsule().strokeBorder(Color(red: 0.98, green: 0.72, blue: 0.25).opacity(0.55), lineWidth: 1))
                    .help("隔离测试环境（与正式版独立）：\(state.databasePath)")
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textMuted)
                TextField("搜索标题、项目、标签…", text: Binding(
                    get: { state.filterQuery.keyword },
                    set: {
                        state.selectedFilterID = nil
                        state.filterQuery.keyword = $0
                        state.refreshReview()
                    }
                ))
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.textPrimary)
                .focused($isSearchFocused)

                if !state.filterQuery.keyword.isEmpty {
                    Button {
                        state.filterQuery.keyword = ""
                        state.refreshReview()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.textMuted)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("/")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.textMuted)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.06)))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .frame(width: 296)
            .background(
                Capsule()
                    .fill(Color.white.opacity(isSearchFocused ? 0.10 : 0.068))
            )
            .overlay(
                Capsule()
                    .strokeBorder(
                        diarioGlassStroke(theme: theme, elevated: false, highlighted: isSearchFocused),
                        lineWidth: 1
                    )
            )
        }
        .padding(.leading, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
        .onChange(of: state.searchFocusTrigger) { _, _ in
            isSearchFocused = true
        }
    }
}

/// 顶栏右侧原生 Titlebar Accessory：「批量」与「＋ 新建」按钮，直连事件链，100% 灵敏可点。
public struct MainToolbarActionsView: View {
    @Bindable var state: DiarioAppState

    public init(state: DiarioAppState) {
        self.state = state
    }

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        HStack(spacing: 10) {
            if state.selectedTab != .manage {
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        state.toggleBatchMode()
                    }
                } label: {
                    Text(state.batchMode ? "退出批量" : "批量")
                        .font(.system(size: 12, weight: state.batchMode ? .semibold : .regular))
                        .foregroundStyle(state.batchMode ? theme.textPrimary : theme.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(state.batchMode ? theme.accentSoft : Color.white.opacity(0.06)))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(state.batchMode ? theme.accentBorder : .clear, lineWidth: 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    state.showComposerSheet = true
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .bold))
                    Text("新建")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 9).fill(theme.accentSoft))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(theme.accentBorder, lineWidth: 1))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("新建任务 (⌘N / n)")
        }
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .focusEffectDisabled()
        .preferredColorScheme(.dark)
    }
}
