import AppKit
import Foundation

enum AppearanceMode: String, Codable, CaseIterable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色模式"
        case .dark: return "深色模式"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum TranslateEnginePref: String, Codable, CaseIterable {
    case auto = "auto"
    case apple = "apple"
    case cli = "cli"

    var displayName: String {
        switch self {
        case .auto: return "必应在线（自动兜底）"
        case .apple: return "仅苹果本机离线"
        case .cli: return "AI 精译（跟随当前 AI 引擎）"
        }
    }
}

enum AIProvider: String, Codable, CaseIterable {
    case doubaoCLI = "doubao_cli"
    case openaiAPI = "openai_api"

    var displayName: String {
        switch self {
        case .doubaoCLI: return "豆包 CLI（本机免配 Key）"
        case .openaiAPI: return "OpenAI 兼容 HTTP API（DeepSeek / 方舟 / Ollama 等）"
        }
    }
}

struct OpenAIPreset: Equatable {
    let name: String
    let baseURL: String
    let model: String
}

let availableOpenAIPresets: [OpenAIPreset] = [
    OpenAIPreset(name: "DeepSeek 官方", baseURL: "https://api.deepseek.com/v1", model: "deepseek-chat"),
    OpenAIPreset(name: "OpenAI 官方", baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini"),
    OpenAIPreset(name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "deepseek/deepseek-chat"),
    OpenAIPreset(name: "火山方舟（Ark）", baseURL: "https://ark.cn-beijing.volces.com/api/v3", model: "doubao-1-5-lite-32k-250115"),
    OpenAIPreset(name: "本机 Ollama（免 Key）", baseURL: "http://127.0.0.1:11434/v1", model: "qwen2.5:7b"),
    OpenAIPreset(name: "自定义接口", baseURL: "", model: ""),
]

enum QuickAction: String, Codable, CaseIterable {
    case translate = "translate"
    case summarize = "summarize"
    case explain = "explain"
    case custom = "custom"

    var title: String {
        switch self {
        case .translate: return "翻译"
        case .summarize: return "总结"
        case .explain: return "解释"
        case .custom: return "润色"
        }
    }

    func title(with config: QuickBarConfig) -> String {
        if self == .custom {
            let clean = config.customActionTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? "润色" : String(clean.prefix(4))
        }
        return title
    }

    var symbolName: String {
        switch self {
        case .translate: return "character.book.closed"
        case .summarize: return "text.alignleft"
        case .explain: return "lightbulb"
        case .custom: return "wand.and.stars"
        }
    }
}

enum HotkeyPreset: String, Codable, CaseIterable {
    case optionD = "option_d"
    case optionSpace = "option_space"
    case optionS = "option_s"
    case optionQ = "option_q"
    case ctrlOptionD = "ctrl_option_d"
    case cmdShiftD = "cmd_shift_d"

    var displayName: String {
        switch self {
        case .optionD: return "Option + D（默认）"
        case .optionSpace: return "Option + Space"
        case .optionS: return "Option + S"
        case .optionQ: return "Option + Q"
        case .ctrlOptionD: return "Control + Option + D"
        case .cmdShiftD: return "Command + Shift + D"
        }
    }

    var keyCode: UInt16 {
        switch self {
        case .optionD, .ctrlOptionD, .cmdShiftD: return 2   // kVK_ANSI_D
        case .optionSpace: return 49                         // kVK_Space
        case .optionS: return 1                              // kVK_ANSI_S
        case .optionQ: return 12                             // kVK_ANSI_Q
        }
    }

    var modifiers: NSEvent.ModifierFlags {
        switch self {
        case .optionD, .optionSpace, .optionS, .optionQ: return .option
        case .ctrlOptionD: return [.control, .option]
        case .cmdShiftD: return [.command, .shift]
        }
    }

    func matches(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
        let relevant = modifiers.intersection([.command, .option, .control, .shift])
        return keyCode == self.keyCode && relevant == self.modifiers
    }
}

struct ModelOption: Equatable {
    let id: String
    let label: String
}

let availableDoubaoModels: [ModelOption] = [
    ModelOption(id: "seed-lite-7b", label: "豆包 2.1 Lite（最快·推荐）"),
    ModelOption(id: "seed-2-2-preview", label: "豆包 2.2 Turbo"),
    ModelOption(id: "person-deepseek-v4-1-flash-261017", label: "DeepSeek V4.1 Flash"),
    ModelOption(id: "person-qwen3-8-flash", label: "Qwen 3.8 Flash"),
    ModelOption(id: "person-kimi-k3-2-flash", label: "Kimi K3.2 Flash"),
    ModelOption(id: "person-glm-5-3-flash-261111", label: "GLM 5.3 Flash"),
]

enum KeychainStore {
    static let service = "com.local.quickbar.openai-api-key"
    static let account = "openai-api-key"
    private static let cacheLock = NSLock()
    private static var lastSyncedValue: String?

    static func markSynced(_ value: String) {
        cacheLock.lock()
        lastSyncedValue = value
        cacheLock.unlock()
    }

    static func syncIfChanged(_ secret: String, service: String = service, account: String = account) -> Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        cacheLock.lock()
        let unchanged = (lastSyncedValue == trimmed)
        cacheLock.unlock()
        if unchanged {
            return true
        }
        let ok = write(trimmed, service: service, account: account)
        if ok {
            markSynced(trimmed)
        }
        return ok
    }

    static func read(service: String = service, account: String = account) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", service, "-a", account, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else { return nil }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return str.isEmpty ? nil : str
        } catch {
            return nil
        }
    }

    @discardableResult
    static func write(_ secret: String, service: String = service, account: String = account) -> Bool {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(service: service, account: account)
            return true
        }
        // Hex-encode via stdin so the API key never appears in process arguments (`ps`).
        let hex = Data(trimmed.utf8).map { String(format: "%02x", $0) }.joined()
        let cmd = "add-generic-password -U -s \(service) -a \(account) -X \(hex)\n"
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["-q", "-i"]
        let inputPipe = Pipe()
        p.standardInput = inputPipe
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            if let data = cmd.data(using: .utf8) {
                inputPipe.fileHandleForWriting.write(data)
            }
            try? inputPipe.fileHandleForWriting.close()
            p.waitUntilExit()
            return p.terminationStatus == 0 && read(service: service, account: account) == trimmed
        } catch {
            return false
        }
    }

    @discardableResult
    static func delete(service: String = service, account: String = account) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["delete-generic-password", "-s", service, "-a", account]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus == 0
        } catch {
            return false
        }
    }
}

struct QuickBarConfig: Codable {
    var autoPopupOnSelection: Bool = true
    var clipboardFallback: Bool = true
    var enableHotkey: Bool = true
    var hotkeyPreset: HotkeyPreset = .optionD
    var showMenuBarIcon: Bool = true
    var appearance: AppearanceMode = .system
    var enableHistory: Bool = true
    var maxHistoryCount: Int = 200
    var translateEngine: TranslateEnginePref = .auto
    var aiProvider: AIProvider = .doubaoCLI
    var openaiBaseURL: String = "https://api.deepseek.com/v1"
    var openaiAPIKey: String = ""
    var openaiModel: String = "deepseek-chat"
    var doubaoModel: String = "seed-lite-7b"
    var doubaoEffort: String = "low"
    var cliIdleRecycleMinutes: Int = 10
    var excludedApps: [String] = [
        "com.apple.finder",
        "com.apple.ScreenContinuity",
        "com.lemon.lvpro",
    ]
    var summarizePrompt: String = "请用简洁中文分点总结以下内容的核心要点（3~5条，直接输出要点，不要寒暄和多余开场白）："
    var explainPrompt: String = "请用通俗清晰的大白话解释以下内容的核心含义、背景或逻辑（简洁直接，必要时举一个简短例子，不要寒暄）："
    var enableCustomAction: Bool = false
    var customActionTitle: String = "润色"
    var customActionPrompt: String = "请优化以下文字的表达，使其更清晰、专业、自然流畅，保留原意，直接输出改写后的文本，不要寒暄："

    static let defaultConfig = QuickBarConfig()

    enum CodingKeys: String, CodingKey {
        case autoPopupOnSelection, clipboardFallback, enableHotkey, hotkeyPreset, showMenuBarIcon
        case appearance, enableHistory, maxHistoryCount
        case translateEngine, aiProvider, openaiBaseURL, openaiAPIKey, openaiModel
        case doubaoModel, doubaoEffort, cliIdleRecycleMinutes
        case excludedApps, summarizePrompt, explainPrompt
        case enableCustomAction, customActionTitle, customActionPrompt
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = QuickBarConfig.defaultConfig
        autoPopupOnSelection = try c.decodeIfPresent(Bool.self, forKey: .autoPopupOnSelection) ?? def.autoPopupOnSelection
        clipboardFallback = try c.decodeIfPresent(Bool.self, forKey: .clipboardFallback) ?? def.clipboardFallback
        enableHotkey = try c.decodeIfPresent(Bool.self, forKey: .enableHotkey) ?? def.enableHotkey
        hotkeyPreset = try c.decodeIfPresent(HotkeyPreset.self, forKey: .hotkeyPreset) ?? def.hotkeyPreset
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? def.showMenuBarIcon
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? def.appearance
        enableHistory = try c.decodeIfPresent(Bool.self, forKey: .enableHistory) ?? def.enableHistory
        maxHistoryCount = try c.decodeIfPresent(Int.self, forKey: .maxHistoryCount) ?? def.maxHistoryCount
        translateEngine = try c.decodeIfPresent(TranslateEnginePref.self, forKey: .translateEngine) ?? def.translateEngine
        aiProvider = try c.decodeIfPresent(AIProvider.self, forKey: .aiProvider) ?? def.aiProvider
        openaiBaseURL = try c.decodeIfPresent(String.self, forKey: .openaiBaseURL) ?? def.openaiBaseURL
        openaiAPIKey = try c.decodeIfPresent(String.self, forKey: .openaiAPIKey) ?? def.openaiAPIKey
        openaiModel = try c.decodeIfPresent(String.self, forKey: .openaiModel) ?? def.openaiModel
        doubaoModel = try c.decodeIfPresent(String.self, forKey: .doubaoModel) ?? def.doubaoModel
        doubaoEffort = try c.decodeIfPresent(String.self, forKey: .doubaoEffort) ?? def.doubaoEffort
        cliIdleRecycleMinutes = try c.decodeIfPresent(Int.self, forKey: .cliIdleRecycleMinutes) ?? def.cliIdleRecycleMinutes
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? def.excludedApps
        summarizePrompt = try c.decodeIfPresent(String.self, forKey: .summarizePrompt) ?? def.summarizePrompt
        explainPrompt = try c.decodeIfPresent(String.self, forKey: .explainPrompt) ?? def.explainPrompt
        enableCustomAction = try c.decodeIfPresent(Bool.self, forKey: .enableCustomAction) ?? def.enableCustomAction
        customActionTitle = try c.decodeIfPresent(String.self, forKey: .customActionTitle) ?? def.customActionTitle
        customActionPrompt = try c.decodeIfPresent(String.self, forKey: .customActionPrompt) ?? def.customActionPrompt
    }

    static var configDirURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".config/quickbar", isDirectory: true)
    }

    static var configURL: URL {
        configDirURL.appendingPathComponent("config.json")
    }

    static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.local.quickbar.plist")
    }

    static let launchAgentLabel = "com.local.quickbar"

    static func hasInstalledDoubaoCLI() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/Library/Application Support/doubao_cli/app/current/doubao",
            "\(home)/.local/bin/doubao",
            "/opt/homebrew/bin/doubao",
        ]
        return candidates.contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func load() -> QuickBarConfig {
        guard let data = try? Data(contentsOf: configURL) else {
            var cfg = QuickBarConfig.defaultConfig
            cfg.aiProvider = hasInstalledDoubaoCLI() ? .doubaoCLI : .openaiAPI
            if let kcKey = KeychainStore.read() {
                cfg.openaiAPIKey = kcKey
                KeychainStore.markSynced(kcKey)
            } else {
                KeychainStore.markSynced("")
            }
            cfg.save()
            return cfg
        }
        if var decoded = try? JSONDecoder().decode(QuickBarConfig.self, from: data) {
            let diskKey = decoded.openaiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !diskKey.isEmpty {
                // 自动将旧版本明文 API Key 迁移到 macOS 系统钥匙串，并清理磁盘明文
                if KeychainStore.write(diskKey) {
                    KeychainStore.markSynced(diskKey)
                    decoded.save()
                }
            } else if let kcKey = KeychainStore.read() {
                decoded.openaiAPIKey = kcKey
                KeychainStore.markSynced(kcKey)
            } else {
                KeychainStore.markSynced("")
            }
            return decoded
        }
        return QuickBarConfig.defaultConfig
    }

    func save() {
        let url = Self.configURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var diskCopy = self
        let trimmedKey = openaiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if KeychainStore.syncIfChanged(trimmedKey) {
            diskCopy.openaiAPIKey = ""
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(diskCopy) {
            try? data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }

    var modelDisplayName: String {
        if let found = availableDoubaoModels.first(where: { $0.id == doubaoModel }) {
            return found.label.components(separatedBy: "（").first ?? found.label
        }
        return doubaoModel
    }

    var activeAIEngineDisplayName: String {
        switch aiProvider {
        case .doubaoCLI:
            return modelDisplayName
        case .openaiAPI:
            let trimmed = openaiModel.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "OpenAI API" : trimmed
        }
    }

    func isAppExcluded(bundleID: String?, appName: String?) -> Bool {
        if bundleID == Bundle.main.bundleIdentifier { return true }
        let loweredExcludes = excludedApps
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if let bid = bundleID?.lowercased(), loweredExcludes.contains(bid) {
            return true
        }
        if let name = appName?.lowercased(), loweredExcludes.contains(name) {
            return true
        }
        return false
    }
}

@MainActor
enum AppearanceManager {
    static func apply(_ mode: AppearanceMode) {
        NSApp.appearance = mode.nsAppearance
        for window in NSApp.windows {
            window.appearance = mode.nsAppearance
        }
    }
}

enum LaunchAgentManager {
    private static var domain: String { "gui/\(getuid())" }
    private static var job: String { "\(domain)/\(QuickBarConfig.launchAgentLabel)" }

    static func isEnabled() -> Bool {
        let plist = QuickBarConfig.launchAgentURL
        guard FileManager.default.fileExists(atPath: plist.path) else { return false }
        let out = runLaunchctl(["print-disabled", domain])
        if out.contains("\"\(QuickBarConfig.launchAgentLabel)\" => disabled")
            || out.contains("\"\(QuickBarConfig.launchAgentLabel)\" => true")
        {
            return false
        }
        return true
    }

    @discardableResult
    static func setEnabled(_ enable: Bool) -> Bool {
        let plist = QuickBarConfig.launchAgentURL
        guard FileManager.default.fileExists(atPath: plist.path) else { return false }
        if enable {
            _ = runLaunchctl(["enable", job])
            let loaded = runLaunchctlStatus(["print", job]) == 0
            if !loaded {
                _ = runLaunchctl(["bootstrap", domain, plist.path])
            }
        } else {
            _ = runLaunchctl(["disable", job])
        }
        return isEnabled() == enable
    }

    private static func runLaunchctl(_ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do {
            try p.run()
            p.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    private static func runLaunchctlStatus(_ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            p.waitUntilExit()
            return p.terminationStatus
        } catch {
            return -1
        }
    }
}
