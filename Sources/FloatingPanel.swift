import AppKit
import Foundation
import QuartzCore

final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

final class HoverPillButton: NSView {
    var onClick: (() -> Void)?
    var isSelectedState: Bool = false {
        didSet { updateAppearance() }
    }
    var isButtonEnabled: Bool = true {
        didSet {
            alphaValue = isButtonEnabled ? 1.0 : 0.42
            updateAppearance()
        }
    }

    private let iconView: NSImageView?
    private let titleLabel: NSTextField?
    private var isHovered = false
    private var isPressed = false
    private var trackingAreaRef: NSTrackingArea?

    init(
        frame: NSRect,
        title: String? = nil,
        symbolName: String? = nil,
        fontSize: CGFloat = 12.5,
        symbolSize: CGFloat = 12.5,
        tooltip: String? = nil
    ) {
        if let sym = symbolName {
            let iv = NSImageView()
            let cfg = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium)
            iv.image = NSImage(systemSymbolName: sym, accessibilityDescription: title ?? tooltip)?
                .withSymbolConfiguration(cfg)
            iv.imageScaling = .scaleProportionallyDown
            iv.contentTintColor = .labelColor
            self.iconView = iv
        } else {
            self.iconView = nil
        }

        if let t = title {
            let lbl = NSTextField(labelWithString: t)
            lbl.font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
            lbl.textColor = .labelColor
            lbl.alignment = .center
            lbl.lineBreakMode = .byClipping
            self.titleLabel = lbl
        } else {
            self.titleLabel = nil
        }

        super.init(frame: frame)
        self.toolTip = tooltip
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.cornerCurve = .continuous

        if let iv = iconView { addSubview(iv) }
        if let lbl = titleLabel { addSubview(lbl) }
        layoutChildren()
        updateAppearance()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setTitle(_ text: String) {
        titleLabel?.stringValue = text
        layoutChildren()
    }

    func setSymbol(_ symbolName: String, size: CGFloat = 12.5) {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
        iconView?.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: toolTip)?
            .withSymbolConfiguration(cfg)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateAppearance()
    }

    override func layout() {
        super.layout()
        layoutChildren()
    }

    private func layoutChildren() {
        let b = bounds
        if let iv = iconView, let lbl = titleLabel {
            let lblSize = lbl.intrinsicContentSize
            let iconW: CGFloat = 14
            let gap: CGFloat = 4
            let totalW = iconW + gap + lblSize.width
            let startX = round((b.width - totalW) / 2)
            iv.frame = NSRect(x: startX, y: round((b.height - 14) / 2), width: iconW, height: 14)
            lbl.frame = NSRect(
                x: startX + iconW + gap,
                y: round((b.height - lblSize.height) / 2) - 0.5,
                width: ceil(lblSize.width),
                height: ceil(lblSize.height)
            )
        } else if let iv = iconView {
            let s: CGFloat = 15
            iv.frame = NSRect(x: round((b.width - s) / 2), y: round((b.height - s) / 2), width: s, height: s)
        } else if let lbl = titleLabel {
            let lblSize = lbl.intrinsicContentSize
            lbl.frame = NSRect(
                x: round((b.width - lblSize.width) / 2),
                y: round((b.height - lblSize.height) / 2) - 0.5,
                width: ceil(lblSize.width),
                height: ceil(lblSize.height)
            )
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = trackingAreaRef {
            removeTrackingArea(old)
        }
        let ta = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(ta)
        trackingAreaRef = ta
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        updateAppearance()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        isPressed = false
        updateAppearance()
    }

    override func mouseDown(with event: NSEvent) {
        guard isButtonEnabled else { return }
        isPressed = true
        updateAppearance()
    }

    override func mouseUp(with event: NSEvent) {
        guard isButtonEnabled else { return }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        updateAppearance()
        if inside {
            onClick?()
        }
    }

    func updateAppearance() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let bg: NSColor
            if isPressed {
                bg = NSColor.labelColor.withAlphaComponent(0.18)
            } else if isSelectedState {
                bg = NSColor.controlAccentColor.withAlphaComponent(0.20)
            } else if isHovered {
                bg = NSColor.labelColor.withAlphaComponent(0.10)
            } else {
                bg = .clear
            }
            layer?.backgroundColor = bg.cgColor
            let fg: NSColor = isSelectedState ? NSColor.controlAccentColor : NSColor.labelColor
            titleLabel?.textColor = fg
            iconView?.contentTintColor = fg
        }
    }
}

final class DraggableHeaderView: NSView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        window?.performDrag(with: event)
    }
}

enum MarkdownFormatter {
    static func render(_ markdown: String, isError: Bool = false) -> NSAttributedString {
        let baseFont = NSFont.systemFont(ofSize: 13.5, weight: .regular)
        let boldFont = NSFont.systemFont(ofSize: 13.5, weight: .semibold)
        let headingFont = NSFont.systemFont(ofSize: 14.5, weight: .semibold)
        let codeFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4.5
        paragraph.paragraphSpacing = 6

        let codeParagraph = NSMutableParagraphStyle()
        codeParagraph.lineSpacing = 3.0
        codeParagraph.paragraphSpacing = 2.0
        codeParagraph.firstLineHeadIndent = 8
        codeParagraph.headIndent = 8

        let baseColor: NSColor = isError ? .systemRed : .labelColor
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: baseColor,
            .paragraphStyle: paragraph,
        ]
        let codeBlockAttrs: [NSAttributedString.Key: Any] = [
            .font: codeFont,
            .foregroundColor: baseColor,
            .backgroundColor: NSColor.labelColor.withAlphaComponent(0.06),
            .paragraphStyle: codeParagraph,
        ]

        let lines = markdown.components(separatedBy: "\n")
        let result = NSMutableAttributedString()
        var inCodeBlock = false

        for (idx, rawLine) in lines.enumerated() {
            let trimmedFence = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmedFence.hasPrefix("```") {
                inCodeBlock.toggle()
                continue
            }

            if inCodeBlock {
                result.append(NSAttributedString(string: rawLine, attributes: codeBlockAttrs))
                if idx < lines.count - 1 {
                    result.append(NSAttributedString(string: "\n", attributes: codeBlockAttrs))
                }
                continue
            }

            var line = rawLine
            var lineFont = baseFont

            if line.hasPrefix("### ") {
                line = String(line.dropFirst(4))
                lineFont = headingFont
            } else if line.hasPrefix("## ") {
                line = String(line.dropFirst(3))
                lineFont = headingFont
            } else if line.hasPrefix("# ") {
                line = String(line.dropFirst(2))
                lineFont = headingFont
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                line = "• " + String(line.dropFirst(2))
            }

            let lineAttrs: [NSAttributedString.Key: Any] = [
                .font: lineFont,
                .foregroundColor: baseColor,
                .paragraphStyle: paragraph,
            ]
            result.append(parseInline(line, baseAttrs: lineAttrs, boldFont: boldFont, codeFont: codeFont))

            if idx < lines.count - 1 {
                result.append(NSAttributedString(string: "\n", attributes: baseAttrs))
            }
        }
        return result
    }

    private static func parseInline(
        _ line: String,
        baseAttrs: [NSAttributedString.Key: Any],
        boldFont: NSFont,
        codeFont: NSFont
    ) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let chars = Array(line)
        var i = 0
        var plain = ""

        func flushPlain() {
            if !plain.isEmpty {
                out.append(NSAttributedString(string: plain, attributes: baseAttrs))
                plain = ""
            }
        }

        while i < chars.count {
            if i + 1 < chars.count, chars[i] == "*", chars[i + 1] == "*" {
                if let end = findClosingDoubleStar(chars, from: i + 2) {
                    flushPlain()
                    let boldText = String(chars[(i + 2)..<end])
                    var attrs = baseAttrs
                    attrs[.font] = boldFont
                    out.append(NSAttributedString(string: boldText, attributes: attrs))
                    i = end + 2
                    continue
                }
            }
            if chars[i] == "`" {
                if let end = chars[(i + 1)...].firstIndex(of: "`") {
                    flushPlain()
                    let codeText = String(chars[(i + 1)..<end])
                    var attrs = baseAttrs
                    attrs[.font] = codeFont
                    attrs[.backgroundColor] = NSColor.labelColor.withAlphaComponent(0.08)
                    out.append(NSAttributedString(string: " \(codeText) ", attributes: attrs))
                    i = end + 1
                    continue
                }
            }
            plain.append(chars[i])
            i += 1
        }
        flushPlain()
        return out
    }

    private static func findClosingDoubleStar(_ chars: [Character], from start: Int) -> Int? {
        var j = start
        while j + 1 < chars.count {
            if chars[j] == "*", chars[j + 1] == "*" {
                return j
            }
            j += 1
        }
        return nil
    }
}

@MainActor
final class QuickBarPanelController {
    enum Mode {
        case hidden
        case toolbar
        case result
    }

    var onSelectAction: ((QuickAction) -> Void)?
    var onOpenSettings: (() -> Void)?
    var onStop: (() -> Void)?
    var onRetry: (() -> Void)?
    var onSwitchTranslateEngine: ((TranslateEnginePref) -> Void)?
    var onDismissed: (() -> Void)?
    var onVisibilityChanged: ((Bool) -> Void)?

    private(set) var mode: Mode = .hidden
    private var activeAction: QuickAction = .translate
    private var activeTranslateEngine: TranslateEnginePref = .auto
    private var rawResultText: String = ""
    private var lastWasError = false
    private var anchorPoint: NSPoint = .zero
    private var isStreaming = false
    private var loadingTimer: Timer?
    private var loadingStep = 0
    private var loadingStatusPrefix = ""
    private var pendingRenderWork: DispatchWorkItem?
    private var hasPendingDeltaRender = false
    private var renderGeneration: UInt64 = 0
    private var copyResetWork: DispatchWorkItem?

    private var panel: NonActivatingPanel!
    private var visualEffect: NSVisualEffectView!

    private var toolbarContainer: NSView!
    private var toolbarSeparator: NSView!
    private var barTranslateBtn: HoverPillButton!
    private var barSummarizeBtn: HoverPillButton!
    private var barExplainBtn: HoverPillButton!
    private var barCustomBtn: HoverPillButton!
    private var barSettingsBtn: HoverPillButton!

    private var resultContainer: NSView!
    private var headerView: DraggableHeaderView!
    private var tabTranslateBtn: HoverPillButton!
    private var tabSummarizeBtn: HoverPillButton!
    private var tabExplainBtn: HoverPillButton!
    private var tabCustomBtn: HoverPillButton!
    private var cardSettingsBtn: HoverPillButton!
    private var cardCloseBtn: HoverPillButton!
    private var topDivider: NSView!
    private var scrollView: NSScrollView!
    private var textView: NSTextView!
    private var bottomDivider: NSView!
    private var statusLabel: NSTextField!
    private var altEngineBtn: HoverPillButton!
    private var stopBtn: HoverPillButton!
    private var retryBtn: HoverPillButton!
    private var copyBtn: HoverPillButton!

    private var customActionEnabled = false
    private var customActionTitle = "润色"
    private var toolbarSize: NSSize { NSSize(width: customActionEnabled ? 314 : 248, height: 38) }
    private var cardWidth: CGFloat { customActionEnabled ? 428 : 404 }
    private let cardMinHeight: CGFloat = 176
    private let cardMaxHeight: CGFloat = 420

    init() {
        buildPanel()
    }

    func applyAppearance(_ appearanceMode: AppearanceMode) {
        panel.appearance = appearanceMode.nsAppearance
        visualEffect.appearance = appearanceMode.nsAppearance
        refreshDynamicColors()
        if mode == .result, !rawResultText.isEmpty {
            renderResultText(rawResultText, isError: lastWasError, autoScrollToEnd: false)
        }
    }

    func applyCustomAction(enabled: Bool, title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        customActionEnabled = enabled
        customActionTitle = clean.isEmpty ? "润色" : String(clean.prefix(4))
        barCustomBtn.setTitle(customActionTitle)
        tabCustomBtn.setTitle(customActionTitle)
        layoutToolbarViews()
        if mode == .result {
            layoutResultViews(size: NSSize(width: cardWidth, height: panel.frame.height))
        }
    }

    func refreshDynamicColors() {
        visualEffect.effectiveAppearance.performAsCurrentDrawingAppearance {
            visualEffect.layer?.borderColor = NSColor.labelColor.withAlphaComponent(0.15).cgColor
            toolbarSeparator.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.14).cgColor
            topDivider.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
            bottomDivider.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.10).cgColor
        }
        for btn in [
            barTranslateBtn, barSummarizeBtn, barExplainBtn, barCustomBtn, barSettingsBtn,
            tabTranslateBtn, tabSummarizeBtn, tabExplainBtn, tabCustomBtn, cardSettingsBtn, cardCloseBtn,
            altEngineBtn, stopBtn, retryBtn, copyBtn,
        ] {
            btn?.updateAppearance()
        }
    }

    func containsScreenPoint(_ pt: NSPoint) -> Bool {
        mode != .hidden && panel.isVisible && panel.frame.contains(pt)
    }

    private func buildPanel() {
        let initialRect = NSRect(origin: .zero, size: toolbarSize)
        panel = NonActivatingPanel(
            contentRect: initialRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        panel.animationBehavior = .none

        visualEffect = NSVisualEffectView(frame: initialRect)
        visualEffect.autoresizingMask = [.width, .height]
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 12
        visualEffect.layer?.cornerCurve = .continuous
        visualEffect.layer?.masksToBounds = true
        visualEffect.layer?.borderWidth = 0.5

        buildToolbarView()
        buildResultView()

        visualEffect.addSubview(toolbarContainer)
        visualEffect.addSubview(resultContainer)
        resultContainer.isHidden = true

        panel.contentView = visualEffect
        refreshDynamicColors()
    }

    private func buildToolbarView() {
        toolbarContainer = NSView(frame: NSRect(origin: .zero, size: toolbarSize))

        barTranslateBtn = HoverPillButton(
            frame: NSRect(x: 6, y: 5, width: 64, height: 28),
            title: "翻译",
            symbolName: QuickAction.translate.symbolName,
            tooltip: "翻译选中内容"
        )
        barTranslateBtn.onClick = { [weak self] in self?.onSelectAction?(.translate) }

        barSummarizeBtn = HoverPillButton(
            frame: NSRect(x: 72, y: 5, width: 64, height: 28),
            title: "总结",
            symbolName: QuickAction.summarize.symbolName,
            tooltip: "用 AI 总结要点"
        )
        barSummarizeBtn.onClick = { [weak self] in self?.onSelectAction?(.summarize) }

        barExplainBtn = HoverPillButton(
            frame: NSRect(x: 138, y: 5, width: 64, height: 28),
            title: "解释",
            symbolName: QuickAction.explain.symbolName,
            tooltip: "用 AI 通俗解释"
        )
        barExplainBtn.onClick = { [weak self] in self?.onSelectAction?(.explain) }

        barCustomBtn = HoverPillButton(
            frame: NSRect(x: 204, y: 5, width: 64, height: 28),
            title: customActionTitle,
            symbolName: QuickAction.custom.symbolName,
            tooltip: "执行自定义 AI 提示词动作"
        )
        barCustomBtn.onClick = { [weak self] in self?.onSelectAction?(.custom) }

        toolbarSeparator = NSView(frame: NSRect(x: 206, y: 10, width: 1, height: 18))
        toolbarSeparator.wantsLayer = true

        barSettingsBtn = HoverPillButton(
            frame: NSRect(x: 212, y: 5, width: 30, height: 28),
            title: nil,
            symbolName: "gearshape.fill",
            symbolSize: 13.5,
            tooltip: "QuickBar 设置与历史记录"
        )
        barSettingsBtn.onClick = { [weak self] in self?.onOpenSettings?() }

        toolbarContainer.addSubview(barTranslateBtn)
        toolbarContainer.addSubview(barSummarizeBtn)
        toolbarContainer.addSubview(barExplainBtn)
        toolbarContainer.addSubview(barCustomBtn)
        toolbarContainer.addSubview(toolbarSeparator)
        toolbarContainer.addSubview(barSettingsBtn)
        layoutToolbarViews()
    }

    private func layoutToolbarViews() {
        toolbarContainer.frame = NSRect(origin: .zero, size: toolbarSize)
        barTranslateBtn.frame = NSRect(x: 6, y: 5, width: 64, height: 28)
        barSummarizeBtn.frame = NSRect(x: 72, y: 5, width: 64, height: 28)
        barExplainBtn.frame = NSRect(x: 138, y: 5, width: 64, height: 28)
        if customActionEnabled {
            barCustomBtn.isHidden = false
            barCustomBtn.frame = NSRect(x: 204, y: 5, width: 64, height: 28)
            toolbarSeparator.frame = NSRect(x: 272, y: 10, width: 1, height: 18)
            barSettingsBtn.frame = NSRect(x: 278, y: 5, width: 30, height: 28)
        } else {
            barCustomBtn.isHidden = true
            toolbarSeparator.frame = NSRect(x: 206, y: 10, width: 1, height: 18)
            barSettingsBtn.frame = NSRect(x: 212, y: 5, width: 30, height: 28)
        }
    }

    private func buildResultView() {
        resultContainer = NSView(frame: NSRect(x: 0, y: 0, width: cardWidth, height: 220))
        resultContainer.autoresizingMask = [.width, .height]

        headerView = DraggableHeaderView(frame: .zero)
        tabTranslateBtn = HoverPillButton(frame: .zero, title: "翻译", symbolName: QuickAction.translate.symbolName, fontSize: 12, symbolSize: 11.5)
        tabTranslateBtn.onClick = { [weak self] in self?.onSelectAction?(.translate) }

        tabSummarizeBtn = HoverPillButton(frame: .zero, title: "总结", symbolName: QuickAction.summarize.symbolName, fontSize: 12, symbolSize: 11.5)
        tabSummarizeBtn.onClick = { [weak self] in self?.onSelectAction?(.summarize) }

        tabExplainBtn = HoverPillButton(frame: .zero, title: "解释", symbolName: QuickAction.explain.symbolName, fontSize: 12, symbolSize: 11.5)
        tabExplainBtn.onClick = { [weak self] in self?.onSelectAction?(.explain) }

        tabCustomBtn = HoverPillButton(frame: .zero, title: customActionTitle, symbolName: QuickAction.custom.symbolName, fontSize: 12, symbolSize: 11.5)
        tabCustomBtn.onClick = { [weak self] in self?.onSelectAction?(.custom) }

        cardSettingsBtn = HoverPillButton(frame: .zero, title: nil, symbolName: "gearshape", symbolSize: 13, tooltip: "设置与历史记录")
        cardSettingsBtn.onClick = { [weak self] in self?.onOpenSettings?() }

        cardCloseBtn = HoverPillButton(frame: .zero, title: nil, symbolName: "xmark", symbolSize: 12, tooltip: "关闭 (Esc)")
        cardCloseBtn.onClick = { [weak self] in self?.hide() }

        headerView.addSubview(tabTranslateBtn)
        headerView.addSubview(tabSummarizeBtn)
        headerView.addSubview(tabExplainBtn)
        headerView.addSubview(tabCustomBtn)
        headerView.addSubview(cardSettingsBtn)
        headerView.addSubview(cardCloseBtn)

        topDivider = NSView(frame: .zero)
        topDivider.wantsLayer = true

        scrollView = NSScrollView(frame: .zero)
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        textView = NSTextView(frame: .zero)
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textContainerInset = NSSize(width: 14, height: 10)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        scrollView.documentView = textView

        bottomDivider = NSView(frame: .zero)
        bottomDivider.wantsLayer = true

        statusLabel = NSTextField(labelWithString: "")
        statusLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        altEngineBtn = HoverPillButton(frame: .zero, title: "AI精译", symbolName: "sparkles", fontSize: 11.5, symbolSize: 11, tooltip: "切换翻译引擎")
        altEngineBtn.onClick = { [weak self] in
            guard let self else { return }
            let next: TranslateEnginePref = (self.activeTranslateEngine == .cli) ? .auto : .cli
            self.onSwitchTranslateEngine?(next)
        }

        stopBtn = HoverPillButton(frame: .zero, title: "停止", symbolName: "stop.circle", fontSize: 11.5, symbolSize: 11.5, tooltip: "停止生成")
        stopBtn.onClick = { [weak self] in self?.onStop?() }

        retryBtn = HoverPillButton(frame: .zero, title: nil, symbolName: "arrow.clockwise", symbolSize: 12, tooltip: "重新生成")
        retryBtn.onClick = { [weak self] in self?.onRetry?() }

        copyBtn = HoverPillButton(frame: .zero, title: "复制", symbolName: "doc.on.doc", fontSize: 11.5, symbolSize: 11.5, tooltip: "复制结果到剪贴板")
        copyBtn.onClick = { [weak self] in self?.copyResultToClipboard() }

        resultContainer.addSubview(headerView)
        resultContainer.addSubview(topDivider)
        resultContainer.addSubview(scrollView)
        resultContainer.addSubview(bottomDivider)
        resultContainer.addSubview(statusLabel)
        resultContainer.addSubview(altEngineBtn)
        resultContainer.addSubview(stopBtn)
        resultContainer.addSubview(retryBtn)
        resultContainer.addSubview(copyBtn)
    }

    private func layoutResultViews(size: NSSize) {
        let w = size.width
        let h = size.height
        let headerH: CGFloat = 38
        let footerH: CGFloat = 36

        resultContainer.frame = NSRect(origin: .zero, size: size)
        headerView.frame = NSRect(x: 0, y: h - headerH, width: w, height: headerH)
        tabTranslateBtn.frame = NSRect(x: 10, y: 6, width: 60, height: 26)
        tabSummarizeBtn.frame = NSRect(x: 74, y: 6, width: 60, height: 26)
        tabExplainBtn.frame = NSRect(x: 138, y: 6, width: 60, height: 26)
        if customActionEnabled {
            tabCustomBtn.isHidden = false
            tabCustomBtn.frame = NSRect(x: 202, y: 6, width: 64, height: 26)
        } else {
            tabCustomBtn.isHidden = true
        }
        cardCloseBtn.frame = NSRect(x: w - 34, y: 6, width: 26, height: 26)
        cardSettingsBtn.frame = NSRect(x: w - 64, y: 6, width: 26, height: 26)

        topDivider.frame = NSRect(x: 12, y: h - headerH, width: w - 24, height: 0.5)
        scrollView.frame = NSRect(x: 0, y: footerH, width: w, height: max(40, h - headerH - footerH))
        textView.frame.size.width = w
        bottomDivider.frame = NSRect(x: 12, y: footerH, width: w - 24, height: 0.5)

        copyBtn.frame = NSRect(x: w - 66, y: 5, width: 56, height: 26)
        retryBtn.frame = NSRect(x: w - 96, y: 5, width: 26, height: 26)

        var rightEdge = w - 102
        if isStreaming {
            stopBtn.isHidden = false
            stopBtn.frame = NSRect(x: rightEdge - 56, y: 5, width: 54, height: 26)
            rightEdge -= 60
        } else {
            stopBtn.isHidden = true
        }

        if activeAction == .translate && !isStreaming {
            altEngineBtn.isHidden = false
            let btnW: CGFloat = 68
            altEngineBtn.frame = NSRect(x: rightEdge - btnW, y: 5, width: btnW, height: 26)
            rightEdge -= (btnW + 6)
        } else {
            altEngineBtn.isHidden = true
        }

        statusLabel.frame = NSRect(x: 14, y: 10, width: max(60, rightEdge - 18), height: 16)
    }

    private func targetScreen(for point: NSPoint) -> NSScreen {
        if let s = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) {
            return s
        }
        return NSScreen.main ?? NSScreen.screens.first!
    }

    private func clampedFrame(size: NSSize, near point: NSPoint, preferAbove: Bool) -> NSRect {
        let visible = targetScreen(for: point).visibleFrame
        let margin: CGFloat = 10
        var x = round(point.x - size.width / 2)
        x = max(visible.minX + margin, min(x, visible.maxX - size.width - margin))

        var y: CGFloat
        if preferAbove {
            y = round(point.y + 18)
            if y + size.height > visible.maxY - margin {
                y = round(point.y - size.height - 20)
            }
        } else {
            y = round(point.y - size.height - 16)
            if y < visible.minY + margin {
                y = round(point.y + 18)
            }
        }
        y = max(visible.minY + margin, min(y, visible.maxY - size.height - margin))
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    func showToolbar(near screenPoint: NSPoint) {
        cancelPendingRender()
        stopLoadingTimer()
        anchorPoint = screenPoint
        mode = .toolbar
        isStreaming = false
        onVisibilityChanged?(true)

        visualEffect.layer?.cornerRadius = 12
        layoutToolbarViews()
        refreshDynamicColors()
        toolbarContainer.isHidden = false
        resultContainer.isHidden = true

        let targetFrame = clampedFrame(size: toolbarSize, near: screenPoint, preferAbove: true)
        panel.alphaValue = 0
        panel.setFrame(
            NSRect(x: targetFrame.origin.x, y: targetFrame.origin.y - 5, width: targetFrame.width, height: targetFrame.height),
            display: true
        )
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            panel.animator().setFrame(targetFrame, display: true)
        }
    }

    func showResultLoading(action: QuickAction, translateEngine: TranslateEnginePref, engineLabel: String) {
        cancelPendingRender()
        mode = .result
        activeAction = action
        activeTranslateEngine = translateEngine
        rawResultText = ""
        lastWasError = false
        isStreaming = true
        onVisibilityChanged?(true)

        updateTabHighlight()
        altEngineBtn.setTitle(translateEngine == .cli ? "必应快译" : "AI精译")
        copyBtn.setTitle("复制")
        copyBtn.setSymbol("doc.on.doc", size: 11.5)
        copyBtn.isButtonEnabled = false

        toolbarContainer.isHidden = true
        resultContainer.isHidden = false
        visualEffect.layer?.cornerRadius = 14
        refreshDynamicColors()

        let initialSize = NSSize(width: cardWidth, height: cardMinHeight)
        let targetFrame = clampedFrame(size: initialSize, near: anchorPoint, preferAbove: false)
        layoutResultViews(size: initialSize)
        loadingStatusPrefix = "\(engineLabel) · 正在生成"
        statusLabel.stringValue = "\(loadingStatusPrefix)…"
        renderResultText("正在思考中…", isError: false, autoScrollToEnd: false)

        if !panel.isVisible {
            panel.alphaValue = 0
            panel.setFrame(targetFrame, display: true)
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = 1
            }
        } else {
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
                panel.animator().setFrame(targetFrame, display: true)
            }
        }

        startLoadingTimer()
    }

    func updateStatusLabel(_ text: String) {
        guard mode == .result, isStreaming, rawResultText.isEmpty else { return }
        let trimmed = text.trimmingCharacters(in: CharacterSet(charactersIn: ".…"))
        loadingStatusPrefix = trimmed
        statusLabel.stringValue = "\(trimmed)…"
    }

    private func cancelPendingRender() {
        renderGeneration &+= 1
        pendingRenderWork?.cancel()
        pendingRenderWork = nil
        hasPendingDeltaRender = false
    }

    private func flushDeltaRenderIfNeeded() {
        pendingRenderWork?.cancel()
        pendingRenderWork = nil
        guard hasPendingDeltaRender, mode == .result else { return }
        hasPendingDeltaRender = false
        renderResultText(rawResultText, isError: false, autoScrollToEnd: true)
        adjustCardHeightToFit()
    }

    func appendDelta(_ chunk: String) {
        guard mode == .result else { return }
        stopLoadingTimer()
        let wasEmpty = rawResultText.isEmpty
        rawResultText += chunk
        lastWasError = false
        copyBtn.isButtonEnabled = !rawResultText.isEmpty

        if wasEmpty {
            hasPendingDeltaRender = false
            pendingRenderWork?.cancel()
            pendingRenderWork = nil
            renderResultText(rawResultText, isError: false, autoScrollToEnd: true)
            adjustCardHeightToFit()
            return
        }

        hasPendingDeltaRender = true
        guard pendingRenderWork == nil else { return }
        let gen = renderGeneration
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.renderGeneration == gen else { return }
                self.flushDeltaRenderIfNeeded()
            }
        }
        pendingRenderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.033, execute: work)
    }

    func replaceResult(_ fullText: String) {
        guard mode == .result else { return }
        cancelPendingRender()
        stopLoadingTimer()
        rawResultText = fullText
        lastWasError = false
        copyBtn.isButtonEnabled = !rawResultText.isEmpty
        renderResultText(fullText, isError: false, autoScrollToEnd: false)
        adjustCardHeightToFit()
    }

    func markCompleted(engineLabel: String, elapsed: TimeInterval) {
        guard mode == .result else { return }
        flushDeltaRenderIfNeeded()
        stopLoadingTimer()
        isStreaming = false
        copyBtn.isButtonEnabled = !rawResultText.isEmpty
        let secs = String(format: "%.1fs", elapsed)
        statusLabel.stringValue = "\(secs) · \(engineLabel)"
        layoutResultViews(size: panel.frame.size)
        adjustCardHeightToFit()
    }

    func markError(_ message: String) {
        guard mode == .result else { return }
        cancelPendingRender()
        stopLoadingTimer()
        isStreaming = false
        rawResultText = message
        lastWasError = true
        copyBtn.isButtonEnabled = false
        statusLabel.stringValue = "执行失败"
        renderResultText(message, isError: true, autoScrollToEnd: false)
        layoutResultViews(size: panel.frame.size)
        adjustCardHeightToFit()
    }

    func markStopped() {
        guard mode == .result else { return }
        flushDeltaRenderIfNeeded()
        stopLoadingTimer()
        isStreaming = false
        copyBtn.isButtonEnabled = !rawResultText.isEmpty
        statusLabel.stringValue = "已停止生成"
        layoutResultViews(size: panel.frame.size)
    }

    func hide() {
        guard mode != .hidden else { return }
        cancelPendingRender()
        stopLoadingTimer()
        mode = .hidden
        isStreaming = false
        onVisibilityChanged?(false)
        onDismissed?()
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                if self.mode == .hidden {
                    self.panel.orderOut(nil)
                }
            }
        })
    }

    private func updateTabHighlight() {
        tabTranslateBtn.isSelectedState = (activeAction == .translate)
        tabSummarizeBtn.isSelectedState = (activeAction == .summarize)
        tabExplainBtn.isSelectedState = (activeAction == .explain)
        tabCustomBtn.isSelectedState = (activeAction == .custom)
    }

    private func renderResultText(_ text: String, isError: Bool, autoScrollToEnd: Bool) {
        visualEffect.effectiveAppearance.performAsCurrentDrawingAppearance {
            textView.textStorage?.setAttributedString(MarkdownFormatter.render(text, isError: isError))
        }
        if autoScrollToEnd {
            textView.scrollToEndOfDocument(nil)
        }
    }

    private func adjustCardHeightToFit() {
        guard mode == .result, let lm = textView.layoutManager, let tc = textView.textContainer else { return }
        lm.ensureLayout(for: tc)
        let used = lm.usedRect(for: tc).height + 24
        let desiredH = max(cardMinHeight, min(cardMaxHeight, ceil(used + 38 + 36)))
        let current = panel.frame
        guard abs(desiredH - current.height) > 8 else { return }

        let visible = targetScreen(for: current.origin).visibleFrame
        let topY = current.maxY
        var newY = topY - desiredH
        if newY < visible.minY + 10 {
            newY = visible.minY + 10
        }
        let newFrame = NSRect(x: current.origin.x, y: newY, width: cardWidth, height: desiredH)
        panel.setFrame(newFrame, display: true)
        layoutResultViews(size: newFrame.size)
    }

    private func copyResultToClipboard() {
        guard !rawResultText.isEmpty, !lastWasError else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(rawResultText, forType: .string)

        copyResetWork?.cancel()
        copyBtn.setTitle("已复制")
        copyBtn.setSymbol("checkmark", size: 11.5)
        let work = DispatchWorkItem { [weak self] in
            self?.copyBtn.setTitle("复制")
            self?.copyBtn.setSymbol("doc.on.doc", size: 11.5)
        }
        copyResetWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3, execute: work)
    }

    private func startLoadingTimer() {
        stopLoadingTimer()
        loadingStep = 0
        loadingTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isStreaming, self.rawResultText.isEmpty else { return }
                self.loadingStep = (self.loadingStep + 1) % 4
                let dots = String(repeating: ".", count: self.loadingStep)
                self.statusLabel.stringValue = "\(self.loadingStatusPrefix)\(dots)"
            }
        }
    }

    private func stopLoadingTimer() {
        loadingTimer?.invalidate()
        loadingTimer = nil
    }
}
