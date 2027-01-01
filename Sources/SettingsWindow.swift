import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var onConfigChanged: ((QuickBarConfig) -> Void)?
    var onPreviewToolbar: (() -> Void)?
    var onRecycleCLI: (() -> Void)?
    var onQuitApp: (() -> Void)?

    private var window: NSWindow?
    private var config: QuickBarConfig
    private var selectedTabIndex: Int = 0

    // 顶部分段与三页容器
    private var tabSegment: NSSegmentedControl!
    private var generalPage: NSView!
    private var enginePage: NSView!
    private var historyPage: NSView!
    private var footerStatusLabel: NSTextField!

    // 页 1：常规与外观
    private var permCard: NSView!
    private var axStatusLabel: NSTextField!
    private var autoPopupCheck: NSButton!
    private var fallbackCheck: NSButton!
    private var hotkeyCheck: NSButton!
    private var hotkeyPresetPop: NSPopUpButton!
    private var menuBarIconCheck: NSButton!
    private var launchAtLoginCheck: NSButton!
    private var appearanceSegment: NSSegmentedControl!
    private var enableHistoryCheck: NSButton!
    private var maxHistoryPop: NSPopUpButton!

    // 页 2：引擎与提示词
    private var translateEnginePop: NSPopUpButton!
    private var aiProviderPop: NSPopUpButton!
    private var doubaoGroupView: NSView!
    private var openaiGroupView: NSView!
    private var modelPop: NSPopUpButton!
    private var effortPop: NSPopUpButton!
    private var recyclePop: NSPopUpButton!
    private var openaiPresetPop: NSPopUpButton!
    private var openaiBaseURLField: NSTextField!
    private var openaiAPIKeyField: NSSecureTextField!
    private var openaiModelField: NSTextField!
    private var testConnBtn: NSButton!
    private var summarizeTextView: NSTextView!
    private var explainTextView: NSTextView!
    private var enableCustomActionCheck: NSButton!
    private var customActionTitleField: NSTextField!
    private var customActionPromptView: NSTextView!
    private var excludedAppsField: NSTextField!

    // 页 3：历史记录
    private var historySearchField: NSSearchField!
    private var historyFilterPop: NSPopUpButton!
    private var historyCountLabel: NSTextField!
    private var historyTable: NSTableView!
    private var detailMetaLabel: NSTextField!
    private var detailSourceTextView: NSTextView!
    private var detailResultTextView: NSTextView!
    private var copySourceBtn: NSButton!
    private var copyResultBtn: NSButton!
    private var deleteItemBtn: NSButton!
    private var displayedHistory: [HistoryItem] = []

    private let recycleChoices: [(Int, String)] = [
        (0, "不自动回收（保持热启动更快）"),
        (5, "闲置 5 分钟自动回收 CLI 内存"),
        (10, "闲置 10 分钟自动回收（推荐）"),
        (30, "闲置 30 分钟自动回收"),
    ]
    private let effortChoices: [(String, String)] = [
        ("low", "低（最快·推荐）"),
        ("medium", "中（均衡）"),
        ("high", "高（更深入，略慢）"),
    ]
    private let historyLimitChoices: [(Int, String)] = [
        (50, "最多保留 50 条"),
        (200, "最多保留 200 条（推荐）"),
        (500, "最多保留 500 条"),
        (0, "不限制条数"),
    ]

    init(config: QuickBarConfig) {
        self.config = config
        super.init()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleHistoryChanged),
            name: HistoryStore.didChangeNotification,
            object: nil
        )
    }

    func show(config: QuickBarConfig, initialTab: Int? = nil) {
        self.config = config
        if window == nil {
            buildWindow()
        }
        if let tab = initialTab {
            selectedTabIndex = tab
        }
        syncUI()
        switchTab(to: selectedTabIndex)
        window?.appearance = config.appearance.nsAppearance
        NSApp.activate(ignoringOtherApps: true)
        window?.center()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        applyAndSave(showHint: false)
    }

    @objc private func handleHistoryChanged() {
        guard window != nil else { return }
        reloadHistoryList(preserveSelection: true)
    }

    private func buildWindow() {
        let w: CGFloat = 640
        let h: CGFloat = 656
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: w, height: h),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "QuickBar 划词工具栏"
        win.isReleasedWhenClosed = false
        win.delegate = self

        let content = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        win.contentView = content

        // 1. 顶部标签切换栏（y = 506 .. 544）
        tabSegment = NSSegmentedControl(
            labels: ["常规与外观", "引擎与提示词", "历史记录"],
            trackingMode: .selectOne,
            target: self,
            action: #selector(handleTabChanged)
        )
        tabSegment.segmentStyle = .rounded
        let segW: CGFloat = 340
        tabSegment.frame = NSRect(x: round((w - segW) / 2), y: h - 44, width: segW, height: 28)
        content.addSubview(tabSegment)

        let topLine = NSBox(frame: NSRect(x: 0, y: h - 56, width: w, height: 1))
        topLine.boxType = .separator
        content.addSubview(topLine)

        // 2. 中间独立内容区（y = 56 .. 498，高度 442，与上下彻底隔离）
        let pageRect = NSRect(x: 0, y: 56, width: w, height: h - 114)
        generalPage = buildGeneralPage(rect: pageRect)
        enginePage = buildEnginePage(rect: pageRect)
        historyPage = buildHistoryPage(rect: pageRect)

        content.addSubview(generalPage)
        content.addSubview(enginePage)
        content.addSubview(historyPage)

        // 3. 底部固定操作栏（y = 0 .. 55）
        let bottomLine = NSBox(frame: NSRect(x: 0, y: 55, width: w, height: 1))
        bottomLine.boxType = .separator
        content.addSubview(bottomLine)

        footerStatusLabel = NSTextField(labelWithString: "配置保存在 ~/.config/quickbar/config.json")
        footerStatusLabel.font = NSFont.systemFont(ofSize: 11.5)
        footerStatusLabel.textColor = .secondaryLabelColor
        footerStatusLabel.lineBreakMode = .byTruncatingTail
        footerStatusLabel.frame = NSRect(x: 20, y: 19, width: 250, height: 16)
        content.addSubview(footerStatusLabel)

        let saveBtn = NSButton(title: "保存修改", target: self, action: #selector(handleManualSave))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.frame = NSRect(x: w - 98, y: 13, width: 78, height: 28)
        content.addSubview(saveBtn)

        let quitBtn = NSButton(title: "退出程序", target: self, action: #selector(handleQuit))
        quitBtn.bezelStyle = .rounded
        quitBtn.frame = NSRect(x: w - 182, y: 13, width: 78, height: 28)
        content.addSubview(quitBtn)

        let resetBtn = NSButton(title: "恢复默认", target: self, action: #selector(handleResetDefaults))
        resetBtn.bezelStyle = .rounded
        resetBtn.frame = NSRect(x: w - 266, y: 13, width: 78, height: 28)
        content.addSubview(resetBtn)

        let previewBtn = NSButton(title: "预览工具条", target: self, action: #selector(handlePreview))
        previewBtn.bezelStyle = .rounded
        previewBtn.frame = NSRect(x: w - 360, y: 13, width: 88, height: 28)
        content.addSubview(previewBtn)

        self.window = win
    }

    // MARK: - 页 1：常规与外观
    private func buildGeneralPage(rect: NSRect) -> NSView {
        let view = NSView(frame: rect)
        let w = rect.width
        let h = rect.height

        // 辅助功能权限卡片
        permCard = NSView(frame: NSRect(x: 22, y: h - 54, width: w - 44, height: 40))
        permCard.wantsLayer = true
        permCard.layer?.cornerRadius = 9
        permCard.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor

        axStatusLabel = NSTextField(labelWithString: "")
        axStatusLabel.font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
        axStatusLabel.frame = NSRect(x: 14, y: 11, width: 340, height: 18)
        permCard.addSubview(axStatusLabel)

        let openPermBtn = NSButton(title: "去系统设置授权", target: self, action: #selector(handleOpenAX))
        openPermBtn.bezelStyle = .rounded
        openPermBtn.controlSize = .small
        openPermBtn.frame = NSRect(x: permCard.frame.width - 182, y: 8, width: 110, height: 24)
        permCard.addSubview(openPermBtn)

        let refreshPermBtn = NSButton(title: "刷新", target: self, action: #selector(handleRefreshAX))
        refreshPermBtn.bezelStyle = .rounded
        refreshPermBtn.controlSize = .small
        refreshPermBtn.frame = NSRect(x: permCard.frame.width - 66, y: 8, width: 54, height: 24)
        permCard.addSubview(refreshPermBtn)

        view.addSubview(permCard)

        var y = h - 78
        view.addSubview(makeSectionLabel("触发与启动", frame: NSRect(x: 24, y: y, width: w - 48, height: 18)))
        y -= 25

        autoPopupCheck = NSButton(checkboxWithTitle: "划选文字松手后自动浮出小工具条", target: self, action: #selector(handleControlChanged))
        autoPopupCheck.frame = NSRect(x: 26, y: y, width: w - 52, height: 20)
        view.addSubview(autoPopupCheck)
        y -= 24

        fallbackCheck = NSButton(checkboxWithTitle: "兼容浏览器 / Zotero PDF 兜底取词（自动无损还原剪贴板）", target: self, action: #selector(handleControlChanged))
        fallbackCheck.frame = NSRect(x: 26, y: y, width: w - 52, height: 20)
        view.addSubview(fallbackCheck)
        y -= 24

        hotkeyCheck = NSButton(checkboxWithTitle: "启用全局快捷键呼出工具条：", target: self, action: #selector(handleControlChanged))
        hotkeyCheck.frame = NSRect(x: 26, y: y, width: 205, height: 20)
        view.addSubview(hotkeyCheck)

        hotkeyPresetPop = NSPopUpButton(frame: NSRect(x: 236, y: y - 2, width: 210, height: 24), pullsDown: false)
        for preset in HotkeyPreset.allCases {
            hotkeyPresetPop.addItem(withTitle: preset.displayName)
        }
        hotkeyPresetPop.target = self
        hotkeyPresetPop.action = #selector(handleControlChanged)
        view.addSubview(hotkeyPresetPop)
        y -= 26

        menuBarIconCheck = NSButton(checkboxWithTitle: "在顶部菜单栏显示快捷图标（方便随时进设置或暂停划词）", target: self, action: #selector(handleControlChanged))
        menuBarIconCheck.frame = NSRect(x: 26, y: y, width: w - 52, height: 20)
        view.addSubview(menuBarIconCheck)
        y -= 24

        launchAtLoginCheck = NSButton(checkboxWithTitle: "随 macOS 登录自动启动", target: self, action: #selector(handleLaunchAtLoginToggle))
        launchAtLoginCheck.frame = NSRect(x: 26, y: y, width: w - 52, height: 20)
        view.addSubview(launchAtLoginCheck)
        y -= 18

        let sep1 = NSBox(frame: NSRect(x: 24, y: y, width: w - 48, height: 1))
        sep1.boxType = .separator
        view.addSubview(sep1)
        y -= 24

        view.addSubview(makeSectionLabel("外观主题", frame: NSRect(x: 24, y: y, width: w - 48, height: 18)))
        y -= 32

        let themeLbl = NSTextField(labelWithString: "深浅色模式：")
        themeLbl.font = NSFont.systemFont(ofSize: 12.5)
        themeLbl.alignment = .right
        themeLbl.frame = NSRect(x: 24, y: y + 4, width: 112, height: 18)
        view.addSubview(themeLbl)

        appearanceSegment = NSSegmentedControl(
            labels: AppearanceMode.allCases.map(\.displayName),
            trackingMode: .selectOne,
            target: self,
            action: #selector(handleAppearanceChanged)
        )
        appearanceSegment.segmentStyle = .rounded
        appearanceSegment.frame = NSRect(x: 144, y: y, width: 290, height: 26)
        view.addSubview(appearanceSegment)
        y -= 20

        let themeHint = NSTextField(labelWithString: "悬浮工具条、展开结果卡片与设置窗口会同步切换深浅色。")
        themeHint.font = NSFont.systemFont(ofSize: 11.5)
        themeHint.textColor = .secondaryLabelColor
        themeHint.frame = NSRect(x: 144, y: y, width: w - 168, height: 16)
        view.addSubview(themeHint)
        y -= 18

        let sep2 = NSBox(frame: NSRect(x: 24, y: y, width: w - 48, height: 1))
        sep2.boxType = .separator
        view.addSubview(sep2)
        y -= 24

        view.addSubview(makeSectionLabel("历史记录", frame: NSRect(x: 24, y: y, width: w - 48, height: 18)))
        y -= 25

        enableHistoryCheck = NSButton(checkboxWithTitle: "自动记录每次翻译、总结、解释结果（可在「历史记录」页搜索和管理）", target: self, action: #selector(handleControlChanged))
        enableHistoryCheck.frame = NSRect(x: 26, y: y, width: w - 52, height: 20)
        view.addSubview(enableHistoryCheck)
        y -= 30

        let limitLbl = NSTextField(labelWithString: "保留上限：")
        limitLbl.font = NSFont.systemFont(ofSize: 12.5)
        limitLbl.alignment = .right
        limitLbl.frame = NSRect(x: 24, y: y + 3, width: 112, height: 18)
        view.addSubview(limitLbl)

        maxHistoryPop = NSPopUpButton(frame: NSRect(x: 144, y: y, width: 230, height: 24), pullsDown: false)
        for (_, label) in historyLimitChoices {
            maxHistoryPop.addItem(withTitle: label)
        }
        maxHistoryPop.target = self
        maxHistoryPop.action = #selector(handleControlChanged)
        view.addSubview(maxHistoryPop)

        return view
    }

    // MARK: - 页 2：引擎与提示词
    private func buildEnginePage(rect: NSRect) -> NSView {
        let view = NSView(frame: rect)
        let w = rect.width
        let h = rect.height

        var y = h - 38

        func addPopRow(_ title: String, pop: NSPopUpButton, in parent: NSView, at rowY: CGFloat, width: CGFloat? = nil, action: Selector = #selector(handleControlChanged)) {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: 12.5)
            lbl.alignment = .right
            lbl.frame = NSRect(x: 20, y: rowY + 3, width: 118, height: 18)
            parent.addSubview(lbl)
            pop.frame = NSRect(x: 146, y: rowY, width: width ?? (w - 170), height: 24)
            pop.target = self
            pop.action = action
            parent.addSubview(pop)
        }

        translateEnginePop = NSPopUpButton(frame: .zero, pullsDown: false)
        translateEnginePop.autoenablesItems = false
        let hasAppleOffline = ActionRunner.hasAppleOfflineTranslator
        for pref in TranslateEnginePref.allCases {
            let title = (pref == .apple && !hasAppleOffline)
                ? "\(pref.displayName)（未检测到离线组件）"
                : pref.displayName
            translateEnginePop.addItem(withTitle: title)
            if pref == .apple && !hasAppleOffline {
                translateEnginePop.lastItem?.isEnabled = false
            }
        }
        addPopRow("翻译默认引擎：", pop: translateEnginePop, in: view, at: y)
        y -= 34

        aiProviderPop = NSPopUpButton(frame: .zero, pullsDown: false)
        for p in AIProvider.allCases {
            aiProviderPop.addItem(withTitle: p.displayName)
        }
        addPopRow("AI 引擎来源：", pop: aiProviderPop, in: view, at: y, action: #selector(handleAIProviderChanged))

        // 动态引擎配置区（y = h - 208 .. h - 80，高度 128）
        let providerRect = NSRect(x: 0, y: h - 208, width: w, height: 128)
        doubaoGroupView = NSView(frame: providerRect)
        openaiGroupView = NSView(frame: providerRect)

        // 豆包 CLI 控件组
        modelPop = NSPopUpButton(frame: .zero, pullsDown: false)
        for m in availableDoubaoModels {
            modelPop.addItem(withTitle: m.label)
        }
        addPopRow("总结/解释模型：", pop: modelPop, in: doubaoGroupView, at: 98)

        effortPop = NSPopUpButton(frame: .zero, pullsDown: false)
        for (_, label) in effortChoices {
            effortPop.addItem(withTitle: label)
        }
        addPopRow("AI 思考强度：", pop: effortPop, in: doubaoGroupView, at: 64)

        recyclePop = NSPopUpButton(frame: .zero, pullsDown: false)
        for (_, label) in recycleChoices {
            recyclePop.addItem(withTitle: label)
        }
        addPopRow("CLI 内存回收：", pop: recyclePop, in: doubaoGroupView, at: 30, width: w - 278)

        let recycleNowBtn = NSButton(title: "立即回收", target: self, action: #selector(handleRecycleNow))
        recycleNowBtn.bezelStyle = .rounded
        recycleNowBtn.frame = NSRect(x: w - 122, y: 29, width: 98, height: 26)
        doubaoGroupView.addSubview(recycleNowBtn)

        let doubaoHint = NSTextField(labelWithString: "使用本机已登录的 doubao CLI 流式输出，免配 API Key。")
        doubaoHint.font = NSFont.systemFont(ofSize: 11.5)
        doubaoHint.textColor = .secondaryLabelColor
        doubaoHint.frame = NSRect(x: 146, y: 4, width: w - 170, height: 16)
        doubaoGroupView.addSubview(doubaoHint)

        // OpenAI 兼容 API 控件组
        openaiPresetPop = NSPopUpButton(frame: .zero, pullsDown: false)
        for preset in availableOpenAIPresets {
            openaiPresetPop.addItem(withTitle: preset.name)
        }
        addPopRow("快捷预设：", pop: openaiPresetPop, in: openaiGroupView, at: 98, action: #selector(handleOpenAIPresetChanged))

        func addFieldRow(_ title: String, field: NSTextField, placeholder: String, at rowY: CGFloat) {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: 12.5)
            lbl.alignment = .right
            lbl.frame = NSRect(x: 20, y: rowY + 3, width: 118, height: 18)
            openaiGroupView.addSubview(lbl)
            field.frame = NSRect(x: 146, y: rowY, width: w - 170, height: 24)
            field.font = NSFont.systemFont(ofSize: 12.5)
            field.placeholderString = placeholder
            field.target = self
            field.action = #selector(handleManualSave)
            openaiGroupView.addSubview(field)
        }

        openaiBaseURLField = NSTextField(frame: .zero)
        addFieldRow("Base URL：", field: openaiBaseURLField, placeholder: "https://api.deepseek.com/v1", at: 66)

        openaiAPIKeyField = NSSecureTextField(frame: .zero)
        addFieldRow("API Key：", field: openaiAPIKeyField, placeholder: "sk-...（本机 Ollama 等无鉴权接口可留空）", at: 34)

        openaiModelField = NSTextField(frame: .zero)
        let modelLbl = NSTextField(labelWithString: "模型名称：")
        modelLbl.font = NSFont.systemFont(ofSize: 12.5)
        modelLbl.alignment = .right
        modelLbl.frame = NSRect(x: 20, y: 5, width: 118, height: 18)
        openaiGroupView.addSubview(modelLbl)
        openaiModelField.frame = NSRect(x: 146, y: 2, width: w - 278, height: 24)
        openaiModelField.font = NSFont.systemFont(ofSize: 12.5)
        openaiModelField.placeholderString = "deepseek-chat / gpt-4o-mini / qwen2.5:7b"
        openaiModelField.target = self
        openaiModelField.action = #selector(handleManualSave)
        openaiGroupView.addSubview(openaiModelField)

        testConnBtn = NSButton(title: "测试连接", target: self, action: #selector(handleTestOpenAIConnection))
        testConnBtn.bezelStyle = .rounded
        testConnBtn.frame = NSRect(x: w - 122, y: 1, width: 98, height: 26)
        openaiGroupView.addSubview(testConnBtn)

        view.addSubview(doubaoGroupView)
        view.addSubview(openaiGroupView)

        let sep = NSBox(frame: NSRect(x: 24, y: h - 216, width: w - 48, height: 1))
        sep.boxType = .separator
        view.addSubview(sep)
        y = h - 238

        func addMultiLineEditor(_ title: String, height: CGFloat) -> NSTextView {
            let lbl = NSTextField(labelWithString: title)
            lbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
            lbl.textColor = .secondaryLabelColor
            lbl.frame = NSRect(x: 24, y: y, width: w - 48, height: 16)
            view.addSubview(lbl)
            y -= (height + 6)

            let scroll = NSScrollView(frame: NSRect(x: 24, y: y, width: w - 48, height: height))
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.borderType = .bezelBorder

            let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: w - 52, height: height))
            tv.font = NSFont.systemFont(ofSize: 12.5)
            tv.isRichText = false
            tv.isAutomaticQuoteSubstitutionEnabled = false
            tv.textContainerInset = NSSize(width: 6, height: 5)
            tv.isVerticallyResizable = true
            tv.isHorizontallyResizable = false
            tv.autoresizingMask = [.width]
            tv.textContainer?.widthTracksTextView = true
            scroll.documentView = tv
            view.addSubview(scroll)
            y -= 24
            return tv
        }

        summarizeTextView = addMultiLineEditor("「总结」提示词：", height: 46)
        explainTextView = addMultiLineEditor("「解释」提示词：", height: 46)

        enableCustomActionCheck = NSButton(checkboxWithTitle: "启用第 4 个自定义动作按钮", target: self, action: #selector(handleControlChanged))
        enableCustomActionCheck.frame = NSRect(x: 24, y: y, width: 215, height: 18)
        view.addSubview(enableCustomActionCheck)

        let customNameLbl = NSTextField(labelWithString: "按钮名称：")
        customNameLbl.font = NSFont.systemFont(ofSize: 12)
        customNameLbl.textColor = .secondaryLabelColor
        customNameLbl.alignment = .right
        customNameLbl.frame = NSRect(x: 250, y: y + 1, width: 68, height: 16)
        view.addSubview(customNameLbl)

        customActionTitleField = NSTextField(frame: NSRect(x: 322, y: y - 2, width: 100, height: 22))
        customActionTitleField.font = NSFont.systemFont(ofSize: 12.5)
        customActionTitleField.placeholderString = "润色（≤4字）"
        customActionTitleField.target = self
        customActionTitleField.action = #selector(handleManualSave)
        view.addSubview(customActionTitleField)
        y -= 54

        let customScroll = NSScrollView(frame: NSRect(x: 24, y: y, width: w - 48, height: 46))
        customScroll.hasVerticalScroller = true
        customScroll.autohidesScrollers = true
        customScroll.borderType = .bezelBorder
        customActionPromptView = NSTextView(frame: NSRect(x: 0, y: 0, width: w - 52, height: 46))
        customActionPromptView.font = NSFont.systemFont(ofSize: 12.5)
        customActionPromptView.isRichText = false
        customActionPromptView.isAutomaticQuoteSubstitutionEnabled = false
        customActionPromptView.textContainerInset = NSSize(width: 6, height: 5)
        customActionPromptView.isVerticallyResizable = true
        customActionPromptView.isHorizontallyResizable = false
        customActionPromptView.autoresizingMask = [.width]
        customActionPromptView.textContainer?.widthTracksTextView = true
        customScroll.documentView = customActionPromptView
        view.addSubview(customScroll)
        y -= 24

        let exLbl = NSTextField(labelWithString: "不自动弹出的应用（英文逗号分隔，可填应用名或 Bundle ID）：")
        exLbl.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        exLbl.textColor = .secondaryLabelColor
        exLbl.frame = NSRect(x: 24, y: y, width: w - 48, height: 16)
        view.addSubview(exLbl)
        y -= 30

        excludedAppsField = NSTextField(frame: NSRect(x: 24, y: y, width: w - 48, height: 24))
        excludedAppsField.font = NSFont.systemFont(ofSize: 12.5)
        excludedAppsField.placeholderString = "例如：com.apple.finder, Terminal, 剪映专业版"
        excludedAppsField.target = self
        excludedAppsField.action = #selector(handleManualSave)
        view.addSubview(excludedAppsField)

        return view
    }

    // MARK: - 页 3：历史记录管理
    private func buildHistoryPage(rect: NSRect) -> NSView {
        let view = NSView(frame: rect)
        let w = rect.width
        let h = rect.height

        // 顶部搜索与筛选栏
        let topBarY = h - 38
        historySearchField = NSSearchField(frame: NSRect(x: 20, y: topBarY, width: 220, height: 24))
        historySearchField.placeholderString = "搜索原文、结果或引擎…"
        historySearchField.delegate = self
        historySearchField.target = self
        historySearchField.action = #selector(handleHistoryFilterChanged)
        view.addSubview(historySearchField)

        historyFilterPop = NSPopUpButton(frame: NSRect(x: 248, y: topBarY, width: 96, height: 24), pullsDown: false)
        historyFilterPop.addItems(withTitles: ["全部", "翻译", "总结", "解释", "自定义"])
        historyFilterPop.target = self
        historyFilterPop.action = #selector(handleHistoryFilterChanged)
        view.addSubview(historyFilterPop)

        historyCountLabel = NSTextField(labelWithString: "0 条")
        historyCountLabel.font = NSFont.systemFont(ofSize: 11.5)
        historyCountLabel.textColor = .secondaryLabelColor
        historyCountLabel.frame = NSRect(x: 352, y: topBarY + 4, width: 96, height: 16)
        view.addSubview(historyCountLabel)

        let exportBtn = NSButton(title: "导出 MD", target: self, action: #selector(handleExportHistory))
        exportBtn.bezelStyle = .rounded
        exportBtn.controlSize = .small
        exportBtn.frame = NSRect(x: w - 166, y: topBarY, width: 74, height: 24)
        view.addSubview(exportBtn)

        let clearBtn = NSButton(title: "清空全部", target: self, action: #selector(handleClearHistory))
        clearBtn.bezelStyle = .rounded
        clearBtn.controlSize = .small
        clearBtn.frame = NSRect(x: w - 86, y: topBarY, width: 68, height: 24)
        view.addSubview(clearBtn)

        // 左侧列表
        let bodyY: CGFloat = 14
        let bodyH = topBarY - bodyY - 12
        let leftW: CGFloat = 242

        let tableScroll = NSScrollView(frame: NSRect(x: 20, y: bodyY, width: leftW, height: bodyH))
        tableScroll.hasVerticalScroller = true
        tableScroll.autohidesScrollers = true
        tableScroll.borderType = .bezelBorder

        historyTable = NSTableView(frame: tableScroll.bounds)
        historyTable.headerView = nil
        historyTable.rowHeight = 52
        historyTable.usesAlternatingRowBackgroundColors = false
        historyTable.selectionHighlightStyle = .regular
        let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("HistoryCol"))
        col.width = leftW - 4
        historyTable.addTableColumn(col)
        historyTable.dataSource = self
        historyTable.delegate = self
        tableScroll.documentView = historyTable
        view.addSubview(tableScroll)

        // 右侧详情面板
        let rightX = 20 + leftW + 12
        let rightW = w - rightX - 20

        detailMetaLabel = NSTextField(labelWithString: "选择左侧一条记录查看详情")
        detailMetaLabel.font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        detailMetaLabel.textColor = .secondaryLabelColor
        detailMetaLabel.lineBreakMode = .byTruncatingTail
        detailMetaLabel.frame = NSRect(x: rightX, y: bodyY + bodyH - 18, width: rightW, height: 16)
        view.addSubview(detailMetaLabel)

        let srcLbl = NSTextField(labelWithString: "原文")
        srcLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        srcLbl.textColor = .secondaryLabelColor
        srcLbl.frame = NSRect(x: rightX, y: bodyY + bodyH - 40, width: rightW, height: 16)
        view.addSubview(srcLbl)

        let srcH: CGFloat = 94
        let srcY = bodyY + bodyH - 44 - srcH
        let srcScroll = NSScrollView(frame: NSRect(x: rightX, y: srcY, width: rightW, height: srcH))
        srcScroll.hasVerticalScroller = true
        srcScroll.autohidesScrollers = true
        srcScroll.borderType = .bezelBorder

        detailSourceTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: rightW - 4, height: srcH))
        detailSourceTextView.isEditable = false
        detailSourceTextView.isSelectable = true
        detailSourceTextView.font = NSFont.systemFont(ofSize: 12.5)
        detailSourceTextView.textContainerInset = NSSize(width: 6, height: 5)
        detailSourceTextView.isVerticallyResizable = true
        detailSourceTextView.isHorizontallyResizable = false
        detailSourceTextView.autoresizingMask = [.width]
        detailSourceTextView.textContainer?.widthTracksTextView = true
        srcScroll.documentView = detailSourceTextView
        view.addSubview(srcScroll)

        let resLbl = NSTextField(labelWithString: "结果")
        resLbl.font = NSFont.systemFont(ofSize: 11.5, weight: .semibold)
        resLbl.textColor = .secondaryLabelColor
        resLbl.frame = NSRect(x: rightX, y: srcY - 22, width: rightW, height: 16)
        view.addSubview(resLbl)

        let actionBarH: CGFloat = 30
        let resY = bodyY + actionBarH + 8
        let resH = max(80, (srcY - 26) - resY)
        let resScroll = NSScrollView(frame: NSRect(x: rightX, y: resY, width: rightW, height: resH))
        resScroll.hasVerticalScroller = true
        resScroll.autohidesScrollers = true
        resScroll.borderType = .bezelBorder

        detailResultTextView = NSTextView(frame: NSRect(x: 0, y: 0, width: rightW - 4, height: resH))
        detailResultTextView.isEditable = false
        detailResultTextView.isSelectable = true
        detailResultTextView.font = NSFont.systemFont(ofSize: 12.5)
        detailResultTextView.textContainerInset = NSSize(width: 6, height: 5)
        detailResultTextView.isVerticallyResizable = true
        detailResultTextView.isHorizontallyResizable = false
        detailResultTextView.autoresizingMask = [.width]
        detailResultTextView.textContainer?.widthTracksTextView = true
        resScroll.documentView = detailResultTextView
        view.addSubview(resScroll)

        copySourceBtn = NSButton(title: "复制原文", target: self, action: #selector(handleCopyHistorySource))
        copySourceBtn.bezelStyle = .rounded
        copySourceBtn.controlSize = .small
        copySourceBtn.frame = NSRect(x: rightX, y: bodyY + 2, width: 78, height: 24)
        view.addSubview(copySourceBtn)

        copyResultBtn = NSButton(title: "复制结果", target: self, action: #selector(handleCopyHistoryResult))
        copyResultBtn.bezelStyle = .rounded
        copyResultBtn.controlSize = .small
        copyResultBtn.frame = NSRect(x: rightX + 84, y: bodyY + 2, width: 78, height: 24)
        view.addSubview(copyResultBtn)

        deleteItemBtn = NSButton(title: "删除此条", target: self, action: #selector(handleDeleteHistoryItem))
        deleteItemBtn.bezelStyle = .rounded
        deleteItemBtn.controlSize = .small
        deleteItemBtn.frame = NSRect(x: rightX + rightW - 78, y: bodyY + 2, width: 78, height: 24)
        view.addSubview(deleteItemBtn)

        return view
    }

    private func makeSectionLabel(_ text: String, frame: NSRect) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        lbl.textColor = .labelColor
        lbl.frame = frame
        return lbl
    }

    // MARK: - 同步 UI 与切页
    private func switchTab(to index: Int) {
        selectedTabIndex = max(0, min(2, index))
        tabSegment.selectedSegment = selectedTabIndex
        generalPage.isHidden = (selectedTabIndex != 0)
        enginePage.isHidden = (selectedTabIndex != 1)
        historyPage.isHidden = (selectedTabIndex != 2)
        if selectedTabIndex == 2 {
            reloadHistoryList(preserveSelection: true)
        }
    }

    private func syncUI() {
        refreshPermissionStatus()
        autoPopupCheck.state = config.autoPopupOnSelection ? .on : .off
        fallbackCheck.state = config.clipboardFallback ? .on : .off
        hotkeyCheck.state = config.enableHotkey ? .on : .off
        if let hkIdx = HotkeyPreset.allCases.firstIndex(of: config.hotkeyPreset) {
            hotkeyPresetPop.selectItem(at: hkIdx)
        } else {
            hotkeyPresetPop.selectItem(at: 0)
        }
        hotkeyPresetPop.isEnabled = config.enableHotkey
        menuBarIconCheck.state = config.showMenuBarIcon ? .on : .off
        launchAtLoginCheck.state = LaunchAgentManager.isEnabled() ? .on : .off

        if let aIdx = AppearanceMode.allCases.firstIndex(of: config.appearance) {
            appearanceSegment.selectedSegment = aIdx
        } else {
            appearanceSegment.selectedSegment = 0
        }

        enableHistoryCheck.state = config.enableHistory ? .on : .off
        if let hIdx = historyLimitChoices.firstIndex(where: { $0.0 == config.maxHistoryCount }) {
            maxHistoryPop.selectItem(at: hIdx)
        } else {
            maxHistoryPop.selectItem(at: 1)
        }

        if let idx = TranslateEnginePref.allCases.firstIndex(of: config.translateEngine) {
            translateEnginePop.selectItem(at: idx)
        }
        if let pIdx = AIProvider.allCases.firstIndex(of: config.aiProvider) {
            aiProviderPop.selectItem(at: pIdx)
        } else {
            aiProviderPop.selectItem(at: 0)
        }
        if let mIdx = availableDoubaoModels.firstIndex(where: { $0.id == config.doubaoModel }) {
            modelPop.selectItem(at: mIdx)
        } else {
            modelPop.selectItem(at: 0)
        }
        if let eIdx = effortChoices.firstIndex(where: { $0.0 == config.doubaoEffort }) {
            effortPop.selectItem(at: eIdx)
        } else {
            effortPop.selectItem(at: 0)
        }
        if let rIdx = recycleChoices.firstIndex(where: { $0.0 == config.cliIdleRecycleMinutes }) {
            recyclePop.selectItem(at: rIdx)
        } else {
            recyclePop.selectItem(at: 2)
        }

        openaiBaseURLField.stringValue = config.openaiBaseURL
        openaiAPIKeyField.stringValue = config.openaiAPIKey
        openaiModelField.stringValue = config.openaiModel
        syncOpenAIPresetSelection()
        updateProviderVisibility()

        summarizeTextView.string = config.summarizePrompt
        explainTextView.string = config.explainPrompt
        enableCustomActionCheck.state = config.enableCustomAction ? .on : .off
        customActionTitleField.stringValue = config.customActionTitle
        customActionPromptView.string = config.customActionPrompt
        excludedAppsField.stringValue = config.excludedApps.joined(separator: ", ")

        refreshPermCardColor()
        reloadHistoryList(preserveSelection: true)
    }

    private func refreshPermCardColor() {
        permCard?.effectiveAppearance.performAsCurrentDrawingAppearance {
            permCard?.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.05).cgColor
        }
    }

    private func refreshPermissionStatus() {
        if TextCapture.hasAccessibilityPermission() {
            axStatusLabel.stringValue = "辅助功能权限：已授权 ✓（划词监听正常）"
            axStatusLabel.textColor = .systemGreen
        } else {
            axStatusLabel.stringValue = "辅助功能权限：未授权（请勾选 QuickBar）"
            axStatusLabel.textColor = .systemOrange
        }
    }

    private func applyAndSave(showHint: Bool) {
        config.autoPopupOnSelection = (autoPopupCheck.state == .on)
        config.clipboardFallback = (fallbackCheck.state == .on)
        config.enableHotkey = (hotkeyCheck.state == .on)
        hotkeyPresetPop.isEnabled = config.enableHotkey
        let hkIdx = hotkeyPresetPop.indexOfSelectedItem
        if hkIdx >= 0 && hkIdx < HotkeyPreset.allCases.count {
            config.hotkeyPreset = HotkeyPreset.allCases[hkIdx]
        }
        config.showMenuBarIcon = (menuBarIconCheck.state == .on)
        config.enableHistory = (enableHistoryCheck.state == .on)

        let aIdx = appearanceSegment.selectedSegment
        if aIdx >= 0 && aIdx < AppearanceMode.allCases.count {
            config.appearance = AppearanceMode.allCases[aIdx]
        }
        let hIdx = maxHistoryPop.indexOfSelectedItem
        if hIdx >= 0 && hIdx < historyLimitChoices.count {
            config.maxHistoryCount = historyLimitChoices[hIdx].0
        }
        let tIdx = translateEnginePop.indexOfSelectedItem
        if tIdx >= 0 && tIdx < TranslateEnginePref.allCases.count {
            config.translateEngine = TranslateEnginePref.allCases[tIdx]
        }
        let pIdx = aiProviderPop.indexOfSelectedItem
        if pIdx >= 0 && pIdx < AIProvider.allCases.count {
            config.aiProvider = AIProvider.allCases[pIdx]
        }
        let mIdx = modelPop.indexOfSelectedItem
        if mIdx >= 0 && mIdx < availableDoubaoModels.count {
            config.doubaoModel = availableDoubaoModels[mIdx].id
        }
        let eIdx = effortPop.indexOfSelectedItem
        if eIdx >= 0 && eIdx < effortChoices.count {
            config.doubaoEffort = effortChoices[eIdx].0
        }
        let rIdx = recyclePop.indexOfSelectedItem
        if rIdx >= 0 && rIdx < recycleChoices.count {
            config.cliIdleRecycleMinutes = recycleChoices[rIdx].0
        }

        config.openaiBaseURL = openaiBaseURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.openaiAPIKey = openaiAPIKeyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        config.openaiModel = openaiModelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)

        let sp = summarizeTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sp.isEmpty { config.summarizePrompt = sp }
        let ep = explainTextView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ep.isEmpty { config.explainPrompt = ep }

        config.enableCustomAction = (enableCustomActionCheck.state == .on)
        let ct = customActionTitleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ct.isEmpty { config.customActionTitle = String(ct.prefix(4)) }
        let cp = customActionPromptView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cp.isEmpty { config.customActionPrompt = cp }

        config.excludedApps = excludedAppsField.stringValue
            .components(separatedBy: CharacterSet(charactersIn: ",，\n"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        config.save()
        HistoryStore.shared.trim(maxCount: config.maxHistoryCount)
        AppearanceManager.apply(config.appearance)
        refreshPermCardColor()
        onConfigChanged?(config)

        if showHint {
            footerStatusLabel.stringValue = "设置已保存并立即生效 ✓"
        }
    }

    // MARK: - 历史记录数据与表格
    private func currentActionFilter() -> QuickAction? {
        switch historyFilterPop.indexOfSelectedItem {
        case 1: return .translate
        case 2: return .summarize
        case 3: return .explain
        case 4: return .custom
        default: return nil
        }
    }

    private func reloadHistoryList(preserveSelection: Bool) {
        let prevID: UUID? = preserveSelection ? selectedHistoryItem()?.id : nil
        displayedHistory = HistoryStore.shared.filtered(
            query: historySearchField?.stringValue ?? "",
            actionFilter: currentActionFilter()
        )
        historyCountLabel.stringValue = "共 \(displayedHistory.count) 条"
        historyTable.reloadData()

        if displayedHistory.isEmpty {
            updateHistoryDetail(nil)
            return
        }
        if let prevID, let idx = displayedHistory.firstIndex(where: { $0.id == prevID }) {
            historyTable.selectRowIndexes(IndexSet(integer: idx), byExtendingSelection: false)
            updateHistoryDetail(displayedHistory[idx])
        } else {
            historyTable.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
            updateHistoryDetail(displayedHistory[0])
        }
    }

    private func selectedHistoryItem() -> HistoryItem? {
        let row = historyTable.selectedRow
        guard row >= 0 && row < displayedHistory.count else { return nil }
        return displayedHistory[row]
    }

    private func updateHistoryDetail(_ item: HistoryItem?) {
        guard let item else {
            detailMetaLabel.stringValue = displayedHistory.isEmpty ? "暂无历史记录，划词执行动作后会自动保存在这里" : "请选择一条记录"
            detailSourceTextView.string = ""
            detailResultTextView.string = ""
            copySourceBtn.isEnabled = false
            copyResultBtn.isEnabled = false
            deleteItemBtn.isEnabled = false
            return
        }
        let appPart = item.sourceApp.isEmpty ? "" : " · \(item.sourceApp)"
        detailMetaLabel.stringValue = "[\(item.action.title)] \(item.formattedTime) · \(item.engineLabel)\(appPart)"
        detailSourceTextView.string = item.sourceText
        detailResultTextView.string = item.resultText
        copySourceBtn.isEnabled = true
        copyResultBtn.isEnabled = true
        deleteItemBtn.isEnabled = true
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        displayedHistory.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row >= 0 && row < displayedHistory.count else { return nil }
        let item = displayedHistory[row]
        let cellID = NSUserInterfaceItemIdentifier("HistoryRowCell")
        let cell = (tableView.makeView(withIdentifier: cellID, owner: self) as? NSTableCellView) ?? {
            let c = NSTableCellView(frame: NSRect(x: 0, y: 0, width: 234, height: 50))
            c.identifier = cellID

            let badge = NSTextField(labelWithString: "")
            badge.tag = 101
            badge.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
            badge.frame = NSRect(x: 8, y: 29, width: 42, height: 15)
            c.addSubview(badge)

            let time = NSTextField(labelWithString: "")
            time.tag = 102
            time.font = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
            time.textColor = .secondaryLabelColor
            time.alignment = .right
            time.frame = NSRect(x: 54, y: 29, width: 170, height: 15)
            c.addSubview(time)

            let preview = NSTextField(labelWithString: "")
            preview.tag = 103
            preview.font = NSFont.systemFont(ofSize: 12)
            preview.textColor = .labelColor
            preview.lineBreakMode = .byTruncatingTail
            preview.frame = NSRect(x: 8, y: 8, width: 216, height: 17)
            c.addSubview(preview)
            return c
        }()

        if let badge = cell.viewWithTag(101) as? NSTextField {
            badge.stringValue = item.action.title(with: config)
            switch item.action {
            case .translate: badge.textColor = .systemBlue
            case .summarize: badge.textColor = .systemPurple
            case .explain: badge.textColor = .systemOrange
            case .custom: badge.textColor = .systemGreen
            }
        }
        if let time = cell.viewWithTag(102) as? NSTextField {
            time.stringValue = item.formattedTime
        }
        if let preview = cell.viewWithTag(103) as? NSTextField {
            preview.stringValue = item.shortSourcePreview
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateHistoryDetail(selectedHistoryItem())
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === historySearchField {
            reloadHistoryList(preserveSelection: false)
        }
    }

    // MARK: - 交互事件
    @objc private func handleTabChanged() {
        switchTab(to: tabSegment.selectedSegment)
    }

    @objc private func handleControlChanged() {
        applyAndSave(showHint: true)
    }

    @objc private func handleAIProviderChanged() {
        updateProviderVisibility()
        applyAndSave(showHint: true)
    }

    @objc private func handleOpenAIPresetChanged() {
        let idx = openaiPresetPop.indexOfSelectedItem
        guard idx >= 0 && idx < availableOpenAIPresets.count else { return }
        let preset = availableOpenAIPresets[idx]
        if !preset.baseURL.isEmpty {
            openaiBaseURLField.stringValue = preset.baseURL
        }
        if !preset.model.isEmpty {
            openaiModelField.stringValue = preset.model
        }
        applyAndSave(showHint: true)
    }

    @objc private func handleTestOpenAIConnection() {
        applyAndSave(showHint: false)
        let currentCfg = config
        testConnBtn.isEnabled = false
        testConnBtn.title = "测试中…"
        footerStatusLabel.stringValue = "正在测试 OpenAI 兼容接口连通性…"

        Task { @MainActor in
            let res = await ActionRunner.testOpenAIConnection(config: currentCfg)
            self.testConnBtn.isEnabled = true
            self.testConnBtn.title = "测试连接"
            switch res {
            case .success(let elapsed):
                let ms = Int((elapsed * 1000).rounded())
                self.footerStatusLabel.stringValue = "连接成功 ✓（\(ms)ms · \(currentCfg.activeAIEngineDisplayName)）"
            case .failure(let err):
                self.footerStatusLabel.stringValue = "连接失败：\(err.localizedDescription)"
            }
        }
    }

    private func updateProviderVisibility() {
        let idx = aiProviderPop.indexOfSelectedItem
        let provider: AIProvider = (idx >= 0 && idx < AIProvider.allCases.count) ? AIProvider.allCases[idx] : .doubaoCLI
        doubaoGroupView.isHidden = (provider != .doubaoCLI)
        openaiGroupView.isHidden = (provider != .openaiAPI)
    }

    private func syncOpenAIPresetSelection() {
        let currentURL = config.openaiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let idx = availableOpenAIPresets.firstIndex(where: { !$0.baseURL.isEmpty && $0.baseURL.lowercased() == currentURL }) {
            openaiPresetPop.selectItem(at: idx)
        } else {
            openaiPresetPop.selectItem(at: max(0, availableOpenAIPresets.count - 1))
        }
    }

    @objc private func handleAppearanceChanged() {
        applyAndSave(showHint: false)
        footerStatusLabel.stringValue = "已切换为「\(config.appearance.displayName)」"
    }

    @objc private func handleManualSave() {
        applyAndSave(showHint: true)
    }

    @objc private func handleLaunchAtLoginToggle() {
        let want = (launchAtLoginCheck.state == .on)
        _ = LaunchAgentManager.setEnabled(want)
        launchAtLoginCheck.state = LaunchAgentManager.isEnabled() ? .on : .off
        footerStatusLabel.stringValue = want ? "已开启随登录自动启动" : "已关闭随登录自动启动"
    }

    @objc private func handleOpenAX() {
        TextCapture.promptAccessibilityPermission()
        TextCapture.openAccessibilitySettings()
    }

    @objc private func handleRefreshAX() {
        refreshPermissionStatus()
    }

    @objc private func handlePreview() {
        onPreviewToolbar?()
    }

    @objc private func handleRecycleNow() {
        onRecycleCLI?()
        footerStatusLabel.stringValue = "已回收豆包 CLI 后台内存"
    }

    @objc private func handleResetDefaults() {
        let alert = NSAlert()
        alert.messageText = "恢复默认设置？"
        alert.informativeText = "将重置外观、提示词与引擎选项；系统钥匙串中已保存的 API Key 将默认保留。"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "恢复默认")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let preservedKey = config.openaiAPIKey
        config = QuickBarConfig.defaultConfig
        config.openaiAPIKey = preservedKey
        config.save()
        AppearanceManager.apply(config.appearance)
        syncUI()
        onConfigChanged?(config)
        footerStatusLabel.stringValue = "已恢复默认设置（已保留 API Key）"
    }

    @objc private func handleQuit() {
        onQuitApp?()
    }

    @objc private func handleHistoryFilterChanged() {
        reloadHistoryList(preserveSelection: false)
    }

    @objc private func handleCopyHistorySource() {
        guard let item = selectedHistoryItem() else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.sourceText, forType: .string)
        footerStatusLabel.stringValue = "已复制原文到剪贴板 ✓"
    }

    @objc private func handleCopyHistoryResult() {
        guard let item = selectedHistoryItem() else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.resultText, forType: .string)
        footerStatusLabel.stringValue = "已复制结果到剪贴板 ✓"
    }

    @objc private func handleDeleteHistoryItem() {
        guard let item = selectedHistoryItem() else { return }
        HistoryStore.shared.delete(id: item.id)
        footerStatusLabel.stringValue = "已删除该条历史记录"
    }

    @objc private func handleClearHistory() {
        guard !HistoryStore.shared.items.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = "清空全部历史记录？"
        alert.informativeText = "将永久删除本地保存的所有 \(HistoryStore.shared.items.count) 条划词历史，此操作不可撤销。"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "清空")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            HistoryStore.shared.clearAll()
            footerStatusLabel.stringValue = "已清空全部历史记录"
        }
    }

    @objc private func handleExportHistory() {
        guard !displayedHistory.isEmpty else {
            footerStatusLabel.stringValue = "当前没有可导出的历史记录"
            return
        }
        let panel = NSSavePanel()
        panel.title = "导出 QuickBar 历史记录"
        panel.nameFieldStringValue = "QuickBar-历史记录.md"
        panel.allowedContentTypes = [.plainText]
        if panel.runModal() == .OK, let url = panel.url {
            let md = HistoryStore.shared.exportMarkdown(items: displayedHistory)
            do {
                try md.write(to: url, atomically: true, encoding: .utf8)
                footerStatusLabel.stringValue = "已导出 \(displayedHistory.count) 条记录 ✓"
            } catch {
                footerStatusLabel.stringValue = "导出失败：\(error.localizedDescription)"
            }
        }
    }
}
