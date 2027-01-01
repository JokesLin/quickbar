import AppKit
import Carbon
import Foundation

@MainActor
final class QuickBarAppDelegate: NSObject, NSApplicationDelegate {
    private var config = QuickBarConfig.load()
    private let panelController = QuickBarPanelController()
    private let runner = ActionRunner()
    private lazy var settingsController = SettingsWindowController(config: config)

    private var selectedText: String = ""
    private var selectedSourceApp: String = ""
    private var currentAction: QuickAction = .translate
    private var currentTranslateOverride: TranslateEnginePref?

    private var mouseDownLocation: NSPoint?
    private var mouseDownTime: Date?
    private var mouseDownInPanel = false
    private var mouseDownFrontBundleID: String?
    private var mouseDownFrontAppName: String?

    private var globalMouseDownMonitor: Any?
    private var globalMouseUpMonitor: Any?
    private var globalRightMouseMonitor: Any?
    private var globalScrollMonitor: Any?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var pendingCaptureWork: DispatchWorkItem?
    private var statusItem: NSStatusItem?
    private var toggleAutoPopupMenuItem: NSMenuItem?
    private var recycleCLIMenuItem: NSMenuItem?
    private var sigTermSource: DispatchSourceSignal?
    private var sigIntSource: DispatchSourceSignal?

    private let openSettingsOnLaunch: Bool
    private let previewOnLaunch: Bool

    init(openSettingsOnLaunch: Bool, previewOnLaunch: Bool) {
        self.openSettingsOnLaunch = openSettingsOnLaunch
        self.previewOnLaunch = previewOnLaunch
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let myPID = ProcessInfo.processInfo.processIdentifier
        if let bundleID = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .filter { $0.processIdentifier != myPID }
            if !others.isEmpty && !previewOnLaunch {
                DistributedNotificationCenter.default().post(
                    name: Notification.Name("com.local.quickbar.openSettings"),
                    object: nil
                )
                NSApp.terminate(nil)
                return
            }
        }

        NSApp.setActivationPolicy(.accessory)
        AppearanceManager.apply(config.appearance)
        panelController.applyAppearance(config.appearance)
        panelController.applyCustomAction(enabled: config.enableCustomAction, title: config.customActionTitle)
        syncMenuBarItem()

        setupSignals()
        wireCallbacks()
        installEventMonitors()

        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(handleExternalOpenSettings),
            name: Notification.Name("com.local.quickbar.openSettings"),
            object: nil
        )

        if previewOnLaunch {
            showPreviewToolbar()
            return
        }

        if openSettingsOnLaunch || !TextCapture.hasAccessibilityPermission() {
            settingsController.show(config: config)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settingsController.show(config: config)
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        runner.cancelCurrent()
        removeEventMonitors()
    }

    @objc private func handleExternalOpenSettings() {
        settingsController.show(config: config)
    }

    private func setupSignals() {
        signal(SIGTERM, SIG_IGN)
        signal(SIGINT, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { NSApp.terminate(nil) }
        term.resume()
        sigTermSource = term

        let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intr.setEventHandler { NSApp.terminate(nil) }
        intr.resume()
        sigIntSource = intr
    }

    private func wireCallbacks() {
        panelController.onSelectAction = { [weak self] action in
            self?.triggerAction(action, overrideTranslateEngine: nil)
        }
        panelController.onOpenSettings = { [weak self] in
            guard let self else { return }
            self.panelController.hide()
            self.settingsController.show(config: self.config)
        }
        panelController.onStop = { [weak self] in
            self?.runner.cancelCurrent()
            self?.panelController.markStopped()
        }
        panelController.onRetry = { [weak self] in
            guard let self else { return }
            self.triggerAction(self.currentAction, overrideTranslateEngine: self.currentTranslateOverride)
        }
        panelController.onSwitchTranslateEngine = { [weak self] nextPref in
            self?.triggerAction(.translate, overrideTranslateEngine: nextPref)
        }
        panelController.onDismissed = { [weak self] in
            self?.runner.cancelCurrent()
        }
        panelController.onVisibilityChanged = { [weak self] visible in
            self?.setActivePanelMonitors(visible: visible)
        }

        settingsController.onConfigChanged = { [weak self] newCfg in
            guard let self else { return }
            self.config = newCfg
            AppearanceManager.apply(newCfg.appearance)
            self.panelController.applyAppearance(newCfg.appearance)
            self.panelController.applyCustomAction(enabled: newCfg.enableCustomAction, title: newCfg.customActionTitle)
            self.runner.scheduleCLIRecycle(minutes: newCfg.cliIdleRecycleMinutes)
            self.syncMenuBarItem()
        }
        settingsController.onPreviewToolbar = { [weak self] in
            self?.showPreviewToolbar()
        }
        settingsController.onRecycleCLI = {
            ActionRunner.recycleDoubaoServiceNow()
        }
        settingsController.onQuitApp = {
            NSApp.terminate(nil)
        }
    }

    private func showPreviewToolbar() {
        selectedText = "Empirical evidence suggests significant heterogeneity across regions."
        selectedSourceApp = "QuickBar 预览"
        let mouse = NSEvent.mouseLocation
        panelController.applyAppearance(config.appearance)
        panelController.showToolbar(near: mouse)
    }

    private func syncMenuBarItem() {
        if config.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
                if let btn = item.button {
                    let sym = NSImage(systemSymbolName: "sparkles.rectangle.stack", accessibilityDescription: "QuickBar")
                        ?? NSImage(systemSymbolName: "text.cursor", accessibilityDescription: "QuickBar")
                    sym?.isTemplate = true
                    btn.image = sym
                    btn.toolTip = "QuickBar 划词工具栏"
                }

                let menu = NSMenu()
                let openSettingsItem = NSMenuItem(title: "打开设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
                openSettingsItem.target = self
                menu.addItem(openSettingsItem)

                let openHistoryItem = NSMenuItem(title: "历史记录…", action: #selector(menuOpenHistory), keyEquivalent: "h")
                openHistoryItem.target = self
                menu.addItem(openHistoryItem)

                menu.addItem(.separator())

                let autoItem = NSMenuItem(title: "划选松手自动弹出", action: #selector(menuToggleAutoPopup), keyEquivalent: "")
                autoItem.target = self
                menu.addItem(autoItem)
                toggleAutoPopupMenuItem = autoItem

                let previewItem = NSMenuItem(title: "预览工具条", action: #selector(menuPreviewToolbar), keyEquivalent: "")
                previewItem.target = self
                menu.addItem(previewItem)

                menu.addItem(.separator())

                let recycleItem = NSMenuItem(title: "回收豆包 CLI 内存", action: #selector(menuRecycleCLI), keyEquivalent: "")
                recycleItem.target = self
                menu.addItem(recycleItem)
                recycleCLIMenuItem = recycleItem

                let quitItem = NSMenuItem(title: "退出 QuickBar", action: #selector(menuQuit), keyEquivalent: "q")
                quitItem.target = self
                menu.addItem(quitItem)

                item.menu = menu
                statusItem = item
            }
            toggleAutoPopupMenuItem?.state = config.autoPopupOnSelection ? .on : .off
            recycleCLIMenuItem?.isHidden = (config.aiProvider != .doubaoCLI)
        } else {
            if let existing = statusItem {
                NSStatusBar.system.removeStatusItem(existing)
                statusItem = nil
                toggleAutoPopupMenuItem = nil
                recycleCLIMenuItem = nil
            }
        }
    }

    @objc private func menuOpenSettings() {
        settingsController.show(config: config, initialTab: 0)
    }

    @objc private func menuOpenHistory() {
        settingsController.show(config: config, initialTab: 2)
    }

    @objc private func menuToggleAutoPopup() {
        config.autoPopupOnSelection.toggle()
        config.save()
        syncMenuBarItem()
    }

    @objc private func menuPreviewToolbar() {
        showPreviewToolbar()
    }

    @objc private func menuRecycleCLI() {
        ActionRunner.recycleDoubaoServiceNow()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    private func installEventMonitors() {
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleGlobalLeftMouseDown()
            }
        }

        globalMouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
            let clickCount = event.clickCount
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            MainActor.assumeIsolated {
                self?.handleGlobalLeftMouseUp(clickCount: clickCount, modifiers: modifiers)
            }
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            MainActor.assumeIsolated {
                guard let self else { return }
                let isHotkey = self.config.enableHotkey && self.config.hotkeyPreset.matches(keyCode: keyCode, modifiers: mods)
                let isEsc = (keyCode == UInt16(kVK_Escape))
                if !isHotkey && !isEsc && self.panelController.mode == .hidden {
                    return
                }
                self.handleKeyEvent(keyCode: keyCode, modifiers: mods)
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == UInt16(kVK_Escape), let self, self.panelController.mode != .hidden {
                self.panelController.hide()
                return nil
            }
            return event
        }
    }

    /// 仅在悬浮工具条或结果卡片可见时注册滚轮和右键监听，闲置阅读时 0 唤醒
    private func setActivePanelMonitors(visible: Bool) {
        if visible {
            if globalRightMouseMonitor == nil {
                globalRightMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: .rightMouseDown) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        let loc = NSEvent.mouseLocation
                        if !self.panelController.containsScreenPoint(loc) {
                            self.panelController.hide()
                        }
                    }
                }
            }
            if globalScrollMonitor == nil {
                globalScrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        if self.panelController.mode == .toolbar {
                            self.panelController.hide()
                        }
                    }
                }
            }
        } else {
            if let m = globalRightMouseMonitor {
                NSEvent.removeMonitor(m)
                globalRightMouseMonitor = nil
            }
            if let m = globalScrollMonitor {
                NSEvent.removeMonitor(m)
                globalScrollMonitor = nil
            }
        }
    }

    private func removeEventMonitors() {
        for m in [globalMouseDownMonitor, globalMouseUpMonitor, globalRightMouseMonitor, globalScrollMonitor, globalKeyMonitor, localKeyMonitor] {
            if let monitor = m {
                NSEvent.removeMonitor(monitor)
            }
        }
    }

    private func handleGlobalLeftMouseDown() {
        pendingCaptureWork?.cancel()
        pendingCaptureWork = nil

        let loc = NSEvent.mouseLocation
        let inPanel = panelController.containsScreenPoint(loc)
        mouseDownInPanel = inPanel

        if inPanel {
            mouseDownLocation = nil
            mouseDownTime = nil
            return
        }

        if panelController.mode != .hidden {
            panelController.hide()
        }

        mouseDownLocation = loc
        mouseDownTime = Date()
        let front = NSWorkspace.shared.frontmostApplication
        mouseDownFrontBundleID = front?.bundleIdentifier
        mouseDownFrontAppName = front?.localizedName
    }

    private func handleGlobalLeftMouseUp(clickCount: Int, modifiers: NSEvent.ModifierFlags) {
        guard config.autoPopupOnSelection else { return }
        guard !mouseDownInPanel else {
            mouseDownInPanel = false
            return
        }
        guard TextCapture.hasAccessibilityPermission() else { return }

        let upLoc = NSEvent.mouseLocation
        let downLoc = mouseDownLocation
        let downTime = mouseDownTime
        mouseDownLocation = nil
        mouseDownTime = nil

        let front = NSWorkspace.shared.frontmostApplication
        let bid = front?.bundleIdentifier ?? mouseDownFrontBundleID
        let appName = front?.localizedName ?? mouseDownFrontAppName
        if config.isAppExcluded(bundleID: bid, appName: appName) {
            return
        }

        if modifiers.contains(.command) || modifiers.contains(.control) || modifiers.contains(.option) {
            return
        }

        var isDragSelection = false
        if let dLoc = downLoc, let dTime = downTime {
            let dist = hypot(upLoc.x - dLoc.x, upLoc.y - dLoc.y)
            let dur = Date().timeIntervalSince(dTime)
            if dist >= 14 && dur >= 0.04 && dur <= 8.0 {
                isDragSelection = true
            }
        }
        let isMultiClickSelection = (clickCount == 2 || clickCount == 3)
        guard isDragSelection || isMultiClickSelection else { return }

        if TextCapture.isFocusedElementLikelyNonText() {
            return
        }

        pendingCaptureWork?.cancel()
        let capturedAppName = appName ?? ""
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            TextCapture.captureSelectedText(allowClipboardFallback: self.config.clipboardFallback) { [weak self] captured in
                guard let self, let text = captured, !text.isEmpty else { return }
                self.selectedText = text
                self.selectedSourceApp = capturedAppName
                self.panelController.applyAppearance(self.config.appearance)
                self.panelController.showToolbar(near: upLoc)
            }
        }
        pendingCaptureWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
    }

    private func handleKeyEvent(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        if keyCode == UInt16(kVK_Escape), panelController.mode != .hidden {
            panelController.hide()
            return
        }

        if config.enableHotkey,
           config.hotkeyPreset.matches(keyCode: keyCode, modifiers: modifiers),
           TextCapture.hasAccessibilityPermission()
        {
            let mouse = NSEvent.mouseLocation
            let frontName = NSWorkspace.shared.frontmostApplication?.localizedName ?? ""
            TextCapture.captureSelectedText(allowClipboardFallback: config.clipboardFallback) { [weak self] captured in
                guard let self, let text = captured, !text.isEmpty else { return }
                self.selectedText = text
                self.selectedSourceApp = frontName
                self.panelController.applyAppearance(self.config.appearance)
                self.panelController.showToolbar(near: mouse)
            }
            return
        }

        if panelController.mode == .toolbar,
           !modifiers.contains(.command),
           !modifiers.contains(.control),
           !modifiers.contains(.option)
        {
            panelController.hide()
        }
    }

    private func triggerAction(_ action: QuickAction, overrideTranslateEngine: TranslateEnginePref?) {
        guard !selectedText.isEmpty else { return }
        currentAction = action
        currentTranslateOverride = overrideTranslateEngine
        let translatePref = overrideTranslateEngine ?? config.translateEngine
        let capturedSource = selectedText
        let capturedApp = selectedSourceApp

        let initialLabel: String
        if action == .translate {
            switch translatePref {
            case .auto: initialLabel = "必应翻译"
            case .apple: initialLabel = "苹果离线翻译"
            case .cli: initialLabel = "\(config.activeAIEngineDisplayName) · AI精译"
            }
        } else {
            initialLabel = config.activeAIEngineDisplayName
        }

        panelController.applyAppearance(config.appearance)
        panelController.showResultLoading(
            action: action,
            translateEngine: translatePref,
            engineLabel: initialLabel
        )

        let callbacks = EngineCallbacks(
            onStart: { [weak self] label in
                self?.panelController.updateStatusLabel("\(label)…")
            },
            onDelta: { [weak self] chunk in
                self?.panelController.appendDelta(chunk)
            },
            onReplace: { [weak self] text in
                self?.panelController.replaceResult(text)
            },
            onComplete: { [weak self] finalText, label, elapsed in
                guard let self else { return }
                self.panelController.markCompleted(engineLabel: label, elapsed: elapsed)
                if self.config.enableHistory {
                    HistoryStore.shared.add(
                        action: action,
                        sourceText: capturedSource,
                        resultText: finalText,
                        engineLabel: label,
                        sourceApp: capturedApp,
                        maxCount: self.config.maxHistoryCount
                    )
                }
            },
            onError: { [weak self] errMsg in
                self?.panelController.markError(errMsg)
            }
        )

        runner.run(
            action: action,
            text: selectedText,
            config: config,
            overrideTranslateEngine: overrideTranslateEngine,
            callbacks: callbacks
        )
    }
}

@main
enum QuickBarMain {
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        let openSettings = args.contains("--settings")
        let preview = args.contains("--preview")

        let app = NSApplication.shared
        let delegate = QuickBarAppDelegate(openSettingsOnLaunch: openSettings, previewOnLaunch: preview)
        app.delegate = delegate
        app.run()
    }
}
