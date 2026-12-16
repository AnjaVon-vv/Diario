import Carbon
import Foundation

/// 全局快捷键管理器（直接复用系统 Carbon RegisterEventHotKey，无需辅助功能权限弹窗）：
/// - 正式版：`⌥Space`（速记）、`⌥D`（正在做悬浮条）、`⌥M`（主窗口）
/// - 测试版：`⌥⇧Space` / `⌥⇧D` / `⌥⇧M`（同时避开正式版与 macOS 系统 `⌃⌥Space` 输入法快捷键冲突）
@MainActor
public final class GlobalHotkeyManager {
    public enum HotkeyAction: UInt32 {
        case quickCapture = 1
        case doingPin = 2
        case mainWindow = 3
    }

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    private let callback: @MainActor (HotkeyAction) -> Void
    private var activeSignature: OSType = 0x44494152 // 正式 'DIAR' / 测试 'DIAT'

    public init(onTrigger: @escaping @MainActor (HotkeyAction) -> Void) {
        self.callback = onTrigger
    }

    /// 注册全部三个全局快捷键；返回注册失败的快捷键名称列表。
    @discardableResult
    public func registerAll(isTestMode: Bool = false) -> [String] {
        activeSignature = isTestMode ? 0x44494154 : 0x44494152
        installHandlerIfNeeded()

        let mods = isTestMode ? UInt32(optionKey | shiftKey) : UInt32(optionKey)
        let prefix = isTestMode ? "⌥⇧" : "⌥"
        let specs: [(HotkeyAction, UInt32, String)] = [
            (.quickCapture, UInt32(kVK_Space), "\(prefix)Space"),
            (.doingPin, UInt32(kVK_ANSI_D), "\(prefix)D"),
            (.mainWindow, UInt32(kVK_ANSI_M), "\(prefix)M"),
        ]

        var failed: [String] = []
        for (action, keyCode, label) in specs {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: activeSignature, id: action.rawValue)
            let status = RegisterEventHotKey(keyCode, mods, hotKeyID, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                hotKeyRefs.append(ref)
            } else {
                failed.append(label)
            }
        }
        return failed
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let handler: EventHandlerUPP = { _, eventRef, userData in
            guard let eventRef, let userData else { return noErr }
            var hkID = EventHotKeyID()
            let err = GetEventParameter(
                eventRef,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard err == noErr,
                  let action = HotkeyAction(rawValue: hkID.id)
            else { return noErr }

            let manager = Unmanaged<GlobalHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            Task { @MainActor in
                guard hkID.signature == manager.activeSignature else { return }
                manager.callback(action)
            }
            return noErr
        }
        InstallEventHandler(GetApplicationEventTarget(), handler, 1, &eventSpec, selfPtr, &eventHandlerRef)
    }
}
