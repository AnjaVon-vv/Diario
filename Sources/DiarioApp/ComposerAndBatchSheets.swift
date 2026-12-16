import AppKit
import DiarioCore
import SwiftUI

/// 编辑态所见即所得内联图片附件：在 NSTextView 中直接渲染图片，序列化时无损还原为 Markdown `![alt](attachment:...)` 或 `pending:`。
final class DiarioInlineImageAttachment: NSTextAttachment {
    let markdownTag: String

    init(markdownTag: String, image: NSImage, maxWidth: CGFloat = 260, maxHeight: CGFloat = 145) {
        self.markdownTag = markdownTag
        super.init(data: nil, ofType: nil)
        let screenScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let pixelSize: CGSize
        if let rep = image.representations.max(by: { $0.pixelsWide * $0.pixelsHigh < $1.pixelsWide * $1.pixelsHigh }),
           rep.pixelsWide > 0, rep.pixelsHigh > 0 {
            pixelSize = CGSize(width: CGFloat(rep.pixelsWide), height: CGFloat(rep.pixelsHigh))
        } else {
            pixelSize = CGSize(width: image.size.width * screenScale, height: image.size.height * screenScale)
        }
        let nativeW = max(1, pixelSize.width / screenScale)
        let nativeH = max(1, pixelSize.height / screenScale)
        let ratio = min(1.0, min(maxWidth / nativeW, maxHeight / nativeH))
        let displaySize = CGSize(width: max(40, round(nativeW * ratio)), height: max(28, round(nativeH * ratio)))
        image.size = displaySize
        self.image = image
        self.bounds = CGRect(origin: CGPoint(x: 0, y: -3), size: displaySize)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// 编辑器动作控制器：用于将格式快捷条的「选中文字包裹 HTML/Markdown 标签」直达当前 NSTextView。
@MainActor
public final class ComposerEditorController {
    weak var textView: ComposerNSTextView?

    public init() {}

    /// 用 prefix/suffix 包裹当前选中的文字；若未选中文字则插入 placeholder 并高亮选中便于直接改写。
    public func wrapSelection(prefix: String, suffix: String, placeholder: String = "文字") {
        textView?.wrapSelection(prefix: prefix, suffix: suffix, placeholder: placeholder)
    }
}

/// 轻量暗黑富文本格式快捷条（自由取色器 + 文字色 / 背景高亮 / 字号 / 粗体 / 下划线，不写死颜色）。
public struct RichFormatToolbarView: View {
    let controller: ComposerEditorController
    let theme: DiarioTheme

    @State private var pickedColor: Color = .white

    public init(controller: ComposerEditorController, theme: DiarioTheme) {
        self.controller = controller
        self.theme = theme
    }

    private var currentHex: String {
        pickedColor.toHexString() ?? "#FFFFFF"
    }

    public var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: 4) {
                ColorPicker("", selection: $pickedColor, supportsOpacity: false)
                    .labelsHidden()
                    .scaleEffect(0.82)
                    .frame(width: 22, height: 18)
                    .help("自由选择任意颜色（支持色轮、滴管与 Hex）")

                Button {
                    controller.wrapSelection(
                        prefix: "<span style=\"color:\(currentHex)\">",
                        suffix: "</span>",
                        placeholder: "彩色文字"
                    )
                } label: {
                    Text("A")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(pickedColor)
                        .underline(true, color: pickedColor)
                        .padding(.horizontal, 5.5)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(Color.white.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help("将选中文字设为当前颜色 (\(currentHex))")

                Button {
                    controller.wrapSelection(
                        prefix: "<span style=\"background:\(currentHex)\">",
                        suffix: "</span>",
                        placeholder: "高亮文字"
                    )
                } label: {
                    Text("高亮")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(theme.textPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(pickedColor.opacity(0.28)))
                }
                .buttonStyle(.plain)
                .help("将选中文字背景设为当前颜色高亮 (\(currentHex))")
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.045)))

            Menu {
                Button("小号 (11px)") {
                    controller.wrapSelection(prefix: "<span style=\"font-size:11px\">", suffix: "</span>", placeholder: "小号文字")
                }
                Button("大号 (16px)") {
                    controller.wrapSelection(prefix: "<span style=\"font-size:16px\">", suffix: "</span>", placeholder: "大号文字")
                }
                Button("特大 (20px)") {
                    controller.wrapSelection(prefix: "<span style=\"font-size:20px\">", suffix: "</span>", placeholder: "特大文字")
                }
            } label: {
                Text("字号")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 6.5)
                    .padding(.vertical, 2.5)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("设置选中文字字号")

            formatChip("B", bold: true, help: "加粗 (**文字**)") {
                controller.wrapSelection(prefix: "**", suffix: "**", placeholder: "粗体")
            }
            formatChip("U", underline: true, help: "下划线 (<u>)") {
                controller.wrapSelection(prefix: "<u>", suffix: "</u>", placeholder: "下划线")
            }
        }
    }

    private func formatChip(
        _ title: String,
        fg: Color? = nil,
        bg: Color? = nil,
        bold: Bool = false,
        underline: Bool = false,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: bold ? .bold : .medium))
                .underline(underline)
                .foregroundStyle(fg ?? theme.textSecondary)
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(RoundedRectangle(cornerRadius: 6).fill(bg ?? Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

/// 原生 AppKit 所见即所得内联图片多行编辑器（速记窗、普通备注编辑框、子任务描述编辑框共用）：
/// - 100% 适配中文 IME（`hasMarkedText()` 时绝不误拦截回车/Esc）
/// - `⌘V` 优先检测剪贴板真实图片数据，在光标位置直接渲染内联图片（Backspace 可直接删图），底层无损同步 Markdown
/// - 粘贴纯文本时强制 `pasteAsPlainText`，避免外部富文本样式污染
public struct IMEAwareComposerTextView: NSViewRepresentable {
    @Binding var text: String
    var placeholder: String
    var fontSize: CGFloat = 14.5
    var monospaced: Bool = false
    var autoFocus: Bool = true
    var maxInlineImageSize: CGSize = CGSize(width: 260, height: 145)
    var controller: ComposerEditorController? = nil
    var onSubmit: (() -> Void)? = nil
    var onCancel: (() -> Void)? = nil
    /// 解析已有 Markdown 中 `(attachment:<key>)` 或 `(pending:<key>)` 对应的预览图。
    var resolveImage: ((String) -> NSImage?)? = nil
    /// 拦截剪贴板图片回调：返回 (markdownTag, previewImage) 后直接在光标处渲染内联图片。
    var onPasteImage: (Data, String) -> (markdownTag: String, image: NSImage)?

    public func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    public func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        let tv = ComposerNSTextView()
        tv.drawsBackground = false
        tv.isRichText = true
        tv.importsGraphics = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.baseFont = monospaced
            ? NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            : NSFont.systemFont(ofSize: fontSize, weight: .regular)
        tv.baseTextColor = NSColor(red: 0.953, green: 0.957, blue: 0.973, alpha: 1.0)
        tv.maxInlineImageSize = maxInlineImageSize
        tv.insertionPointColor = NSColor(red: 0.655, green: 0.580, blue: 1.0, alpha: 1.0)
        tv.textContainerInset = NSSize(width: 6, height: 8)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        tv.placeholderText = placeholder
        tv.placeholderFontSize = max(11.5, fontSize - 1)
        tv.onCommandReturn = { [weak coord = context.coordinator] in coord?.parent.onSubmit?() }
        tv.onEscape = { [weak coord = context.coordinator] in coord?.parent.onCancel?() }
        tv.resolveImage = { [weak coord = context.coordinator] key in coord?.parent.resolveImage?(key) }
        tv.onPasteImage = { [weak coord = context.coordinator] data, name in
            coord?.parent.onPasteImage(data, name)
        }
        tv.applyTypingStyle()
        tv.loadMarkdown(text)
        context.coordinator.lastSyncedText = text
        controller?.textView = tv
        scroll.documentView = tv

        if autoFocus {
            DispatchQueue.main.async {
                tv.window?.makeFirstResponder(tv)
            }
        }
        return scroll
    }

    public func updateNSView(_ nsView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = nsView.documentView as? ComposerNSTextView else { return }
        controller?.textView = tv
        tv.resolveImage = { [weak coord = context.coordinator] key in coord?.parent.resolveImage?(key) }
        if text != context.coordinator.lastSyncedText && !tv.hasMarkedText() {
            tv.loadMarkdown(text)
            context.coordinator.lastSyncedText = text
            let end = tv.textStorage?.length ?? 0
            tv.setSelectedRange(NSRange(location: end, length: 0))
            tv.applyTypingStyle()
            tv.needsDisplay = true
        }
    }

    public final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: IMEAwareComposerTextView
        var lastSyncedText: String = ""

        init(parent: IMEAwareComposerTextView) {
            self.parent = parent
        }

        public func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? ComposerNSTextView else { return }
            let serialized = tv.serializedMarkdown()
            lastSyncedText = serialized
            if parent.text != serialized {
                parent.text = serialized
            }
            tv.applyTypingStyle()
            tv.needsDisplay = true
        }
    }
}

/// 定制 NSTextView：拦截 ⌘⏎ / Esc / ⌘V（含 performKeyEquivalent，确保非激活浮窗下 100% 触发贴图），所见即所得渲染内联图片。
final class ComposerNSTextView: NSTextView {
    var placeholderText: String = ""
    var placeholderFontSize: CGFloat = 13.5
    var baseFont: NSFont = NSFont.systemFont(ofSize: 14.5, weight: .regular)
    var baseTextColor: NSColor = NSColor(red: 0.953, green: 0.957, blue: 0.973, alpha: 1.0)
    var maxInlineImageSize: CGSize = CGSize(width: 260, height: 145)
    var onCommandReturn: (() -> Void)?
    var onEscape: (() -> Void)?
    var resolveImage: ((String) -> NSImage?)?
    var onPasteImage: ((Data, String) -> (markdownTag: String, image: NSImage)?)?

    var baseAttributes: [NSAttributedString.Key: Any] {
        let para = NSMutableParagraphStyle()
        para.lineSpacing = 3
        return [
            .font: baseFont,
            .foregroundColor: baseTextColor,
            .paragraphStyle: para,
        ]
    }

    func applyTypingStyle() {
        typingAttributes = baseAttributes
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let isEmptyContent = (textStorage?.length ?? 0) == 0
        if isEmptyContent && !hasMarkedText() && !placeholderText.isEmpty {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: placeholderFontSize),
                .foregroundColor: NSColor(red: 0.455, green: 0.482, blue: 0.580, alpha: 0.85),
            ]
            let inset = textContainerInset
            let rect = NSRect(x: inset.width + 5, y: inset.height, width: bounds.width - 20, height: 48)
            placeholderText.draw(in: rect, withAttributes: attrs)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // 确保在 .nonactivatingPanel（速记浮窗）和弹窗内按 ⌘V / ⌘C / ⌘X / ⌘A / ⌘Z 都能稳定直达当前输入框
        if event.type == .keyDown, window?.firstResponder === self {
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if mods == [.command] {
                switch chars {
                case "v":
                    paste(nil)
                    return true
                case "c":
                    copy(nil)
                    return true
                case "x":
                    cut(nil)
                    return true
                case "a":
                    selectAll(nil)
                    return true
                default:
                    break
                }
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        // 中文 IME 正在拼字/选词时绝不拦截回车与 Esc
        if hasMarkedText() {
            super.keyDown(with: event)
            return
        }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.keyCode == 36 && mods.contains(.command), let onCommandReturn { // ⌘Return
            onCommandReturn()
            return
        }
        if event.keyCode == 53, let onEscape { // Esc
            onEscape()
            return
        }
        super.keyDown(with: event)
    }

    override func paste(_ sender: Any?) {
        // 优先检测剪贴板是否含真实图片（解决访达/微信/截图工具同时写入文件名 .string 导致旧逻辑失效的问题）
        if ClipboardImageHelper.hasImageOnPasteboard(),
           let (data, name) = ClipboardImageHelper.readImageFromPasteboard() {
            if let result = onPasteImage?(data, name) {
                insertInlineImageAtCaret(markdownTag: result.markdownTag, image: result.image)
            }
            return
        }
        pasteAsPlainText(sender)
    }

    /// 将 Markdown 字符串反序列化为带内联图片附件的 NSAttributedString 加载到编辑器。
    func loadMarkdown(_ markdown: String) {
        let result = NSMutableAttributedString()
        let pattern = #"!\[([^\]]*)\]\((attachment|pending):([^)\s]+)\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            textStorage?.setAttributedString(NSAttributedString(string: markdown, attributes: baseAttributes))
            return
        }
        let nsStr = markdown as NSString
        let matches = regex.matches(in: markdown, range: NSRange(location: 0, length: nsStr.length))
        var cursor = 0

        for match in matches {
            let key = nsStr.substring(with: match.range(at: 3))
            guard let img = resolveImage?(key) else { continue }

            if match.range.location > cursor {
                let textPart = nsStr.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(NSAttributedString(string: textPart, attributes: baseAttributes))
            }

            let fullTag = nsStr.substring(with: match.range)
            let att = DiarioInlineImageAttachment(
                markdownTag: fullTag,
                image: img,
                maxWidth: maxInlineImageSize.width,
                maxHeight: maxInlineImageSize.height
            )
            let attStr = NSMutableAttributedString(attachment: att)
            attStr.addAttributes(baseAttributes, range: NSRange(location: 0, length: attStr.length))
            result.append(attStr)
            cursor = match.range.location + match.range.length
        }

        if cursor < nsStr.length {
            let tail = nsStr.substring(from: cursor)
            result.append(NSAttributedString(string: tail, attributes: baseAttributes))
        }

        textStorage?.setAttributedString(result)
        applyTypingStyle()
    }

    /// 将当前编辑器内容（含内联图片附件）无损序列化回标准 Markdown 字符串。
    func serializedMarkdown() -> String {
        guard let storage = textStorage, storage.length > 0 else { return "" }
        var out = ""
        let fullRange = NSRange(location: 0, length: storage.length)
        storage.enumerateAttributes(in: fullRange, options: []) { attrs, range, _ in
            if let att = attrs[.attachment] as? DiarioInlineImageAttachment {
                out += att.markdownTag
            } else {
                let raw = (storage.string as NSString).substring(with: range)
                // 过滤系统自带的孤立对象替换符
                out += raw.replacingOccurrences(of: "\u{FFFC}", with: "")
            }
        }
        return out
    }

    /// 在当前光标处直接插入所见即所得内联图片（保持当前行缩进，前后按需补换行）。
    private func insertInlineImageAtCaret(markdownTag: String, image: NSImage) {
        let sel = selectedRange()
        let nsStr = (textStorage?.string ?? "") as NSString
        let lineRange = nsStr.lineRange(for: NSRange(location: sel.location, length: 0))
        let lineBeforeCaret = nsStr.substring(with: NSRange(location: lineRange.location, length: sel.location - lineRange.location))
        let leadingIndent = String(lineBeforeCaret.prefix { $0 == " " || $0 == "\t" })
        let hasTextBeforeCaret = !lineBeforeCaret.trimmingCharacters(in: .whitespaces).isEmpty

        let insertion = NSMutableAttributedString()
        if hasTextBeforeCaret {
            insertion.append(NSAttributedString(string: "\n" + leadingIndent, attributes: baseAttributes))
        }

        let att = DiarioInlineImageAttachment(
            markdownTag: markdownTag,
            image: image,
            maxWidth: maxInlineImageSize.width,
            maxHeight: maxInlineImageSize.height
        )
        let attStr = NSMutableAttributedString(attachment: att)
        attStr.addAttributes(baseAttributes, range: NSRange(location: 0, length: attStr.length))
        insertion.append(attStr)

        let afterLoc = sel.location + sel.length
        if afterLoc < nsStr.length {
            let nextChar = nsStr.substring(with: NSRange(location: afterLoc, length: 1))
            if nextChar != "\n" {
                insertion.append(NSAttributedString(string: "\n" + leadingIndent, attributes: baseAttributes))
            }
        } else {
            insertion.append(NSAttributedString(string: "\n" + leadingIndent, attributes: baseAttributes))
        }

        if shouldChangeText(in: sel, replacementString: insertion.string) {
            textStorage?.replaceCharacters(in: sel, with: insertion)
            didChangeText()
            let newLoc = sel.location + insertion.length
            setSelectedRange(NSRange(location: newLoc, length: 0))
            applyTypingStyle()
        }
    }

    /// 用 prefix / suffix 包裹当前选区（未选中时插入 placeholder 并选中，方便直接输入）。
    func wrapSelection(prefix: String, suffix: String, placeholder: String) {
        let sel = selectedRange()
        let currentStr = (textStorage?.string ?? "") as NSString
        let safeLoc = min(sel.location, currentStr.length)
        let safeLen = min(sel.length, currentStr.length - safeLoc)
        let safeRange = NSRange(location: safeLoc, length: safeLen)

        let selectedText = safeLen > 0 ? currentStr.substring(with: safeRange) : ""
        let inner = selectedText.isEmpty ? placeholder : selectedText
        let replacement = prefix + inner + suffix
        let attr = NSAttributedString(string: replacement, attributes: baseAttributes)

        if shouldChangeText(in: safeRange, replacementString: replacement) {
            textStorage?.replaceCharacters(in: safeRange, with: attr)
            didChangeText()
            let prefixLen = (prefix as NSString).length
            let innerLen = (inner as NSString).length
            if selectedText.isEmpty {
                setSelectedRange(NSRange(location: safeLoc + prefixLen, length: innerLen))
            } else {
                setSelectedRange(NSRange(location: safeLoc + (replacement as NSString).length, length: 0))
            }
            applyTypingStyle()
            window?.makeFirstResponder(self)
        }
    }
}

/// 速记录入组件（主窗口「+ 新建」弹窗与 `⌥Space` 可自由缩放浮窗 100% 共用）。
public struct QuickComposerView: View {
    @Bindable var state: DiarioAppState
    let headerSubtitle: String
    let isFloatingPanel: Bool
    let onDismiss: () -> Void

    @State private var rawText: String = ""
    @State private var pastedImages: [(id: UUID, token: String, data: Data, name: String)] = []
    @State private var showMoreProjects = false
    @State private var showMoreTags = false
    @State private var showMoreDates = false

    public init(
        state: DiarioAppState,
        headerSubtitle: String = "⌘⏎ 记下",
        isFloatingPanel: Bool = false,
        onDismiss: @escaping () -> Void
    ) {
        self.state = state
        self.headerSubtitle = headerSubtitle
        self.isFloatingPanel = isFloatingPanel
        self.onDismiss = onDismiss
    }

    private var theme: DiarioTheme { state.theme }
    private var parsed: ParsedInput { InputParser.parse(rawText) }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 标题栏
            HStack {
                HStack(spacing: 6) {
                    Text("✦ 快速记下")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    Text(headerSubtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.textMuted)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.06)))
                }
                Spacer()
                Button("Esc 关闭") { onDismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.07)))
            }

            // 多行录入框（原生 IME + 所见即所得 ⌘V 光标处贴图；浮窗模式下随窗口缩放自动伸展）
            IMEAwareComposerTextView(
                text: $rawText,
                placeholder: "首行标题支持 ¥项目 #标签 @高 &今天；第二行起作备注，用 - [ ] 开头建子任务（缩进作描述）…",
                onSubmit: { submit() },
                onCancel: { onDismiss() },
                resolveImage: { key in
                    guard let item = pastedImages.first(where: { $0.token == key }) else { return nil }
                    return NSImage(data: item.data)
                },
                onPasteImage: { data, name in
                    guard let img = NSImage(data: data) else { return nil }
                    let id = UUID()
                    let token = String(id.uuidString.prefix(8)).lowercased()
                    pastedImages.append((id, token, data, name))
                    return (InlineMarkdownParser.pendingMarkdownTag(alt: name, token: token), img)
                }
            )
            .frame(minHeight: 82, maxHeight: isFloatingPanel ? .infinity : 170)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.055)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.accentBorder, lineWidth: 1))

            // 实时语法解析预览条（只要输入非空即展示）
            if !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                FlowLayout(spacing: 6) {
                    Text("识别：")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.textMuted)
                    if !parsed.title.isEmpty {
                        previewPill("「\(parsed.title)」", fg: theme.textPrimary, bg: Color.white.opacity(0.07))
                    }
                    if !parsed.project.isEmpty {
                        previewPill("¥\(parsed.project)", fg: theme.accent, bg: theme.accentSoft)
                    }
                    ForEach(parsed.tags, id: \.self) { tag in
                        previewPill("#\(tag)", fg: Color(red: 0.969, green: 0.604, blue: 0.780), bg: Color(red: 0.957, green: 0.447, blue: 0.714).opacity(0.15))
                    }
                    if let pri = parsed.priority {
                        previewPill(pri.shortLabel, fg: theme.color(for: pri), bg: theme.color(for: pri).opacity(0.16))
                    }
                    if !parsed.started.isEmpty {
                        previewPill("始 \(parsed.started)", fg: theme.success, bg: theme.successSoft)
                    }
                    if !parsed.note.isEmpty {
                        previewPill("≡ 含备注", fg: theme.textSecondary, bg: Color.white.opacity(0.06))
                    }
                    if !parsed.subtasks.isEmpty {
                        previewPill("☑ \(parsed.subtasks.count) 条子任务", fg: theme.accent, bg: theme.accentSoft)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.035)))
            }

            // 四行分栏快插区（统一胶囊风格，大量项目/标签统一进带搜索的暗黑玻璃弹层）
            VStack(alignment: .leading, spacing: 7) {
                if !state.allProjects.isEmpty {
                    quickInsertRow(label: "项目") {
                        ForEach(state.allProjects.prefix(4)) { p in
                            quickChip("¥\(p.name)", tint: nil) { insertProjectToken("¥\(p.name)") }
                        }
                        if state.allProjects.count > 4 {
                            uniformMoreChip("更多(\(state.allProjects.count - 4))", isPresented: $showMoreProjects) {
                                SearchableQuickPickerPopover(
                                    title: "全部项目（\(state.allProjects.count)）",
                                    placeholder: "搜索或输入新项目名…",
                                    prefix: "¥",
                                    items: state.allProjects.map { ($0.name, "¥\($0.name)", "", $0.taskCount) },
                                    theme: theme
                                ) { token in
                                    insertProjectToken(token)
                                    showMoreProjects = false
                                }
                            }
                        }
                    }
                }

                if !state.allTags.isEmpty {
                    quickInsertRow(label: "标签") {
                        ForEach(state.allTags.prefix(5)) { g in
                            quickChip("#\(g.name)", tint: Color(hex: g.color)) { insertTagToken("#\(g.name)") }
                        }
                        if state.allTags.count > 5 {
                            uniformMoreChip("更多(\(state.allTags.count - 5))", isPresented: $showMoreTags) {
                                SearchableQuickPickerPopover(
                                    title: "全部标签（\(state.allTags.count)）",
                                    placeholder: "搜索或输入新标签名…",
                                    prefix: "#",
                                    items: state.allTags.map { ($0.name, "#\($0.name)", $0.color, $0.taskCount) },
                                    theme: theme
                                ) { token in
                                    insertTagToken(token)
                                    showMoreTags = false
                                }
                            }
                        }
                    }
                }

                quickInsertRow(label: "优先级") {
                    quickChip("@高", tint: theme.priorityHighColor) { insertPriorityToken("@高") }
                    quickChip("@中", tint: theme.priorityMedColor) { insertPriorityToken("@中") }
                    quickChip("@无", tint: nil) { insertPriorityToken("@无") }
                }

                quickInsertRow(label: "日期") {
                    quickChip("&今天", tint: theme.success) { insertDateToken("&今天") }
                    quickChip("&明天", tint: nil) { insertDateToken("&明天") }
                    quickChip("&后天", tint: nil) { insertDateToken("&后天") }
                    quickChip("&昨天", tint: nil) { insertDateToken("&昨天") }
                    uniformMoreChip("选择日期", isPresented: $showMoreDates) {
                        QuickDatePickerPopover(
                            initialStamp: parsed.started,
                            theme: theme
                        ) { token in
                            insertDateToken(token)
                            showMoreDates = false
                        }
                    }
                }
            }

            Divider().overlay(theme.hairline)

            HStack(spacing: 8) {
                Button("＋ 子任务") { insertSubtaskLine() }
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 7).fill(theme.accentSoft))
                    .help("新起一行插入 `- [ ] ` 子任务项（下一行缩进 2 空格可写子任务描述）")

                Text(parsed.subtasks.isEmpty ? "⌘V 贴图 · 缩进作描述 · ⌘⏎ 记下" : "缩进作描述 · 贴图归首条子任务 · ⌘⏎ 记下")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.textMuted)
                    .lineLimit(1)
                Spacer()
                Button("记下") { submit() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(parsed.title.isEmpty ? theme.accent.opacity(0.35) : theme.accent)
                    )
                    .disabled(parsed.title.isEmpty)
            }
        }
        .padding(18)
        .frame(
            minWidth: isFloatingPanel ? 420 : 540,
            maxWidth: isFloatingPanel ? .infinity : 540,
            minHeight: isFloatingPanel ? 260 : nil,
            maxHeight: isFloatingPanel ? .infinity : nil
        )
        .background {
            if !isFloatingPanel {
                ZStack {
                    WindowBlurBackdrop(material: .popover, blendingMode: .withinWindow, blurAlpha: 1.0)
                    theme.glassBaseColor.opacity(0.44)
                    LinearGradient(
                        colors: [Color.white.opacity(0.075), .clear],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(diarioGlassStroke(theme: theme, elevated: true, highlighted: false), lineWidth: 1)
                )
            }
        }
        .shadow(color: isFloatingPanel ? .clear : Color.black.opacity(0.55), radius: 32, y: 14)
    }

    private func previewPill(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6).fill(bg))
    }

    private func quickInsertRow<Content: View>(label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.textMuted)
                .frame(width: 40, alignment: .leading)
            HStack(spacing: 6) {
                content()
            }
            Spacer(minLength: 0)
        }
    }

    /// 与其它快插胶囊完全同风格的「更多 ▾」按钮，点击弹出统一暗黑弹层（彻底替代突兀的原生 Menu）。
    private func uniformMoreChip<PopoverContent: View>(
        _ title: String,
        isPresented: Binding<Bool>,
        @ViewBuilder content: @escaping () -> PopoverContent
    ) -> some View {
        Button {
            isPresented.wrappedValue.toggle()
        } label: {
            HStack(spacing: 3) {
                Text(title)
                Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .semibold))
            }
            .font(.system(size: 11.5))
            .foregroundStyle(theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .popover(isPresented: isPresented, arrowEdge: .bottom, content: content)
    }

    private func quickChip(_ label: String, tint: Color?, action: @escaping () -> Void) -> some View {
        Button(label, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11.5))
            .foregroundStyle(tint?.opacity(0.95) ?? theme.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 7).fill((tint ?? Color.white).opacity(tint != nil ? 0.12 : 0.06)))
    }

    /// 切换项目：移除首行所有已有 `¥项目` 后写入新项目，保证多次点击永远只有一个。
    private func insertProjectToken(_ token: String) {
        updateFirstLineTokens { parts in
            parts.removeAll { $0.hasPrefix("¥") && $0.count > 1 }
            parts.append(token)
        }
    }

    /// 切换优先级：移除首行所有已有 `@高/@中/@无/@低` 后写入新优先级，保证多次点击永远只有一个。
    private func insertPriorityToken(_ token: String) {
        let priorityTokens: Set<String> = ["@高", "@中", "@无", "@低"]
        updateFirstLineTokens { parts in
            parts.removeAll { priorityTokens.contains($0) }
            parts.append(token)
        }
    }

    /// 添加标签：支持多选，但同一 `#标签`（忽略大小写）已存在时不重复插入。
    private func insertTagToken(_ token: String) {
        updateFirstLineTokens { parts in
            let exists = parts.contains { $0.caseInsensitiveCompare(token) == .orderedSame }
            if !exists {
                parts.append(token)
            }
        }
    }

    private func updateFirstLineTokens(_ mutate: (inout [String]) -> Void) {
        var lines = rawText.components(separatedBy: "\n")
        let head = lines.first?.trimmingCharacters(in: .whitespaces) ?? ""
        var parts = head.isEmpty ? [] : head.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        mutate(&parts)
        lines[0] = parts.joined(separator: " ")
        rawText = lines.joined(separator: "\n")
    }

    /// 插入或替换首行已有的首个合法 `&日期` token，避免连续点选日期导致新日期被忽略。
    private func insertDateToken(_ token: String) {
        var lines = rawText.components(separatedBy: "\n")
        let head = lines.first?.trimmingCharacters(in: .whitespaces) ?? ""
        if head.isEmpty {
            lines[0] = token
            rawText = lines.joined(separator: "\n")
            return
        }
        var parts = head.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var replaced = false
        for i in parts.indices {
            if parts[i].hasPrefix("&"), !InputParser.parse(parts[i]).started.isEmpty {
                parts[i] = token
                replaced = true
                break
            }
        }
        if !replaced {
            parts.append(token)
        }
        lines[0] = parts.joined(separator: " ")
        rawText = lines.joined(separator: "\n")
    }

    /// 在正文末尾新起一行插入 `- [ ] ` 子任务模板。
    private func insertSubtaskLine() {
        if rawText.isEmpty {
            rawText = "\n- [ ] "
        } else if rawText.hasSuffix("\n") {
            rawText += "- [ ] "
        } else {
            rawText += "\n- [ ] "
        }
    }

    private func submit() {
        guard !parsed.title.isEmpty else { return }
        // 只提交正文中仍然保留的内联图片（被 Backspace 删掉的临时图自动过滤）
        let activeImgs = pastedImages
            .filter { rawText.contains("(pending:\($0.token))") }
            .map { ($0.token, $0.data, $0.name) }
        if state.createTaskFromComposer(rawText: rawText, pastedImages: activeImgs) {
            rawText = ""
            pastedImages = []
            onDismiss()
        }
    }
}

/// 速记窗大量项目 / 标签专用带搜索暗黑玻璃弹层（实时过滤、悬停高亮、回车即选或新建）。
private struct SearchableQuickPickerPopover: View {
    let title: String
    let placeholder: String
    let prefix: String
    let items: [(name: String, token: String, colorHex: String, count: Int)]
    let theme: DiarioTheme
    let onPick: (String) -> Void

    @State private var query: String = ""
    @State private var hoveredToken: String? = nil

    private var cleanQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filtered: [(name: String, token: String, colorHex: String, count: Int)] {
        let q = cleanQuery.lowercased()
        if q.isEmpty { return items }
        return items.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Text("回车选中")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.textMuted)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.textMuted)
                TextField(placeholder, text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textPrimary)
                    .onSubmit {
                        if let first = filtered.first {
                            onPick(first.token)
                        } else if !cleanQuery.isEmpty {
                            let bare = cleanQuery.hasPrefix(prefix) ? String(cleanQuery.dropFirst()) : cleanQuery
                            if !bare.isEmpty { onPick("\(prefix)\(bare)") }
                        }
                    }
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.textMuted)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.07)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.borderSubtle, lineWidth: 1))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 3) {
                    if filtered.isEmpty {
                        if !cleanQuery.isEmpty {
                            let bare = cleanQuery.hasPrefix(prefix) ? String(cleanQuery.dropFirst()) : cleanQuery
                            Button {
                                if !bare.isEmpty { onPick("\(prefix)\(bare)") }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.accent)
                                    Text("直接插入 \(prefix)\(bare)")
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(theme.accent)
                                    Spacer()
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accentSoft))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else {
                            Text("无匹配项")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.textMuted)
                                .padding(.vertical, 12)
                        }
                    } else {
                        ForEach(filtered, id: \.token) { item in
                            let col = Color(hex: item.colorHex)
                            let isHovered = hoveredToken == item.token
                            Button {
                                onPick(item.token)
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(col ?? theme.textMuted)
                                        .frame(width: 7, height: 7)
                                    Text(item.token)
                                        .font(.system(size: 12.5, weight: isHovered ? .medium : .regular))
                                        .foregroundStyle(col ?? theme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(item.count)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.textMuted)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(Color.white.opacity(0.06)))
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(isHovered ? theme.accentSoft : Color.white.opacity(0.035))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(isHovered ? theme.accentBorder : .clear, lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { inside in
                                hoveredToken = inside ? item.token : (hoveredToken == item.token ? nil : hoveredToken)
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 230)
        }
        .padding(12)
        .frame(width: 248)
        .preferredColorScheme(.dark)
    }
}

/// 速记窗「选择日期」暗黑图形化日历弹层：直接从日历任选一天插入 `&YYYY-MM-DD`。
private struct QuickDatePickerPopover: View {
    let initialStamp: String
    let theme: DiarioTheme
    let onPick: (String) -> Void

    @State private var pickedDate: Date

    init(initialStamp: String, theme: DiarioTheme, onPick: @escaping (String) -> Void) {
        self.initialStamp = initialStamp
        self.theme = theme
        self.onPick = onPick
        let initial = DateStamp.date(from: initialStamp) ?? Date()
        _pickedDate = State(initialValue: initial)
    }

    private var selectedStamp: String {
        DateStamp.string(from: pickedDate)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("选择指定日期")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer()
                Text("&\(selectedStamp)")
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.accent)
            }

            DatePicker("", selection: $pickedDate, displayedComponents: [.date])
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(theme.accent)

            Divider().overlay(theme.hairline)

            HStack {
                Button("回到今天") {
                    pickedDate = Date()
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(theme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07)))

                Spacer()

                Button("插入日期") {
                    onPick("&\(selectedStamp)")
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(theme.accent))
            }
        }
        .padding(12)
        .frame(width: 280)
        .preferredColorScheme(.dark)
    }
}

/// 批量编辑玻璃弹层（填了才改、留空不动，应用后自动出 5 秒撤销气泡）。
public struct BatchEditSheetView: View {
    @Bindable var state: DiarioAppState

    @State private var selectedPriority: TaskPriority? = nil
    @State private var projectMode: Int = 0 // 0=不变, 1=设为指定, 2=清空
    @State private var targetProjectName: String = ""
    @State private var tagMode: BatchTagMode = .unchanged
    @State private var tagInput: String = ""
    @State private var selectedTags: Set<String> = []

    @State private var setStarted = false
    @State private var clearStarted = false
    @State private var startedDate = Date()

    @State private var setEnded = false
    @State private var clearEnded = false
    @State private var endedDate = Date()

    @State private var setDoneAt = false
    @State private var clearDoneAt = false
    @State private var doneAtDate = Date()

    private var theme: DiarioTheme { state.theme }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("批量编辑 · 已选 \(state.selectedBatchIDs.count) 项任务")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text("只修改你选定或填写的字段，留空项保持原样不动")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.textMuted)
                }
                Spacer()
                Button("取消") { state.showBatchEditSheet = false }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.textSecondary)
            }

            // 1. 优先级
            HStack {
                Text("优先级")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 64, alignment: .leading)
                HStack(spacing: 6) {
                    batchPill("保持不变", active: selectedPriority == nil, tint: theme.accent) { selectedPriority = nil }
                    ForEach(TaskPriority.allCases, id: \.self) { pri in
                        batchPill(pri.shortLabel, active: selectedPriority == pri, tint: theme.color(for: pri)) {
                            selectedPriority = pri
                        }
                    }
                }
            }

            // 2. 项目
            HStack {
                Text("项目")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                    .frame(width: 64, alignment: .leading)
                HStack(spacing: 6) {
                    batchPill("保持不变", active: projectMode == 0, tint: theme.accent) { projectMode = 0 }
                    Menu {
                        ForEach(state.allProjects) { p in
                            Button(p.name) {
                                targetProjectName = p.name
                                projectMode = 1
                            }
                        }
                    } label: {
                        Text(projectMode == 1 && !targetProjectName.isEmpty ? "设为：\(targetProjectName) ▾" : "选择项目 ▾")
                            .font(.system(size: 12, weight: projectMode == 1 ? .semibold : .regular))
                            .foregroundStyle(projectMode == 1 ? theme.textPrimary : theme.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8).fill(projectMode == 1 ? theme.accentSoft : Color.white.opacity(0.06)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    batchPill("清空归属", active: projectMode == 2, tint: theme.danger) { projectMode = 2 }
                }
            }

            // 3. 标签（追加 / 移除 / 覆盖设为）
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("标签调整")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.textSecondary)
                    Spacer()
                    HStack(spacing: 4) {
                        batchPill("不变", active: tagMode == .unchanged, tint: theme.accent) { tagMode = .unchanged }
                        batchPill("追加", active: tagMode == .add, tint: theme.accent) { tagMode = .add }
                        batchPill("移除", active: tagMode == .remove, tint: theme.danger) { tagMode = .remove }
                        batchPill("覆盖设为", active: tagMode == .replace, tint: theme.accent) { tagMode = .replace }
                    }
                }
                if tagMode != .unchanged {
                    TextField("输入新标签（逗号分隔，可与下方候选混选）", text: $tagInput)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.06)))
                    if !state.allTags.isEmpty {
                        FlowLayout(spacing: 6) {
                            ForEach(state.allTags) { tag in
                                let picked = selectedTags.contains(tag.name)
                                Button("#\(tag.name)") {
                                    if picked { selectedTags.remove(tag.name) } else { selectedTags.insert(tag.name) }
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11.5, weight: picked ? .semibold : .regular))
                                .foregroundStyle(picked ? theme.textPrimary : theme.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(RoundedRectangle(cornerRadius: 7).fill(picked ? theme.accentSoft : Color.white.opacity(0.06)))
                            }
                        }
                    }
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.035)))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.borderSubtle, lineWidth: 1))

            // 4. 三组纯日期（开始 / 截止 / 完成）
            HStack(spacing: 10) {
                batchDateBox(title: "开始日期", setFlag: $setStarted, clearFlag: $clearStarted, date: $startedDate)
                batchDateBox(title: "截止日期", setFlag: $setEnded, clearFlag: $clearEnded, date: $endedDate)
                batchDateBox(title: "完成日期", setFlag: $setDoneAt, clearFlag: $clearDoneAt, date: $doneAtDate)
            }

            Divider().overlay(theme.hairline)

            HStack {
                Spacer()
                Button("取消") { state.showBatchEditSheet = false }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                Button("应用修改（5s 可撤销）") { commit() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9).fill(theme.accent))
            }
        }
        .padding(20)
        .frame(width: 560)
        .diarioGlassCard(theme: theme, cornerRadius: 18, elevated: true)
        .shadow(color: Color.black.opacity(0.55), radius: 34, y: 14)
    }

    private func batchPill(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: active ? .semibold : .regular))
            .foregroundStyle(active ? theme.textPrimary : theme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(active ? tint.opacity(0.28) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(active ? tint.opacity(0.6) : .clear, lineWidth: 1))
    }

    private func batchDateBox(title: String, setFlag: Binding<Bool>, clearFlag: Binding<Bool>, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
                Spacer()
                Toggle("清空", isOn: clearFlag)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .onChange(of: clearFlag.wrappedValue) { _, cleared in
                        if cleared { setFlag.wrappedValue = false }
                    }
            }
            Toggle("设为日期", isOn: setFlag)
                .toggleStyle(.checkbox)
                .font(.system(size: 11.5))
                .onChange(of: setFlag.wrappedValue) { _, on in
                    if on { clearFlag.wrappedValue = false }
                }
            if setFlag.wrappedValue {
                DatePicker("", selection: date, displayedComponents: .date)
                    .datePickerStyle(.compact)
                    .labelsHidden()
            } else {
                Text(clearFlag.wrappedValue ? "将清空" : "保持不变")
                    .font(.system(size: 11.5))
                    .foregroundStyle(clearFlag.wrappedValue ? theme.danger : theme.textMuted)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 11).fill(Color.white.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(theme.borderSubtle, lineWidth: 1))
    }

    private func commit() {
        let projChange: FieldChange<String>
        switch projectMode {
        case 1 where !targetProjectName.isEmpty: projChange = .set(targetProjectName)
        case 2: projChange = .clear
        default: projChange = .unchanged
        }

        let extraTags = tagInput
            .split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let mergedTags = Array(selectedTags.union(extraTags))

        let startedChange: FieldChange<String> = clearStarted ? .clear : (setStarted ? .set(DateStamp.string(from: startedDate)) : .unchanged)
        let endedChange: FieldChange<String> = clearEnded ? .clear : (setEnded ? .set(DateStamp.string(from: endedDate)) : .unchanged)
        let doneChange: FieldChange<String> = clearDoneAt ? .clear : (setDoneAt ? .set(DateStamp.string(from: doneAtDate)) : .unchanged)

        let patch = BatchEditPatch(
            priority: selectedPriority,
            projectName: projChange,
            tagMode: tagMode,
            tags: mergedTags,
            started: startedChange,
            ended: endedChange,
            doneAt: doneChange
        )
        state.applyBatchEdit(patch)
    }
}

/// 原生高清可滚轮缩放/触控板捏合/拖拽平移看图画布（直接绘制原图 CGImage，60fps 丝滑无模糊，主窗大图层与悬浮独立看图窗共用）。
struct ZoomableImageCanvasView: NSViewRepresentable {
    let cgImage: CGImage
    let pixelSize: CGSize
    @Binding var zoomScale: CGFloat
    @Binding var actualPixelMode: Bool

    func makeNSView(context: Context) -> ZoomableCanvasNSView {
        let view = ZoomableCanvasNSView()
        view.configure(cgImage: cgImage, pixelSize: pixelSize)
        view.onScaleChanged = { newScale, isActual in
            DispatchQueue.main.async {
                if zoomScale != newScale { zoomScale = newScale }
                if actualPixelMode != isActual { actualPixelMode = isActual }
            }
        }
        return view
    }

    func updateNSView(_ nsView: ZoomableCanvasNSView, context: Context) {
        nsView.configure(cgImage: cgImage, pixelSize: pixelSize)
        nsView.syncFromBinding(zoomScale: zoomScale, actualPixelMode: actualPixelMode)
    }
}

final class ZoomableCanvasNSView: NSView {
    private var cgImage: CGImage?
    private var pixelSize: CGSize = .zero
    private var currentZoom: CGFloat = 1.0
    private var isActualPixelMode: Bool = false
    private var panOffset: CGSize = .zero
    private var lastDragPoint: NSPoint?

    var onScaleChanged: ((CGFloat, Bool) -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func configure(cgImage: CGImage, pixelSize: CGSize) {
        if self.cgImage !== cgImage {
            self.cgImage = cgImage
            self.pixelSize = pixelSize
            self.panOffset = .zero
            needsDisplay = true
        }
    }

    func syncFromBinding(zoomScale: CGFloat, actualPixelMode: Bool) {
        let changed = abs(currentZoom - zoomScale) > 0.001 || isActualPixelMode != actualPixelMode
        if changed {
            currentZoom = zoomScale
            isActualPixelMode = actualPixelMode
            if !actualPixelMode && zoomScale <= 1.01 {
                panOffset = .zero
            }
            needsDisplay = true
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext, let cgImage else { return }

        let scaleFactor = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        let nativeW = max(1, pixelSize.width / scaleFactor)
        let nativeH = max(1, pixelSize.height / scaleFactor)
        let availW = max(1, bounds.width - 16)
        let availH = max(1, bounds.height - 16)
        let fitRatio = min(1.0, min(availW / nativeW, availH / nativeH))

        let drawW: CGFloat = isActualPixelMode ? pixelSize.width : nativeW * fitRatio * currentZoom
        let drawH: CGFloat = isActualPixelMode ? pixelSize.height : nativeH * fitRatio * currentZoom

        // 限制平移范围不把图片拖出视野之外
        let maxPanX = max(0, (drawW - bounds.width) / 2 + 24)
        let maxPanY = max(0, (drawH - bounds.height) / 2 + 24)
        let clampedX = min(max(-maxPanX, panOffset.width), maxPanX)
        let clampedY = min(max(-maxPanY, panOffset.height), maxPanY)
        panOffset = CGSize(width: clampedX, height: clampedY)

        let drawRect = CGRect(
            x: (bounds.width - drawW) / 2 + clampedX,
            y: (bounds.height - drawH) / 2 + clampedY,
            width: drawW,
            height: drawH
        )

        ctx.saveGState()
        let clipPath = CGPath(roundedRect: drawRect, cornerWidth: 10, cornerHeight: 10, transform: nil)
        ctx.addPath(clipPath)
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(cgImage, in: drawRect)
        ctx.restoreGState()
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.006 : event.scrollingDeltaY * 0.08
        guard abs(delta) > 0.0001 else { return }
        isActualPixelMode = false
        let next = min(8.0, max(0.25, currentZoom * (1.0 + delta)))
        currentZoom = next
        if next <= 1.01 { panOffset = .zero }
        needsDisplay = true
        onScaleChanged?(currentZoom, false)
    }

    override func magnify(with event: NSEvent) {
        isActualPixelMode = false
        let next = min(8.0, max(0.25, currentZoom * (1.0 + event.magnification)))
        currentZoom = next
        if next <= 1.01 { panOffset = .zero }
        needsDisplay = true
        onScaleChanged?(currentZoom, false)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            if isActualPixelMode || currentZoom > 1.05 {
                isActualPixelMode = false
                currentZoom = 1.0
                panOffset = .zero
            } else {
                isActualPixelMode = false
                currentZoom = 2.0
            }
            needsDisplay = true
            onScaleChanged?(currentZoom, isActualPixelMode)
            return
        }
        lastDragPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let last = lastDragPoint else { return }
        let cur = convert(event.locationInWindow, from: nil)
        panOffset.width += cur.x - last.x
        panOffset.height += cur.y - last.y
        lastDragPoint = cur
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        lastDragPoint = nil
    }
}

/// 本地附图高清大图预览弹层：
/// - 全局统一暗黑 Liquid Glass 风格
/// - 外框按图片比例自适应，支持右下角拖拽自由调节外框大小（双击顶栏恢复自适应）
/// - 支持鼠标滚轮缩放、触控板捏合缩放、拖拽平移、双击切换与 1:1 原始像素查看
public struct ImageLightboxOverlay: View {
    @Bindable var state: DiarioAppState
    let attachment: TaskAttachment

    @State private var zoomScale: CGFloat = 1.0
    @State private var actualPixelMode: Bool = false
    @State private var customBoxSize: CGSize? = nil
    @State private var dragStartSize: CGSize? = nil

    private var theme: DiarioTheme { state.theme }
    private var fileURL: URL { state.attachmentFileURL(attachment) }

    public var body: some View {
        let loaded = ClipboardImageHelper.loadFullResolutionCGImage(from: fileURL)
        let screenScale = NSScreen.main?.backingScaleFactor ?? 2.0

        GeometryReader { geo in
            let maxBoxW = max(560, geo.size.width - 48)
            let maxBoxH = max(340, geo.size.height - 48)
            // 保证最小宽度足以完整单行容纳顶部工具栏，绝不把按钮和分辨率标签挤成竖条
            let minBoxW: CGFloat = min(maxBoxW, 560)
            let minBoxH: CGFloat = min(maxBoxH, 340)
            let headerChromeH: CGFloat = 68

            // 按图片原始逻辑尺寸自适应外框大小（小图保底舒适外框，大图舒展贴合窗口）
            let autoBoxSize: CGSize = {
                guard let loaded else { return CGSize(width: minBoxW, height: minBoxH) }
                let nativeW = loaded.pixelSize.width / screenScale
                let nativeH = loaded.pixelSize.height / screenScale
                let targetCanvasW = maxBoxW - 32
                let targetCanvasH = maxBoxH - headerChromeH
                let fitRatio = min(1.0, min(targetCanvasW / max(1, nativeW), targetCanvasH / max(1, nativeH)))
                let idealW = nativeW * fitRatio + 32
                let idealH = nativeH * fitRatio + headerChromeH
                return CGSize(
                    width: min(maxBoxW, max(minBoxW, idealW)),
                    height: min(maxBoxH, max(minBoxH, idealH))
                )
            }()

            let resolvedW = min(maxBoxW, max(minBoxW, customBoxSize?.width ?? autoBoxSize.width))
            let resolvedH = min(maxBoxH, max(minBoxH, customBoxSize?.height ?? autoBoxSize.height))

            ZStack {
                Color.black.opacity(0.68)
                    .ignoresSafeArea()
                    .onTapGesture { state.lightboxAttachment = nil }

                VStack(spacing: 10) {
                    // 顶部工具栏（按钮与分辨率严格单行固定宽度，仅文件名弹性省略；双击恢复外框自适应尺寸）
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
                                    glassToolButton(icon: "minus", help: "缩小（或滚轮向下）") {
                                        actualPixelMode = false
                                        zoomScale = max(0.25, zoomScale - 0.25)
                                    }
                                    glassToolButton(
                                        title: actualPixelMode ? "1:1" : "\(Int(round(zoomScale * 100)))%",
                                        highlighted: actualPixelMode,
                                        help: actualPixelMode ? "切回适应窗口" : "切换 1:1 原始像素"
                                    ) {
                                        actualPixelMode.toggle()
                                        zoomScale = 1.0
                                    }
                                    glassToolButton(icon: "plus", help: "放大（或滚轮向上）") {
                                        actualPixelMode = false
                                        zoomScale = min(8.0, zoomScale + 0.25)
                                    }
                                }
                                .padding(2)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.05)))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.borderSubtle, lineWidth: 1))
                            }

                            glassToolButton(icon: "doc.on.doc", title: "拷贝", help: "拷贝原图到剪贴板") {
                                if let img = NSImage(contentsOf: fileURL) {
                                    let pb = NSPasteboard.general
                                    pb.clearContents()
                                    pb.writeObjects([img])
                                }
                            }

                            glassToolButton(icon: "folder", title: "访达", help: "在访达中显示原文件") {
                                NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                            }

                            glassToolButton(icon: "xmark", highlighted: true, help: "关闭 (Esc)") {
                                state.lightboxAttachment = nil
                            }
                        }
                        .fixedSize()
                    }
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            customBoxSize = nil
                            actualPixelMode = false
                            zoomScale = 1.0
                        }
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
                .frame(width: resolvedW, height: resolvedH)
                .background(
                    ZStack {
                        WindowBlurBackdrop(material: .popover, blendingMode: .withinWindow, blurAlpha: 1.0)
                        theme.glassBaseColor.opacity(0.46)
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
                // 右下角自由调节外框大小手柄
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(theme.textMuted.opacity(0.7))
                        .padding(7)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 1)
                                .onChanged { value in
                                    if dragStartSize == nil {
                                        dragStartSize = CGSize(width: resolvedW, height: resolvedH)
                                    }
                                    let base = dragStartSize ?? CGSize(width: resolvedW, height: resolvedH)
                                    // 居中弹层两侧对称缩放，移动量 ×2 让手柄跟手
                                    let nextW = min(maxBoxW, max(minBoxW, base.width + value.translation.width * 2))
                                    let nextH = min(maxBoxH, max(minBoxH, base.height + value.translation.height * 2))
                                    customBoxSize = CGSize(width: nextW, height: nextH)
                                }
                                .onEnded { _ in
                                    dragStartSize = nil
                                }
                        )
                        .help("拖拽调节预览框大小（双击顶部栏恢复自适应）")
                }
                .shadow(color: Color.black.opacity(0.5), radius: 30, y: 14)
            }
        }
        .focusEffectDisabled()
        .onChange(of: attachment.id) { _, _ in
            zoomScale = 1.0
            actualPixelMode = false
            customBoxSize = nil
        }
    }

    private func glassToolButton(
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
