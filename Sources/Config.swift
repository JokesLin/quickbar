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
        case .auto: return "必应在线（本机离线兜底）"
        case .apple: return "仅苹果本机离线"
        case .cli: return "豆包 CLI 精译"
        }
    }
}

enum QuickAction: String, Codable, CaseIterable {
    case translate = "translate"
    case summarize = "summarize"
    case explain = "explain"

    var title: String {
        switch self {
        case .translate: return "翻译"
        case .summarize: return "总结"
        case .explain: return "解释"
        }
    }

    var symbolName: String {
        switch self {
        case .translate: return "character.book.closed"
        case .summarize: return "text.alignleft"
        case .explain: return "lightbulb"
        }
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

struct QuickBarConfig: Codable {
    var autoPopupOnSelection: Bool = true
    var clipboardFallback: Bool = true
    var enableHotkey: Bool = true
    var showMenuBarIcon: Bool = true
    var appearance: AppearanceMode = .system
    var enableHistory: Bool = true
    var maxHistoryCount: Int = 200
    var translateEngine: TranslateEnginePref = .auto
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

    static let defaultConfig = QuickBarConfig()

    enum CodingKeys: String, CodingKey {
        case autoPopupOnSelection, clipboardFallback, enableHotkey, showMenuBarIcon
        case appearance, enableHistory, maxHistoryCount
        case translateEngine, doubaoModel, doubaoEffort, cliIdleRecycleMinutes
        case excludedApps, summarizePrompt, explainPrompt
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let def = QuickBarConfig.defaultConfig
        autoPopupOnSelection = try c.decodeIfPresent(Bool.self, forKey: .autoPopupOnSelection) ?? def.autoPopupOnSelection
        clipboardFallback = try c.decodeIfPresent(Bool.self, forKey: .clipboardFallback) ?? def.clipboardFallback
        enableHotkey = try c.decodeIfPresent(Bool.self, forKey: .enableHotkey) ?? def.enableHotkey
        showMenuBarIcon = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? def.showMenuBarIcon
        appearance = try c.decodeIfPresent(AppearanceMode.self, forKey: .appearance) ?? def.appearance
        enableHistory = try c.decodeIfPresent(Bool.self, forKey: .enableHistory) ?? def.enableHistory
        maxHistoryCount = try c.decodeIfPresent(Int.self, forKey: .maxHistoryCount) ?? def.maxHistoryCount
        translateEngine = try c.decodeIfPresent(TranslateEnginePref.self, forKey: .translateEngine) ?? def.translateEngine
        doubaoModel = try c.decodeIfPresent(String.self, forKey: .doubaoModel) ?? def.doubaoModel
        doubaoEffort = try c.decodeIfPresent(String.self, forKey: .doubaoEffort) ?? def.doubaoEffort
        cliIdleRecycleMinutes = try c.decodeIfPresent(Int.self, forKey: .cliIdleRecycleMinutes) ?? def.cliIdleRecycleMinutes
        excludedApps = try c.decodeIfPresent([String].self, forKey: .excludedApps) ?? def.excludedApps
        summarizePrompt = try c.decodeIfPresent(String.self, forKey: .summarizePrompt) ?? def.summarizePrompt
        explainPrompt = try c.decodeIfPresent(String.self, forKey: .explainPrompt) ?? def.explainPrompt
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

    static func load() -> QuickBarConfig {
        guard let data = try? Data(contentsOf: configURL) else {
            let cfg = QuickBarConfig.defaultConfig
            cfg.save()
            return cfg
        }
        if let decoded = try? JSONDecoder().decode(QuickBarConfig.self, from: data) {
            return decoded
        }
        return QuickBarConfig.defaultConfig
    }

    func save() {
        let url = Self.configURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: url, options: .atomic)
        }
    }

    var modelDisplayName: String {
        if let found = availableDoubaoModels.first(where: { $0.id == doubaoModel }) {
            return found.label.components(separatedBy: "（").first ?? found.label
        }
        return doubaoModel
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
