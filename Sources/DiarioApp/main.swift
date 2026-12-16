import AppKit
import DiarioCore
import SwiftUI

/// Diario 原生 macOS 桌面应用主入口（AppKit 生命周期 + SwiftUI 界面 + 全局快捷键 + 两大非激活浮窗）。
/// 支持参数：
/// - `--db <路径>`（或环境变量 `DIARIO_DB`）：独立测试隔离数据库
/// - `--test-mode`：独立测试模式
/// - `--show-main`：启动时立即打开主窗口
/// - `--export-icon <png路径>`：无头导出版本 A 彩色图标 PNG（供 scripts/deploy.sh 生成 AppIcon.icns）
@main
struct DiarioDesktopMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())

        if let idx = args.firstIndex(of: "--export-icon"), idx + 1 < args.count {
            let outURL = URL(fileURLWithPath: args[idx + 1])
            do {
                try DiarioArtwork.exportMascotPNG(to: outURL, pixelSize: 1024)
                print("exported icon: \(outURL.path)")
                Foundation.exit(0)
            } catch {
                fputs("error exporting icon: \(error.localizedDescription)\n", stderr)
                Foundation.exit(1)
            }
        }

        let config = LaunchConfig.parse(args: args)
        let app = NSApplication.shared
        // 常驻菜单栏，不占 Dock
        app.setActivationPolicy(.accessory)
        app.appearance = NSAppearance(named: .darkAqua)

        let delegate = DiarioAppDelegate(config: config)
        app.delegate = delegate
        app.run()
    }
}

struct LaunchConfig {
    let databaseURL: URL
    let isTestMode: Bool
    let showMainOnLaunch: Bool

    static func parse(args: [String]) -> LaunchConfig {
        var dbPath: String? = ProcessInfo.processInfo.environment["DIARIO_DB"]
        var isTest = args.contains("--test-mode")
        var showMain = args.contains("--show-main") || isTest

        var i = 0
        while i < args.count {
            if args[i] == "--db", i + 1 < args.count {
                dbPath = args[i + 1]
                i += 2
                continue
            }
            i += 1
        }

        let url: URL
        if let dbPath, !dbPath.isEmpty {
            url = URL(fileURLWithPath: (dbPath as NSString).expandingTildeInPath)
            if dbPath.contains("/tmp/") { isTest = true; showMain = true }
        } else {
            url = DiarioPaths.productionDatabaseURL
        }
        return LaunchConfig(databaseURL: url, isTestMode: isTest, showMainOnLaunch: showMain)
    }
}

/// AppKit 应用代理：协调主窗口、菜单栏彩色图标角标、全局快捷键、⌥Space 速记窗与 ⌥D 智能悬浮条。
@MainActor
final class DiarioAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let config: LaunchConfig
    private var appState: DiarioAppState?
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var hotkeyManager: GlobalHotkeyManager?
    private var quickController: QuickCaptureController?
    private var pinController: DoingPinController?
    private var keyMonitor: Any?

    init(config: LaunchConfig) {
        self.config = config
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let store = try DiarioStore(databaseURL: config.databaseURL)
            let state = DiarioAppState(store: store, isTestMode: config.isTestMode)
            self.appState = state

            setupMainMenu()
            setupMenuBar(state: state)
            setupMainWindow(state: state)
            setupFloatingPanels(state: state)
            setupGlobalHotkeys(state: state)
            installLocalKeyMonitor(state: state)

            if config.showMainOnLaunch {
                showMainWindow()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Diario 启动失败"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        hotkeyManager?.unregisterAll()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // 点红叉 / ⌘W 等同隐藏主窗口，绝不退出后台常驻应用
        if sender == mainWindow {
            sender.orderOut(nil)
            return false
        }
        return true
    }

    // MARK: - 主窗口与浮窗协调

    private func setupMainWindow(state: DiarioAppState) {
        let hosting = NSHostingView(rootView: MainWindowView(state: state))
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = config.isTestMode ? "Diario [TEST]" : "Diario"
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        // 使用原生 unified toolbar 使交通灯自然居中在 52pt 顶栏，并通过原生 TitlebarAccessory 承载搜索与右侧按钮，
        // 避免透明 NSToolbarView 覆盖在 contentView 之上拦截「批量」「新建」按钮点击。
        let emptyToolbar = NSToolbar(identifier: "DiarioMainUnifiedToolbar")
        win.toolbar = emptyToolbar
        win.toolbarStyle = .unified
        win.addTitlebarAccessoryViewController(
            HostingTitlebarAccessory(
                rootView: MainToolbarSearchView(state: state),
                layoutAttribute: .leading,
                width: config.isTestMode ? 378 : 316
            )
        )
        win.addTitlebarAccessoryViewController(
            HostingTitlebarAccessory(
                rootView: MainToolbarActionsView(state: state),
                layoutAttribute: .trailing,
                width: 186
            )
        )
        win.isMovableByWindowBackground = true
        win.collectionBehavior.insert(.canJoinAllSpaces)
        win.minSize = NSSize(width: 780, height: 520)
        win.appearance = NSAppearance(named: .darkAqua)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.contentView = hosting
        win.delegate = self
        win.center()
        self.mainWindow = win
    }

    private func setupFloatingPanels(state: DiarioAppState) {
        self.quickController = QuickCaptureController(state: state)
        self.pinController = DoingPinController(state: state) { [weak self] taskID in
            guard let self, let st = self.appState else { return }
            st.selectedTab = .todo
            st.focusedTaskID = taskID
            st.expandedTaskID = taskID
            self.showMainWindow()
        }
    }

    private func setupGlobalHotkeys(state: DiarioAppState) {
        let mgr = GlobalHotkeyManager { [weak self] action in
            guard let self else { return }
            switch action {
            case .quickCapture:
                self.quickController?.toggle()
            case .doingPin:
                self.pinController?.toggle()
            case .mainWindow:
                self.toggleMainWindow()
            }
        }
        let failed = mgr.registerAll(isTestMode: config.isTestMode)
        if !failed.isEmpty {
            state.errorMessage = "部分全局快捷键被其他应用占用：\(failed.joined(separator: " / "))（仍可从菜单栏打开）"
        }
        self.hotkeyManager = mgr
    }

    func toggleMainWindow() {
        guard let win = mainWindow else { return }
        if win.isVisible && NSApp.isActive {
            win.orderOut(nil)
        } else {
            showMainWindow()
        }
    }

    func showMainWindow() {
        guard let win = mainWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        // 避免窗口激活时系统自动将键盘焦点落在左侧第一个「待办」按钮并画出蓝色焦点框
        if !(win.firstResponder is NSTextView) {
            win.makeFirstResponder(nil)
        }
    }

    // MARK: - 主菜单（.accessory 应用虽不展示系统顶栏菜单，但必须挂载标准 Edit 菜单以启用 ⌘C/⌘V/⌘X/⌘A/⌘Z 及 ⌃⌘Space 表情面板）

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "隐藏主窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Diario", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = editMenu.addItem(withTitle: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "删除", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let emojiItem = editMenu.addItem(
            withTitle: "表情与符号",
            action: #selector(NSApplication.orderFrontCharacterPalette(_:)),
            keyEquivalent: " "
        )
        emojiItem.keyEquivalentModifierMask = [.command, .control]
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        NSApp.mainMenu = mainMenu
    }

    // MARK: - 菜单栏彩色版本 A 图标（正式版纯净 22pt 满格；测试版显式带 TEST 标便于一眼区分）

    private func setupMenuBar(state: DiarioAppState) {
        let length = config.isTestMode ? NSStatusItem.variableLength : NSStatusItem.squareLength
        let item = NSStatusBar.system.statusItem(withLength: length)
        if let button = item.button {
            button.image = DiarioArtwork.renderMascotImage(size: 22, pixelScale: 2.0)
            button.imageScaling = .scaleProportionallyUpOrDown
            if config.isTestMode {
                button.imagePosition = .imageLeading
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 10, weight: .bold),
                    .foregroundColor: NSColor(red: 0.98, green: 0.72, blue: 0.28, alpha: 1.0),
                ]
                button.attributedTitle = NSAttributedString(string: " TEST", attributes: attrs)
                button.toolTip = "Diario [TEST] · \(config.databaseURL.path)"
            } else {
                button.title = ""
                button.toolTip = "Diario"
            }
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = item
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleMainWindow()
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            let menu = NSMenu()
            let hk = config.isTestMode ? "⌥⇧" : "⌥"
            if config.isTestMode {
                let banner = NSMenuItem(title: "⚠ 测试环境 · \(config.databaseURL.path)", action: nil, keyEquivalent: "")
                banner.isEnabled = false
                menu.addItem(banner)
                menu.addItem(.separator())
            }
            menu.addItem(withTitle: "显示 / 隐藏主窗口 (\(hk)M)", action: #selector(menuToggleMain), keyEquivalent: "")
            menu.addItem(withTitle: "快速记下 (\(hk)Space)", action: #selector(menuToggleQuick), keyEquivalent: "")
            menu.addItem(withTitle: (pinController?.isVisible == true) ? "隐藏正在做悬浮条 (\(hk)D)" : "显示正在做悬浮条 (\(hk)D)", action: #selector(menuTogglePin), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: config.isTestMode ? "退出 Diario [TEST]" : "退出 Diario", action: #selector(menuQuit), keyEquivalent: "q")
            for item in menu.items where item.action != nil { item.target = self }
            statusItem?.menu = menu
            statusItem?.button?.performClick(nil)
            statusItem?.menu = nil
        } else {
            toggleMainWindow()
        }
    }

    @objc private func menuToggleMain() { toggleMainWindow() }
    @objc private func menuToggleQuick() { quickController?.toggle() }
    @objc private func menuTogglePin() { pinController?.toggle() }
    @objc private func menuQuit() { NSApp.terminate(nil) }

    // MARK: - 主窗口快捷键（严格限定当前激活视图且非文本输入态）

    private func installLocalKeyMonitor(state: DiarioAppState) {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.mainWindow, win.isKeyWindow else { return event }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if mods == [.command] && chars == "w" {
                win.orderOut(nil)
                return nil
            }
            if mods == [.command] && chars == "n" {
                state.showComposerSheet = true
                return nil
            }
            if mods == [.command, .option] && chars == "s" {
                state.toggleSidebar()
                return nil
            }
            if mods == [.command] && chars == "1" {
                state.selectedTab = .todo
                return nil
            }
            if mods == [.command] && chars == "2" {
                state.selectedTab = .review
                state.refreshReview()
                return nil
            }
            if mods == [.command] && chars == "3" {
                state.selectedTab = .manage
                return nil
            }

            if event.keyCode == 53 {
                if let tv = win.firstResponder as? NSTextView, tv.hasMarkedText() {
                    return event
                }
                if state.lightboxAttachment != nil {
                    state.lightboxAttachment = nil
                    return nil
                }
                if state.showBatchEditSheet {
                    state.showBatchEditSheet = false
                    return nil
                }
                if state.showComposerSheet {
                    state.showComposerSheet = false
                    return nil
                }
                if state.expandedTaskID != nil {
                    state.expandedTaskID = nil
                    return nil
                }
                if state.batchMode {
                    state.toggleBatchMode()
                    return nil
                }
                return event
            }

            if win.firstResponder is NSTextView || state.showComposerSheet || state.showBatchEditSheet || state.lightboxAttachment != nil {
                return event
            }

            guard mods.isEmpty || mods == [.command] else { return event }

            if mods.isEmpty && chars == "n" {
                state.showComposerSheet = true
                return nil
            }
            if mods.isEmpty && chars == "/" {
                state.searchFocusTrigger += 1
                return nil
            }

            guard state.selectedTab == .todo || state.selectedTab == .review else { return event }

            if mods.isEmpty {
                switch event.keyCode {
                case 125:
                    state.moveFocus(delta: 1)
                    return nil
                case 126:
                    state.moveFocus(delta: -1)
                    return nil
                case 36:
                    if let id = state.focusedTaskID {
                        state.expandedTaskID = (state.expandedTaskID == id) ? nil : id
                        return nil
                    }
                default:
                    break
                }

                switch chars {
                case "j":
                    state.moveFocus(delta: 1)
                    return nil
                case "k":
                    state.moveFocus(delta: -1)
                    return nil
                case "x":
                    if let id = state.focusedTaskID {
                        state.completeTask(id: id)
                        return nil
                    }
                case "s":
                    if let id = state.focusedTaskID {
                        state.beginTask(id: id)
                        return nil
                    }
                case "1":
                    if let id = state.focusedTaskID {
                        state.setPriority(id: id, priority: .high)
                        return nil
                    }
                case "2":
                    if let id = state.focusedTaskID {
                        state.setPriority(id: id, priority: .med)
                        return nil
                    }
                case "3":
                    if let id = state.focusedTaskID {
                        state.setPriority(id: id, priority: .none)
                        return nil
                    }
                default:
                    break
                }
            } else if mods == [.command] && event.keyCode == 51 {
                if let id = state.focusedTaskID {
                    state.softDeleteTask(id: id)
                    return nil
                }
            }

            return event
        }
    }
}

/// 将 SwiftUI 顶栏控件安全挂载进原生 macOS TitlebarAccessory，使点击事件直达控件且自动与交通灯垂直居中对齐。
@MainActor
private final class HostingTitlebarAccessory<Content: View>: NSTitlebarAccessoryViewController {
    private let rootView: Content
    private let fixedWidth: CGFloat

    init(rootView: Content, layoutAttribute: NSLayoutConstraint.Attribute, width: CGFloat) {
        self.rootView = rootView
        self.fixedWidth = width
        super.init(nibName: nil, bundle: nil)
        self.layoutAttribute = layoutAttribute
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let hosting = NSHostingView(rootView: rootView)
        hosting.frame = NSRect(x: 0, y: 0, width: fixedWidth, height: 52)
        hosting.autoresizingMask = [.height]
        self.view = hosting
    }
}
