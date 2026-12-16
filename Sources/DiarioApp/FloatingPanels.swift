import AppKit
import DiarioCore
import SwiftUI

/// 原生非激活暗黑浮窗基类：
/// - 展开态使用 `.titled + .fullSizeContentView + .resizable` 并隐藏标题栏与三色钮，获得原生 8 方向平滑拖边缩放与背景任意拖动
/// - 收窄成 44pt 贴边窄条时切 `.borderless`，不受系统最小窗口宽度限制
final class FloatingGlassPanel: NSPanel {
    init(contentRect: NSRect, resizable: Bool) {
        let mask: NSWindow.StyleMask = resizable
            ? [.titled, .fullSizeContentView, .nonactivatingPanel, .resizable]
            : [.borderless, .nonactivatingPanel]
        super.init(contentRect: contentRect, styleMask: mask, backing: .buffered, defer: false)

        self.isFloatingPanel = true
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = true
        self.isMovableByWindowBackground = true
        self.appearance = NSAppearance(named: .darkAqua)
        self.hidesOnDeactivate = false
        applyChrome(resizable: resizable)
    }

    func applyChrome(resizable: Bool) {
        if resizable {
            styleMask = [.titled, .fullSizeContentView, .nonactivatingPanel, .resizable]
            titleVisibility = .hidden
            titlebarAppearsTransparent = true
            standardWindowButton(.closeButton)?.isHidden = true
            standardWindowButton(.miniaturizeButton)?.isHidden = true
            standardWindowButton(.zoomButton)?.isHidden = true
        } else {
            styleMask = [.borderless, .nonactivatingPanel]
        }
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

// MARK: - 1. ⌥Space 快速记下浮窗控制器（自由拖放 + 自由改大小并记忆）

@MainActor
final class QuickCaptureController: NSObject, NSWindowDelegate {
    private let state: DiarioAppState
    private var panel: FloatingGlassPanel?
    private let defaultSize = NSSize(width: 560, height: 345)

    init(state: DiarioAppState) {
        self.state = state
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        let p = ensurePanel()
        applySavedFrame(p)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        state.saveQuickFrame(panel.frame)
        panel.orderOut(nil)
    }

    func windowDidResignKey(_ notification: Notification) {
        // 当内部「更多项目/标签/日期」Popover 子窗口打开时不误关主速记窗
        guard let panel, (panel.childWindows ?? []).isEmpty else { return }
        hide()
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, panel.isVisible else { return }
        state.saveQuickFrame(panel.frame)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel, panel.isVisible else { return }
        state.saveQuickFrame(panel.frame)
    }

    private func ensurePanel() -> FloatingGlassPanel {
        if let panel { return panel }
        let p = FloatingGlassPanel(contentRect: NSRect(origin: .zero, size: defaultSize), resizable: true)
        p.minSize = NSSize(width: 440, height: 290)
        p.maxSize = NSSize(width: 960, height: 720)
        p.delegate = self

        let subtitle = state.isTestMode ? "TEST · \(state.hotkeyPrefix)Space" : "\(state.hotkeyPrefix)Space"
        let root = QuickComposerView(state: state, headerSubtitle: subtitle, isFloatingPanel: true) { [weak self] in
            self?.hide()
        }
        .background(
            ZStack {
                WindowBlurBackdrop(material: .popover, blendingMode: .behindWindow, blurAlpha: 1.0)
                state.theme.glassBaseColor.opacity(0.44)
                LinearGradient(
                    colors: [Color.white.opacity(0.065), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(diarioGlassStroke(theme: state.theme, elevated: true, highlighted: false), lineWidth: 1)
        )
        .focusEffectDisabled()
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)

        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.frame = p.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting
        self.panel = p
        return p
    }

    private func applySavedFrame(_ p: FloatingGlassPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vis = screen.visibleFrame
        let w = min(max(440, CGFloat(state.settings.quickW ?? Double(defaultSize.width))), min(960, vis.width - 24))
        let h = min(max(290, CGFloat(state.settings.quickH ?? Double(defaultSize.height))), min(720, vis.height - 24))
        let origin: NSPoint
        if let sx = state.settings.quickX, let sy = state.settings.quickY {
            let x = min(max(vis.minX + 12, CGFloat(sx)), vis.maxX - w - 12)
            let y = min(max(vis.minY + 12, CGFloat(sy)), vis.maxY - h - 12)
            origin = NSPoint(x: x, y: y)
        } else {
            origin = NSPoint(x: vis.midX - w / 2, y: vis.minY + vis.height * 0.52)
        }
        p.setFrame(NSRect(origin: origin, size: NSSize(width: w, height: h)), display: true)
    }
}

// MARK: - 2. ⌥D 正在做悬浮窗（自由拖放改大小 + 智能贴边 + ＋快速添加 + 形态 B 可复制详情气泡）

@MainActor
@Observable
final class PinViewModel {
    var dockedEdge: String = "" // "" / "left" / "right"
    var isExpanded: Bool = true
    var selectedDetailTaskIDs: Set<Int64> = []
    var pinnedDetailTaskIDs: Set<Int64> = []
    var showAddPopover: Bool = false
}

@MainActor
@Observable
final class FloatingImageViewerModel {
    var attachment: TaskAttachment? = nil
}

@MainActor
final class DoingPinController: NSObject, NSWindowDelegate {
    private let state: DiarioAppState
    private let onOpenInMain: (Int64) -> Void
    private let vm = PinViewModel()

    private var panel: FloatingGlassPanel?
    /// 未固定的多开临时详情窗集合（点外部/拖动/Esc/收起自动全部收回）。
    private var transientDetailPanels: [Int64: FloatingGlassPanel] = [:]
    /// 已固定在桌面上的多开详情窗集合（独立生命周期，不受悬浮条收起/隐藏影响）。
    private var pinnedDetailPanels: [Int64: FloatingGlassPanel] = [:]
    /// 独立高清看图浮窗（在悬浮详情窗内点图片直接弹出，不跳回主窗口）。
    private var imageViewerPanel: FloatingGlassPanel?
    private let imageViewerModel = FloatingImageViewerModel()
    private var imageEscMonitor: Any?

    private var collapseTask: Task<Void, Never>?
    private var isProgrammaticFrameMove = false
    private var globalClickMonitor: Any?
    private var localEventMonitor: Any?

    private let defaultExpandedSize = NSSize(width: 332, height: 400)
    private let minExpandedSize = NSSize(width: 280, height: 200)
    private let dockedSize = NSSize(width: 44, height: 118)
    private let defaultDetailSize = NSSize(width: 356, height: 320)
    private let minDetailSize = NSSize(width: 260, height: 148)

    init(state: DiarioAppState, onOpenInMain: @escaping (Int64) -> Void) {
        self.state = state
        self.onOpenInMain = onOpenInMain
        self.vm.dockedEdge = state.settings.pinDockedEdge
        self.vm.isExpanded = state.settings.pinDockedEdge.isEmpty
    }

    var isVisible: Bool { panel?.isVisible == true }

    private var savedExpandedSize: NSSize {
        let w = min(max(minExpandedSize.width, CGFloat(state.settings.pinW ?? Double(defaultExpandedSize.width))), 600)
        let h = min(max(minExpandedSize.height, CGFloat(state.settings.pinH ?? Double(defaultExpandedSize.height))), 860)
        return NSSize(width: w, height: h)
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        let p = ensurePanel()
        vm.dockedEdge = state.settings.pinDockedEdge
        vm.isExpanded = vm.dockedEdge.isEmpty
        applyInitialFrame(p)
        p.orderFrontRegardless()
    }

    func hide() {
        collapseTask?.cancel()
        vm.showAddPopover = false
        closeDetailPopover()
        panel?.orderOut(nil)
    }

    /// 供悬浮条「贴边 / 取消贴边」按钮手动触发。
    func toggleDockToNearestEdge() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        if vm.dockedEdge.isEmpty {
            let edge = (panel.frame.midX >= vis.midX) ? "right" : "left"
            vm.dockedEdge = edge
            // 先记下展开尺寸再收窄
            state.savePinGeometry(frame: panel.frame, saveSize: true, dockedEdge: edge)
            collapseToDockedPill(animated: true)
        } else {
            vm.dockedEdge = ""
            vm.isExpanded = true
            let sz = savedExpandedSize
            let x = panel.frame.midX >= vis.midX ? vis.maxX - sz.width - 28 : vis.minX + 28
            let y = min(max(vis.minY + 16, panel.frame.midY - sz.height / 2), vis.maxY - sz.height - 16)
            setResizable(true)
            setPanelFrame(NSRect(x: x, y: y, width: sz.width, height: sz.height), animated: true)
            state.savePinGeometry(frame: panel.frame, saveSize: true, dockedEdge: "")
        }
    }

    func handleHoverChange(_ hovering: Bool) {
        guard !vm.dockedEdge.isEmpty else { return }
        collapseTask?.cancel()
        if hovering {
            if !vm.isExpanded { expandFromDockedPill() }
        } else {
            guard vm.selectedDetailTaskIDs.isEmpty, !vm.showAddPopover else { return }
            collapseTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(360))
                guard let self, !Task.isCancelled, !self.vm.dockedEdge.isEmpty,
                      self.vm.selectedDetailTaskIDs.isEmpty, !self.vm.showAddPopover
                else { return }
                self.collapseToDockedPill(animated: true)
            }
        }
    }

    func toggleDetailForTask(_ taskID: Int64) {
        // 已固定在桌面的任务卡片直接前置，不重复开第二个
        if let pinned = pinnedDetailPanels[taskID] {
            pinned.makeKeyAndOrderFront(nil)
            return
        }
        // 已作为未固定临时卡打开：再次点击关闭该临时卡（不影响其他多开的临时卡）
        if transientDetailPanels[taskID] != nil {
            closeTransientDetail(taskID: taskID)
        } else {
            let anchorY = NSEvent.mouseLocation.y
            showTransientDetailPanel(taskID: taskID, anchorScreenY: anchorY)
        }
    }

    /// 将指定临时详情窗固定为独立桌面卡片（可自由缩放、可同时固定多个，悬浮条收起/隐藏后仍保留，不影响其他临时窗）。
    func pinDetailForTask(_ taskID: Int64) {
        if let existing = pinnedDetailPanels[taskID] {
            existing.makeKeyAndOrderFront(nil)
            closeTransientDetail(taskID: taskID)
            return
        }
        let targetFrame: NSRect
        if let dp = transientDetailPanels[taskID], dp.isVisible {
            targetFrame = dp.frame
        } else {
            targetFrame = defaultDetailFrame(anchorScreenY: NSEvent.mouseLocation.y)
        }

        let pinned = FloatingGlassPanel(contentRect: targetFrame, resizable: true)
        pinned.minSize = minDetailSize
        pinned.maxSize = NSSize(width: 1120, height: 920)
        pinned.isMovableByWindowBackground = true

        let view = PinSideDetailView(
            state: state,
            vm: vm,
            fixedTaskID: taskID,
            isPinned: true,
            onTogglePin: { [weak self] in self?.closePinnedDetail(taskID: taskID) },
            onClose: { [weak self] in self?.closePinnedDetail(taskID: taskID) },
            onOpenInMain: { [weak self] id in self?.onOpenInMain(id) },
            onOpenImage: { [weak self] att in self?.openFloatingImage(att) }
        )
        mountIsolatedHostingView(view, into: pinned)

        pinnedDetailPanels[taskID] = pinned
        vm.pinnedDetailTaskIDs.insert(taskID)
        closeTransientDetail(taskID: taskID)
        pinned.setFrame(targetFrame, display: true)
        pinned.makeKeyAndOrderFront(nil)
    }

    /// 取消固定或关闭固定窗：直接销毁窗体且不缓存旧位置，下次打开自动回到默认位置。
    func closePinnedDetail(taskID: Int64) {
        if let p = pinnedDetailPanels.removeValue(forKey: taskID) {
            p.orderOut(nil)
        }
        vm.pinnedDetailTaskIDs.remove(taskID)
    }

    func closeTransientDetail(taskID: Int64) {
        if let p = transientDetailPanels.removeValue(forKey: taskID) {
            p.orderOut(nil)
        }
        vm.selectedDetailTaskIDs.remove(taskID)
        if transientDetailPanels.isEmpty {
            removeDetailDismissMonitors()
        }
    }

    func closeDetailPopover() {
        removeDetailDismissMonitors()
        for (_, p) in transientDetailPanels {
            p.orderOut(nil)
        }
        transientDetailPanels.removeAll()
        vm.selectedDetailTaskIDs.removeAll()
    }

    private func isPointInsideAnyManagedPanel(_ pt: NSPoint) -> Bool {
        if panel?.isVisible == true && (panel?.frame.contains(pt) ?? false) { return true }
        if imageViewerPanel?.isVisible == true && (imageViewerPanel?.frame.contains(pt) ?? false) { return true }
        if transientDetailPanels.values.contains(where: { $0.isVisible && $0.frame.contains(pt) }) { return true }
        if pinnedDetailPanels.values.contains(where: { $0.isVisible && $0.frame.contains(pt) }) { return true }
        return false
    }

    /// 任一未固定临时详情窗展开期间监听外部点击与 Esc，点外部任意处一键收回全部未固定窗（绝不影响已固定窗）。
    private func installDetailDismissMonitors() {
        removeDetailDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.transientDetailPanels.isEmpty else { return }
                if !self.isPointInsideAnyManagedPanel(NSEvent.mouseLocation) {
                    self.closeDetailPopover()
                }
            }
        }
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            guard let self, !self.transientDetailPanels.isEmpty else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { // Esc：若独立看图窗开着则优先关看图窗
                    if self.imageViewerPanel?.isVisible == true {
                        self.closeFloatingImage()
                        return nil
                    }
                    self.closeDetailPopover()
                    return nil
                }
                return event
            }
            if !self.isPointInsideAnyManagedPanel(NSEvent.mouseLocation) {
                self.closeDetailPopover()
            }
            return event
        }
    }

    // MARK: - 独立高清看图浮窗（在悬浮详情/固定桌面卡中点图直接弹出，不跳回主窗口）

    func openFloatingImage(_ attachment: TaskAttachment) {
        imageViewerModel.attachment = attachment
        let vp = ensureImageViewerPanel()
        let url = state.attachmentFileURL(attachment)
        let screen = (NSApp.keyWindow?.screen ?? panel?.screen ?? NSScreen.main)
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let screenScale = screen?.backingScaleFactor ?? 2.0

        let maxW = min(1100, vis.width - 80)
        let maxH = min(820, vis.height - 80)
        let minW: CGFloat = 560
        let minH: CGFloat = 340
        let targetSize: NSSize
        if let loaded = ClipboardImageHelper.loadFullResolutionCGImage(from: url) {
            let nativeW = loaded.pixelSize.width / screenScale
            let nativeH = loaded.pixelSize.height / screenScale
            let fit = min(1.0, min((maxW - 32) / max(1, nativeW), (maxH - 68) / max(1, nativeH)))
            targetSize = NSSize(
                width: min(maxW, max(minW, nativeW * fit + 32)),
                height: min(maxH, max(minH, nativeH * fit + 68))
            )
        } else {
            targetSize = NSSize(width: minW, height: minH)
        }
        let origin = NSPoint(x: vis.midX - targetSize.width / 2, y: vis.midY - targetSize.height / 2)
        vp.setFrame(NSRect(origin: origin, size: targetSize), display: true)
        vp.makeKeyAndOrderFront(nil)
        installImageEscMonitor()
    }

    func closeFloatingImage() {
        removeImageEscMonitor()
        imageViewerModel.attachment = nil
        imageViewerPanel?.orderOut(nil)
    }

    private func ensureImageViewerPanel() -> FloatingGlassPanel {
        if let imageViewerPanel { return imageViewerPanel }
        let vp = FloatingGlassPanel(contentRect: NSRect(origin: .zero, size: NSSize(width: 640, height: 420)), resizable: true)
        vp.minSize = NSSize(width: 560, height: 340)
        vp.maxSize = NSSize(width: 1600, height: 1200)
        vp.level = .floating
        vp.isMovableByWindowBackground = true

        let view = FloatingImageLightboxView(
            state: state,
            model: imageViewerModel,
            onClose: { [weak self] in self?.closeFloatingImage() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.frame = vp.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        vp.contentView = hosting
        self.imageViewerPanel = vp
        return vp
    }

    private func installImageEscMonitor() {
        removeImageEscMonitor()
        imageEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.imageViewerPanel?.isVisible == true, event.keyCode == 53 else { return event }
            self.closeFloatingImage()
            return nil
        }
    }

    private func removeImageEscMonitor() {
        if let m = imageEscMonitor {
            NSEvent.removeMonitor(m)
            imageEscMonitor = nil
        }
    }

    private func removeDetailDismissMonitors() {
        if let m = globalClickMonitor {
            NSEvent.removeMonitor(m)
            globalClickMonitor = nil
        }
        if let m = localEventMonitor {
            NSEvent.removeMonitor(m)
            localEventMonitor = nil
        }
    }

    // MARK: - NSWindowDelegate（自由拖放、自由改大小、拖动即收起详情与自动贴边吸附）

    func windowWillMove(_ notification: Notification) {
        guard !isProgrammaticFrameMove else { return }
        if !transientDetailPanels.isEmpty {
            closeDetailPopover()
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isProgrammaticFrameMove, let panel, panel.isVisible,
              let screen = panel.screen ?? NSScreen.main
        else { return }
        // 拖动悬浮窗时立即收起未固定的侧边详情（已固定窗不受影响）
        if !transientDetailPanels.isEmpty {
            closeDetailPopover()
        }
        let vis = screen.visibleFrame
        let f = panel.frame

        if f.maxX >= vis.maxX - 18 {
            vm.dockedEdge = "right"
            state.savePinGeometry(frame: f, saveSize: vm.isExpanded, dockedEdge: "right")
        } else if f.minX <= vis.minX + 18 {
            vm.dockedEdge = "left"
            state.savePinGeometry(frame: f, saveSize: vm.isExpanded, dockedEdge: "left")
        } else {
            vm.dockedEdge = ""
            vm.isExpanded = true
            setResizable(true)
            state.savePinGeometry(frame: f, saveSize: true, dockedEdge: "")
        }
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard !isProgrammaticFrameMove, let panel, panel.isVisible, vm.isExpanded else { return }
        state.savePinGeometry(frame: panel.frame, saveSize: true, dockedEdge: vm.dockedEdge)
    }

    // MARK: - 面板装配与几何计算

    private func ensurePanel() -> FloatingGlassPanel {
        if let panel { return panel }
        let p = FloatingGlassPanel(contentRect: NSRect(origin: .zero, size: savedExpandedSize), resizable: true)
        p.minSize = minExpandedSize
        p.maxSize = NSSize(width: 600, height: 860)
        p.delegate = self

        let view = DoingPinPanelView(
            state: state,
            vm: vm,
            onHover: { [weak self] h in self?.handleHoverChange(h) },
            onToggleDock: { [weak self] in self?.toggleDockToNearestEdge() },
            onSelectTask: { [weak self] id in self?.toggleDetailForTask(id) },
            onDismissDetail: { [weak self] in self?.closeDetailPopover() },
            onExpandFromPill: { [weak self] in self?.expandFromDockedPill() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        hosting.frame = p.contentView?.bounds ?? .zero
        hosting.autoresizingMask = [.width, .height]
        p.contentView = hosting
        self.panel = p
        return p
    }

    private func setResizable(_ enabled: Bool) {
        guard let panel else { return }
        panel.applyChrome(resizable: enabled)
        if enabled {
            panel.minSize = minExpandedSize
            panel.maxSize = NSSize(width: 600, height: 860)
        } else {
            panel.minSize = dockedSize
            panel.maxSize = dockedSize
        }
    }

    private func applyInitialFrame(_ p: FloatingGlassPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let vis = screen.visibleFrame
        let sz = vm.isExpanded ? savedExpandedSize : dockedSize
        setResizable(vm.isExpanded)

        let y: CGFloat
        if let savedY = state.settings.pinY {
            y = min(max(vis.minY + 20, CGFloat(savedY)), vis.maxY - sz.height - 20)
        } else {
            y = vis.maxY - sz.height - 64
        }

        let x: CGFloat
        if vm.dockedEdge == "right" {
            x = vis.maxX - sz.width
        } else if vm.dockedEdge == "left" {
            x = vis.minX
        } else if let savedX = state.settings.pinX {
            x = min(max(vis.minX + 12, CGFloat(savedX)), vis.maxX - sz.width - 12)
        } else {
            x = vis.maxX - sz.width - 20
        }
        setPanelFrame(NSRect(x: x, y: y, width: sz.width, height: sz.height), animated: false)
    }

    private func expandFromDockedPill() {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        let sz = savedExpandedSize
        vm.isExpanded = true
        setResizable(true)
        let x = vm.dockedEdge == "left" ? vis.minX + 6 : vis.maxX - sz.width - 6
        let y = min(max(vis.minY + 16, panel.frame.midY - sz.height / 2), vis.maxY - sz.height - 16)
        setPanelFrame(NSRect(x: x, y: y, width: sz.width, height: sz.height), animated: true)
    }

    private func collapseToDockedPill(animated: Bool) {
        guard let panel, let screen = panel.screen ?? NSScreen.main else { return }
        let vis = screen.visibleFrame
        closeDetailPopover()
        vm.isExpanded = false
        setResizable(false)
        let x = vm.dockedEdge == "left" ? vis.minX : vis.maxX - dockedSize.width
        let y = min(max(vis.minY + 24, panel.frame.midY - dockedSize.height / 2), vis.maxY - dockedSize.height - 24)
        setPanelFrame(NSRect(x: x, y: y, width: dockedSize.width, height: dockedSize.height), animated: animated)
    }

    private func setPanelFrame(_ frame: NSRect, animated: Bool) {
        guard let panel else { return }
        isProgrammaticFrameMove = true
        panel.setFrame(frame, display: true, animate: animated)
        isProgrammaticFrameMove = false
    }

    // MARK: - 形态 B：向靠屏内侧滑出的可自由选择复制详情气泡（未固定时也支持多开，且随点击列表项上下浮动对齐）

    private func showTransientDetailPanel(taskID: Int64, anchorScreenY: CGFloat) {
        let frame = defaultDetailFrame(anchorScreenY: anchorScreenY)
        let dp = FloatingGlassPanel(contentRect: frame, resizable: true)
        dp.minSize = minDetailSize
        dp.maxSize = NSSize(width: 960, height: 840)
        dp.isMovableByWindowBackground = true

        let view = PinSideDetailView(
            state: state,
            vm: vm,
            fixedTaskID: taskID,
            isPinned: false,
            onTogglePin: { [weak self] in self?.pinDetailForTask(taskID) },
            onClose: { [weak self] in self?.closeTransientDetail(taskID: taskID) },
            onOpenInMain: { [weak self] id in
                self?.closeDetailPopover()
                self?.onOpenInMain(id)
            },
            onOpenImage: { [weak self] att in self?.openFloatingImage(att) }
        )
        mountIsolatedHostingView(view, into: dp)

        transientDetailPanels[taskID] = dp
        vm.selectedDetailTaskIDs.insert(taskID)
        dp.setFrame(frame, display: true)
        dp.makeKeyAndOrderFront(nil)
        // 二次锚定确保首次弹出绝不被 SwiftUI 排版偏移
        dp.setFrame(frame, display: true)
        installDetailDismissMonitors()
    }

    /// 用普通 NSView 容器隔离 NSHostingView 与 NSPanel，彻底阻断 SwiftUI/NSTextView 约束在拖边缩放时反向拉扯窗口尺寸。
    private func mountIsolatedHostingView<Content: View>(_ rootView: Content, into targetPanel: FloatingGlassPanel) {
        let container = NSView(frame: NSRect(origin: .zero, size: targetPanel.frame.size))
        container.autoresizingMask = [.width, .height]
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        targetPanel.contentView = container
    }

    /// 按点击列表项在屏幕上的实时 Y 坐标计算默认位置：卡片上缘自然略高于点击项（约 +28pt），随列表项上下浮动，不再死贴悬浮窗顶边。
    private func defaultDetailFrame(anchorScreenY: CGFloat) -> NSRect {
        guard let panel, let screen = panel.screen ?? NSScreen.main else {
            return NSRect(origin: .zero, size: defaultDetailSize)
        }
        let vis = screen.visibleFrame
        let gap: CGFloat = 10
        let w = min(max(minDetailSize.width, defaultDetailSize.width), 560)
        let h = min(max(minDetailSize.height, defaultDetailSize.height), min(680, vis.height - 32))

        // 严格弹出在靠屏内侧：优先向屏幕中线方向展开，若该侧空间不足则切到另一侧
        let preferLeft = vm.dockedEdge == "right" || (vm.dockedEdge.isEmpty && panel.frame.midX >= vis.midX)
        let leftSpace = panel.frame.minX - vis.minX - gap - 12
        let rightSpace = vis.maxX - panel.frame.maxX - gap - 12

        let placeLeft: Bool
        if preferLeft {
            placeLeft = leftSpace >= minDetailSize.width || leftSpace >= rightSpace
        } else {
            placeLeft = !(rightSpace >= minDetailSize.width || rightSpace >= leftSpace)
        }

        let x: CGFloat
        if placeLeft {
            x = max(vis.minX + 12, panel.frame.minX - w - gap)
        } else {
            x = min(vis.maxX - w - 12, panel.frame.maxX + gap)
        }
        // 卡片上边缘对齐点击列表项上方约 28pt（使卡片标题/正文与所点条目自然水平呼应）
        let desiredTopY = anchorScreenY + 28
        let y = min(max(vis.minY + 16, desiredTopY - h), vis.maxY - h - 16)
        return NSRect(x: x, y: y, width: w, height: h)
    }
}

/// ⌥D 正在做悬浮条主视图（含顶部「＋」添加到正在做入口、可滚动列表、暗度滑杆）。
struct DoingPinPanelView: View {
    @Bindable var state: DiarioAppState
    @Bindable var vm: PinViewModel
    let onHover: (Bool) -> Void
    let onToggleDock: () -> Void
    let onSelectTask: (Int64) -> Void
    let onDismissDetail: () -> Void
    let onExpandFromPill: () -> Void

    private var theme: DiarioTheme { state.theme }
    private var doingTasks: [TaskItem] { state.doingTasksUnfiltered }
    private var today: String { DateStamp.today() }
    private var shade: Double { max(0.08, min(0.85, state.settings.pinShade)) }

    var body: some View {
        Group {
            if !vm.dockedEdge.isEmpty && !vm.isExpanded {
                dockedEdgePill
            } else {
                expandedGlassCard
            }
        }
        .onHover { onHover($0) }
        .focusEffectDisabled()
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
    }

    private var dockedEdgePill: some View {
        VStack(spacing: 8) {
            Circle()
                .fill(theme.accent)
                .frame(width: 8, height: 8)
                .shadow(color: theme.accent.opacity(0.75), radius: 5)
            Text("\(doingTasks.count)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.textPrimary)
            VStack(spacing: 1) {
                ForEach(["正", "在", "做"], id: \.self) { ch in
                    Text(ch)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(glassBackground(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(diarioGlassStroke(theme: theme, elevated: true, highlighted: false), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { onExpandFromPill() }
    }

    private var expandedGlassCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 顶部栏：状态 + 「＋ 添加到正在做」 + 「贴边」
            HStack(spacing: 6) {
                Circle().fill(theme.accent).frame(width: 7, height: 7)
                Text("正在做 · \(doingTasks.count)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                if state.isTestMode {
                    Text("TEST")
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(red: 0.98, green: 0.75, blue: 0.30))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color(red: 0.98, green: 0.72, blue: 0.25).opacity(0.18)))
                }
                Spacer()

                Button {
                    vm.showAddPopover.toggle()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 24, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6).fill(theme.accentSoft))
                }
                .buttonStyle(.plain)
                .help("从已有待办添加到正在做")
                .popover(isPresented: $vm.showAddPopover, arrowEdge: .bottom) {
                    AddToDoingPopoverView(state: state) {
                        vm.showAddPopover = false
                    }
                }

                Button(vm.dockedEdge.isEmpty ? "贴边" : "取消贴边") {
                    onToggleDock()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
            }

            // 可滚动任务列表
            if doingTasks.isEmpty {
                VStack(spacing: 6) {
                    Text("当前没有正在做的任务")
                        .font(.system(size: 12.5))
                        .foregroundStyle(theme.textSecondary)
                    Text("点右上角「＋」从待办移入")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.textMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 7) {
                        ForEach(doingTasks) { task in
                            pinRow(task)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .background(
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { onDismissDetail() }
                )
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            glassBackground(cornerRadius: 18)
                .contentShape(Rectangle())
                .onTapGesture { onDismissDetail() }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(diarioGlassStroke(theme: theme, elevated: true, highlighted: false), lineWidth: 1)
        )
    }

    private func pinRow(_ task: TaskItem) -> some View {
        let selected = vm.selectedDetailTaskIDs.contains(task.id)
        let isPinnedCard = vm.pinnedDetailTaskIDs.contains(task.id)
        return HStack(alignment: .top, spacing: 8) {
            ProjectSquareBadge(
                name: task.projectName,
                colorHex: task.projectColor,
                icon: task.projectIcon,
                size: 28,
                theme: theme
            )

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(task.title)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                        .lineLimit(2)
                    if isPinnedCard {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.accent)
                            .help("已固定在桌面")
                    }
                }

                HStack(spacing: 5) {
                    if !task.started.isEmpty {
                        Text(task.started == today ? "始于今天" : "始 \(String(task.started.dropFirst(5)))")
                            .foregroundStyle(selected ? theme.accent : theme.textSecondary)
                    }
                    if task.isOverdue(asOf: today) {
                        Text("⏱ \(String(task.ended.dropFirst(5)))")
                            .foregroundStyle(theme.danger)
                    }
                    if !task.subtasks.isEmpty {
                        Text("☑ \(task.completedSubtaskCount)/\(task.subtasks.count)")
                            .foregroundStyle(theme.textSecondary)
                    }
                    if task.totalAttachmentCount > 0 {
                        Text("🖼 \(task.totalAttachmentCount)")
                            .foregroundStyle(theme.textSecondary)
                    }
                }
                .font(.system(size: 10.5))
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                if vm.selectedDetailTaskIDs.contains(task.id) { onDismissDetail() }
                state.completeTask(id: task.id)
            } label: {
                Image(systemName: "checkmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(theme.success)
                    .frame(width: 24, height: 24)
                    .background(RoundedRectangle(cornerRadius: 7).fill(theme.successSoft))
            }
            .buttonStyle(.plain)
            .help("完成任务")
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? theme.accentSoft : Color.white.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? theme.accentBorder : Color.white.opacity(0.11), lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { onSelectTask(task.id) }
    }

    private func glassBackground(cornerRadius: CGFloat) -> some View {
        // 与主窗口、速记窗共用唯一 .popover 原生毛玻璃与深冷色温基色，仅由 shade 控制暗度遮罩
        ZStack {
            WindowBlurBackdrop(material: .popover, blendingMode: .behindWindow, blurAlpha: 1.0)
            theme.glassBaseColor.opacity(shade)
            LinearGradient(
                colors: [Color.white.opacity(0.055), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

/// 正在做悬浮窗「＋」弹层：聚焦筛选并点选已有待办移入「正在做」。
private struct AddToDoingPopoverView: View {
    @Bindable var state: DiarioAppState
    let onDone: () -> Void

    @State private var filterText: String = ""

    private var theme: DiarioTheme { state.theme }
    private var todoCandidates: [TaskItem] {
        let today = DateStamp.today()
        let todos = state.allTasks.filter { $0.status(asOf: today) == .todo }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return todos }
        return todos.filter {
            $0.title.lowercased().contains(q)
                || $0.projectName.lowercased().contains(q)
                || $0.tags.contains { $0.name.lowercased().contains(q) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("从待办移入「正在做」")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(theme.textPrimary)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textMuted)
                TextField("搜索已有待办…", text: $filterText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.065)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.borderSubtle, lineWidth: 1))

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    if todoCandidates.isEmpty {
                        Text("暂无可移入的待办任务")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.textMuted)
                            .padding(.vertical, 14)
                            .frame(maxWidth: .infinity)
                    } else {
                        ForEach(todoCandidates) { item in
                            Button {
                                state.beginTask(id: item.id)
                                onDone()
                            } label: {
                                HStack(spacing: 7) {
                                    Text(item.priority.shortLabel)
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(theme.color(for: item.priority))
                                        .frame(width: 18)
                                    Text(item.title)
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    if !item.projectName.isEmpty {
                                        Text(item.projectName)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(theme.textMuted)
                                            .lineLimit(1)
                                    }
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 9))
                                        .foregroundStyle(theme.accent)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.045)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .frame(maxHeight: 220)
        }
        .padding(12)
        .frame(width: 286)
        .preferredColorScheme(.dark)
    }
}

/// 形态 B：可自由缩放/复制/图钉固定到桌面的独立玻璃详情卡片（支持多开固定多个、就地弹窗看高清大图）。
struct PinSideDetailView: View {
    @Bindable var state: DiarioAppState
    @Bindable var vm: PinViewModel
    let fixedTaskID: Int64?
    let isPinned: Bool
    let onTogglePin: () -> Void
    let onClose: () -> Void
    let onOpenInMain: (Int64) -> Void
    let onOpenImage: (TaskAttachment) -> Void

    @State private var copiedToast = false
    @State private var expandedSubtaskIDs: Set<Int64> = []
    @State private var detailWidth: CGFloat = 356
    @AppStorage("diario.noteSubtaskSplitRatio") private var splitRatio: Double = 0.62

    private var theme: DiarioTheme { state.theme }
    private var task: TaskItem? {
        guard let id = fixedTaskID else { return nil }
        return state.allTasks.first { $0.id == id }
    }

    var body: some View {
        Group {
            if let task {
                VStack(alignment: .leading, spacing: 10) {
                    // 头部：标题用原生只读 NSTextView 可自由选择复制；点击空白或 × 收起
                    HStack(alignment: .top, spacing: 8) {
                        ProjectSquareBadge(
                            name: task.projectName,
                            colorHex: task.projectColor,
                            icon: task.projectIcon,
                            size: 28,
                            theme: theme
                        )
                        VStack(alignment: .leading, spacing: 5) {
                            SelectableMarkdownTextView(
                                text: task.title,
                                accentHex: state.settings.accentColor,
                                fontSize: 13.5,
                                fontWeight: .semibold,
                                parseMarkdown: false
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 8) {
                                if task.priority != .none {
                                    let pCol = theme.color(for: task.priority)
                                    HStack(spacing: 3) {
                                        Image(systemName: "flag.fill").font(.system(size: 9))
                                        Text(task.priority.shortLabel).font(.system(size: 10.5, weight: .semibold))
                                    }
                                    .foregroundStyle(pCol)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .overlay(Capsule().strokeBorder(pCol.opacity(0.6), lineWidth: 1))
                                }
                                if !task.started.isEmpty {
                                    Text("始 \(task.started)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.accent)
                                }
                                if !task.ended.isEmpty {
                                    let overdue = task.isOverdue(asOf: DateStamp.today())
                                    Text("止 \(task.ended)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(overdue ? theme.danger : theme.textSecondary)
                                }
                            }
                            if !task.tags.isEmpty {
                                FlowLayout(spacing: 5) {
                                    ForEach(task.tags) { tag in
                                        let tc = Color(hex: tag.color)
                                        Text(tag.name)
                                            .font(.system(size: 10.5, weight: .medium))
                                            .foregroundStyle(tc ?? theme.textSecondary)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1.5)
                                            .background(RoundedRectangle(cornerRadius: 5).fill(tc?.opacity(0.14) ?? Color.white.opacity(0.075)))
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 5) {
                            Button {
                                onTogglePin()
                            } label: {
                                Image(systemName: isPinned ? "pin.fill" : "pin")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(isPinned ? theme.accent : theme.textSecondary)
                                    .frame(width: 24, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(isPinned ? theme.accentSoft : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                            .help(isPinned ? "已固定在桌面（点击取消固定并关闭）" : "固定到桌面（可多开并自由调整大小）")

                            Button {
                                TaskCopyFormatter.copyToPasteboard(task)
                                copiedToast = true
                                Task { @MainActor in
                                    try? await Task.sleep(for: .milliseconds(1500))
                                    copiedToast = false
                                }
                            } label: {
                                Image(systemName: copiedToast ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 11))
                                    .foregroundStyle(copiedToast ? theme.success : theme.textSecondary)
                                    .frame(width: 24, height: 22)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(copiedToast ? theme.successSoft : Color.white.opacity(0.08)))
                            }
                            .buttonStyle(.plain)
                            .help("一键复制完整内容")

                            Button("×") { onClose() }
                                .buttonStyle(.plain)
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(theme.textSecondary)
                                .frame(width: 22, height: 22)
                                .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
                        }
                        .fixedSize()
                    }

                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 10) {
                            let trimmedNote = task.note.trimmingCharacters(in: .whitespacesAndNewlines)
                            let hasNoteOrAtt = !trimmedNote.isEmpty || !task.attachments.isEmpty
                            let hasSubtasks = !task.subtasks.isEmpty

                            if hasNoteOrAtt && hasSubtasks && detailWidth >= 540 {
                                let usableW = max(300, detailWidth - 42)
                                let clamped = min(0.75, max(0.25, splitRatio))
                                let rightW = max(150, usableW * (1.0 - clamped))
                                HStack(alignment: .top, spacing: 6) {
                                    InlineMarkdownContentView(
                                        state: state,
                                        text: task.note,
                                        attachments: task.attachments,
                                        fontSize: 12.5,
                                        maxImageWidth: max(180, usableW * clamped - 14),
                                        maxImageHeight: 160
                                    ) { att in
                                        onOpenImage(att)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 2)

                                    ResizableSplitDivider(
                                        ratio: $splitRatio,
                                        totalWidth: usableW,
                                        theme: theme
                                    )

                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("子任务 (\(task.completedSubtaskCount)/\(task.subtasks.count))")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(theme.textMuted)
                                        ForEach(task.subtasks) { st in
                                            pinSubtaskRow(st, taskID: task.id)
                                        }
                                    }
                                    .frame(width: rightW, alignment: .leading)
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                if hasNoteOrAtt {
                                    InlineMarkdownContentView(
                                        state: state,
                                        text: task.note,
                                        attachments: task.attachments,
                                        fontSize: 12.5,
                                        maxImageWidth: 280,
                                        maxImageHeight: 160
                                    ) { att in
                                        onOpenImage(att)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 2)
                                }

                                if hasSubtasks {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text("子任务 (\(task.completedSubtaskCount)/\(task.subtasks.count))")
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(theme.textMuted)
                                        ForEach(task.subtasks) { st in
                                            pinSubtaskRow(st, taskID: task.id)
                                        }
                                    }
                                }
                            }

                            if !hasNoteOrAtt && !hasSubtasks {
                                Text("暂无备注、子任务或附图")
                                    .font(.system(size: 12))
                                    .foregroundStyle(theme.textMuted)
                                    .padding(.vertical, 12)
                            }
                        }
                    }

                    Divider().overlay(Color.white.opacity(0.10))

                    HStack {
                        Button("在主窗打开 ↗") { onOpenInMain(task.id) }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.08)))
                        Spacer()
                        Button("✓ 完成") {
                            onClose()
                            state.completeTask(id: task.id)
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.success)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4.5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(theme.successSoft))
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { detailWidth = geo.size.width }
                            .onChange(of: geo.size.width) { _, w in
                                if abs(detailWidth - w) > 4 { detailWidth = w }
                            }
                    }
                )
                .background(
                    ZStack {
                        let s = max(0.08, min(0.85, state.settings.pinShade))
                        WindowBlurBackdrop(material: .popover, blendingMode: .behindWindow, blurAlpha: 1.0)
                        theme.glassBaseColor.opacity(min(0.86, max(0.22, s + 0.12)))
                        LinearGradient(
                            colors: [theme.accent.opacity(0.12), .clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        LinearGradient(
                            colors: [Color.white.opacity(0.06), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(diarioGlassStroke(theme: theme, elevated: true, highlighted: true), lineWidth: 1)
                )
            }
        }
        .focusEffectDisabled()
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private func pinSubtaskRow(_ st: Subtask, taskID: Int64) -> some View {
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

        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                Button {
                    state.toggleSubtask(id: st.id, done: !st.done)
                } label: {
                    Image(systemName: st.done ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13))
                        .foregroundStyle(st.done ? theme.accent : theme.textMuted)
                }
                .buttonStyle(.plain)
                .padding(.top, 1)

                SelectableMarkdownTextView(
                    text: st.title,
                    accentHex: state.settings.accentColor,
                    fontSize: 12,
                    parseMarkdown: false,
                    strikethrough: st.done,
                    muted: st.done,
                    onSingleClick: st.hasDetail ? toggleExpand : nil
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                if st.hasDetail {
                    HStack(spacing: 4) {
                        if hasSubNote {
                            Text("≡")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        if !st.attachments.isEmpty {
                            Text("🖼 \(st.attachments.count)")
                                .font(.system(size: 10, weight: .medium))
                        }
                        Image(systemName: isSubExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .semibold))
                    }
                    .foregroundStyle(isSubExpanded ? theme.accent : theme.textMuted)
                    .padding(.top, 1.5)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(isSubExpanded ? Color.white.opacity(0.04) : .clear)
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
                    fontSize: 11.5,
                    maxImageWidth: 240,
                    maxImageHeight: 130
                ) { att in
                    onOpenImage(att)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 8)
                .padding(.vertical, 2)
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(theme.borderMedium)
                        .frame(width: 2)
                }
                .padding(.leading, 19)
            }
        }
    }
}

/// 独立悬浮高清看图面板视图（供悬浮详情卡与桌面固定卡直接查看原图，无需跳回主窗口）。
struct FloatingImageLightboxView: View {
    @Bindable var state: DiarioAppState
    @Bindable var model: FloatingImageViewerModel
    let onClose: () -> Void

    @State private var zoomScale: CGFloat = 1.0
    @State private var actualPixelMode: Bool = false

    private var theme: DiarioTheme { state.theme }

    var body: some View {
        Group {
            if let attachment = model.attachment {
                let fileURL = state.attachmentFileURL(attachment)
                let loaded = ClipboardImageHelper.loadFullResolutionCGImage(from: fileURL)

                VStack(spacing: 10) {
                    HStack(spacing: 7) {
                        Image(systemName: "photo")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(theme.accent)
                            .fixedSize()

                        Text(attachment.originalName)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(minWidth: 60, alignment: .leading)

                        if let px = loaded?.pixelSize {
                            Text("\(Int(px.width)) × \(Int(px.height))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.textMuted)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
                        }

                        Spacer(minLength: 8)

                        HStack(spacing: 6) {
                            if loaded != nil {
                                HStack(spacing: 2) {
                                    toolBtn(icon: "minus", help: "缩小（或滚轮向下）") {
                                        actualPixelMode = false
                                        zoomScale = max(0.25, zoomScale - 0.25)
                                    }
                                    toolBtn(
                                        title: actualPixelMode ? "1:1" : "\(Int(round(zoomScale * 100)))%",
                                        highlighted: actualPixelMode,
                                        help: actualPixelMode ? "切回适应窗口" : "切换 1:1 原始像素"
                                    ) {
                                        actualPixelMode.toggle()
                                        zoomScale = 1.0
                                    }
                                    toolBtn(icon: "plus", help: "放大（或滚轮向上）") {
                                        actualPixelMode = false
                                        zoomScale = min(8.0, zoomScale + 0.25)
                                    }
                                }
                                .padding(2)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            }

                            toolBtn(icon: "doc.on.doc", title: "拷贝", help: "拷贝原图到剪贴板") {
                                if let img = NSImage(contentsOf: fileURL) {
                                    let pb = NSPasteboard.general
                                    pb.clearContents()
                                    pb.writeObjects([img])
                                }
                            }

                            toolBtn(icon: "folder", title: "访达", help: "在访达中显示原文件") {
                                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                            }

                            toolBtn(icon: "xmark", highlighted: true, help: "关闭 (Esc)") {
                                onClose()
                            }
                        }
                        .fixedSize()
                    }

                    if let loaded {
                        ZoomableImageCanvasView(
                            cgImage: loaded.cgImage,
                            pixelSize: loaded.pixelSize,
                            zoomScale: $zoomScale,
                            actualPixelMode: $actualPixelMode
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.28)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.borderSubtle, lineWidth: 1))
                    } else {
                        Text("无法加载图片：\(fileURL.lastPathComponent)")
                            .foregroundStyle(theme.textMuted)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .padding(14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(
                    ZStack {
                        WindowBlurBackdrop(material: .popover, blendingMode: .behindWindow, blurAlpha: 1.0)
                        theme.glassBaseColor.opacity(0.50)
                        LinearGradient(
                            colors: [Color.white.opacity(0.065), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(diarioGlassStroke(theme: theme, elevated: true, highlighted: false), lineWidth: 1)
                )
            }
        }
        .onChange(of: model.attachment?.id) { _, _ in
            zoomScale = 1.0
            actualPixelMode = false
        }
        .focusEffectDisabled()
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
    }

    private func toolBtn(
        icon: String? = nil,
        title: String? = nil,
        tint: Color? = nil,
        bg: Color? = nil,
        highlighted: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                if let title {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                }
            }
            .fixedSize()
            .foregroundStyle(tint ?? (highlighted ? theme.accent : theme.textSecondary))
            .padding(.horizontal, title == nil ? 7 : 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(bg ?? (highlighted ? theme.accentSoft : Color.white.opacity(0.08)))
            )
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
