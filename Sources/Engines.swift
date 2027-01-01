import Foundation
#if compiler(>=6.2) && canImport(Translation)
import Translation
#endif

struct EngineCallbacks: Sendable {
    let onStart: @MainActor @Sendable (String) -> Void
    let onDelta: @MainActor @Sendable (String) -> Void
    let onReplace: @MainActor @Sendable (String) -> Void
    let onComplete: @MainActor @Sendable (String, String, TimeInterval) -> Void
    let onError: @MainActor @Sendable (String) -> Void
}

enum OpenAISSEEvent: Equatable {
    case delta(String)
    case thinking
    case fullMessage(String)
    case done
    case error(String)
    case ignore
}

enum OpenAISSEParser {
    /// Normalize user-provided Base URL to a concrete `/chat/completions` endpoint.
    static func chatCompletionsURL(baseURL: String) -> URL? {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if !trimmed.hasSuffix("/chat/completions") {
            trimmed += "/chat/completions"
        }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil
        else {
            return nil
        }
        return url
    }

    static func parseLine(_ rawLine: String) -> OpenAISSEEvent {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.hasPrefix(":") else { return .ignore }
        let payload: String
        if line.hasPrefix("data:") {
            payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        } else if line.hasPrefix("{") {
            payload = line
        } else {
            return .ignore
        }
        if payload == "[DONE]" {
            return .done
        }
        guard let data = payload.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return .ignore
        }
        if let err = obj["error"] as? [String: Any],
           let msg = err["message"] as? String,
           !msg.isEmpty
        {
            return .error(msg)
        }
        if let errStr = obj["error"] as? String, !errStr.isEmpty {
            return .error(errStr)
        }
        if let choices = obj["choices"] as? [[String: Any]], let first = choices.first {
            if let delta = first["delta"] as? [String: Any] {
                if let text = extractContentText(delta["content"]), !text.isEmpty {
                    return .delta(text)
                }
                if let reasoning = delta["reasoning_content"] as? String, !reasoning.isEmpty {
                    return .thinking
                }
            }
            if let message = first["message"] as? [String: Any],
               let text = extractContentText(message["content"]),
               !text.isEmpty
            {
                return .fullMessage(text)
            }
        }
        return .ignore
    }

    private static func extractContentText(_ raw: Any?) -> String? {
        if let str = raw as? String {
            return str
        }
        if let parts = raw as? [[String: Any]] {
            let joined = parts.compactMap { part -> String? in
                if let txt = part["text"] as? String { return txt }
                return nil
            }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    static func extractErrorMessage(from body: String) -> String? {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let data = trimmed.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let msg = obj["message"] as? String, !msg.isEmpty {
                return msg
            }
            if let errStr = obj["error"] as? String, !errStr.isEmpty {
                return errStr
            }
        }
        return String(trimmed.prefix(200))
    }
}

enum BingTranslateHelper {
    struct TokenInfo: Sendable, Equatable {
        let key: String
        let token: String
        let ig: String
        let iid: String
        let fetchedAt: Date
    }

    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    static func chooseTarget(for text: String) -> String {
        let cjk = text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        let letters = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        if cjk > 0 && cjk * 3 >= max(letters, 1) {
            return "en"
        }
        return "zh-Hans"
    }

    static func splitChunks(_ text: String, maxChars: Int = 900) -> [String] {
        guard text.count > maxChars else { return [text] }
        var chunks: [String] = []
        var current = ""

        func flush() {
            if !current.isEmpty {
                chunks.append(current)
                current = ""
            }
        }

        let paragraphs = text.components(separatedBy: "\n")
        for (idx, para) in paragraphs.enumerated() {
            let piece = (idx < paragraphs.count - 1) ? (para + "\n") : para
            if current.count + piece.count <= maxChars {
                current += piece
                continue
            }
            flush()
            if piece.count <= maxChars {
                current = piece
                continue
            }
            // Split long paragraph along sentence punctuation boundaries
            let terminators: Set<Character> = ["。", "！", "？", ".", "!", "?", ";", "；"]
            var seg = ""
            for ch in piece {
                seg.append(ch)
                if terminators.contains(ch) || seg.count >= maxChars {
                    if current.count + seg.count <= maxChars {
                        current += seg
                    } else if seg.count <= maxChars {
                        flush()
                        current = seg
                    } else {
                        flush()
                        chunks.append(seg)
                    }
                    seg = ""
                }
            }
            if !seg.isEmpty {
                if current.count + seg.count <= maxChars {
                    current += seg
                } else {
                    flush()
                    current = seg
                }
            }
        }
        flush()
        return chunks.filter { !$0.isEmpty }
    }

    static func parseToken(from html: String, now: Date = Date()) -> TokenInfo? {
        let ns = html as NSString
        let range = NSRange(location: 0, length: ns.length)

        guard let tokRe = try? NSRegularExpression(pattern: #"\[(\d{10,})\s*,\s*"([A-Za-z0-9_-]{16,})"\s*,\s*3600000\]"#),
              let tokMatch = tokRe.firstMatch(in: html, range: range),
              tokMatch.numberOfRanges >= 3,
              let igRe = try? NSRegularExpression(pattern: #"IG:"([^"]+)""#),
              let igMatch = igRe.firstMatch(in: html, range: range),
              igMatch.numberOfRanges >= 2
        else {
            return nil
        }

        let key = ns.substring(with: tokMatch.range(at: 1))
        let token = ns.substring(with: tokMatch.range(at: 2))
        let ig = ns.substring(with: igMatch.range(at: 1))

        var iid = "translator.5023"
        for pat in [#"IID:"([^"]+)""#, #"data-iid="([^"]+)""#] {
            if let re = try? NSRegularExpression(pattern: pat),
               let m = re.firstMatch(in: html, range: range),
               m.numberOfRanges >= 2
            {
                iid = ns.substring(with: m.range(at: 1))
                break
            }
        }
        return TokenInfo(key: key, token: token, ig: ig, iid: iid, fetchedAt: now)
    }

    static func formEncode(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = pairs.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }
}

actor NativeBingTranslator {
    static let shared = NativeBingTranslator()

    private let session: URLSession
    private var cachedToken: BingTranslateHelper.TokenInfo?

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 25
        cfg.httpAdditionalHeaders = [
            "User-Agent": BingTranslateHelper.userAgent,
            "Accept-Language": "zh-CN,zh;q=0.9",
        ]
        self.session = URLSession(configuration: cfg)
    }

    private struct BingError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    func translate(_ text: String) async throws -> String {
        let target = BingTranslateHelper.chooseTarget(for: text)
        if let tok = cachedToken, Date().timeIntervalSince(tok.fetchedAt) < 2400 {
            do {
                return try await translateWithToken(text, to: target, token: tok)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                cachedToken = nil
            }
        }
        let fresh = try await fetchFreshToken()
        cachedToken = fresh
        return try await translateWithToken(text, to: target, token: fresh)
    }

    private func fetchFreshToken() async throws -> BingTranslateHelper.TokenInfo {
        guard let url = URL(string: "https://cn.bing.com/translator") else {
            throw BingError(message: "无效的必应翻译地址")
        }
        let (data, _) = try await session.data(from: url)
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard let tok = BingTranslateHelper.parseToken(from: html) else {
            throw BingError(message: "必应翻译页面结构变化或触发风控，无法解析令牌")
        }
        return tok
    }

    private func translateWithToken(_ text: String, to target: String, token: BingTranslateHelper.TokenInfo) async throws -> String {
        let chunks = BingTranslateHelper.splitChunks(text)
        var results: [String] = []
        for chunk in chunks {
            try Task.checkCancellation()
            var comps = URLComponents(string: "https://cn.bing.com/ttranslatev3")
            comps?.queryItems = [
                URLQueryItem(name: "isVertical", value: "1"),
                URLQueryItem(name: "IG", value: token.ig),
                URLQueryItem(name: "IID", value: token.iid),
            ]
            guard let url = comps?.url else {
                throw BingError(message: "无效的必应翻译接口")
            }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue("https://cn.bing.com/translator", forHTTPHeaderField: "Referer")
            req.httpBody = BingTranslateHelper.formEncode([
                ("fromLang", "auto-detect"),
                ("text", chunk),
                ("to", target),
                ("token", token.token),
                ("key", token.key),
                ("tryFetchingGenderDebiasedTranslations", "true"),
            ])
            let (data, response) = try await session.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw BingError(message: "必应返回 HTTP \(http.statusCode)")
            }
            guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
                  let first = arr.first,
                  let translations = first["translations"] as? [[String: Any]],
                  let outText = translations.first?["text"] as? String
            else {
                throw BingError(message: "必应返回异常译文格式")
            }
            results.append(outText)
        }
        return results.joined()
    }
}

enum NativeAppleTranslator {
    static var isSupportedOnCurrentOS: Bool {
        #if compiler(>=6.2) && canImport(Translation)
        if #available(macOS 26.0, *) {
            return true
        }
        #endif
        return false
    }

    static func translate(_ text: String) async throws -> String {
        #if compiler(>=6.2) && canImport(Translation)
        if #available(macOS 26.0, *) {
            let targetCode = BingTranslateHelper.chooseTarget(for: text)
            let sourceLang: Locale.Language
            let targetLang: Locale.Language
            if targetCode == "en" {
                sourceLang = Locale.Language(identifier: "zh-Hans")
                targetLang = Locale.Language(identifier: "en")
            } else {
                sourceLang = Locale.Language(identifier: "en")
                targetLang = Locale.Language(identifier: "zh-Hans")
            }
            let session = TranslationSession(installedSource: sourceLang, target: targetLang)
            let resp = try await session.translate(text)
            return resp.targetText
        }
        #endif
        struct UnsupportedError: LocalizedError {
            var errorDescription: String? { "当前 macOS 版本不支持无界面原生 Translation 框架" }
        }
        throw UnsupportedError()
    }
}

@MainActor
final class ActionRunner {
    private var currentProcess: Process?
    private var currentAsyncTask: Task<Void, Never>?
    private var currentTaskID: UUID?
    private var recycleTimer: Timer?

    /// 优先使用 App 内置 translator.py；仅当本机存在带苹果离线组件的快捷服务时才自动复用它
    static var translatorScriptPath: String? {
        let userDir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Services/划词翻译.workflow/Contents/Resources")
        let userScript = userDir.appendingPathComponent("translator.py").path
        let userAppleBin = userDir.appendingPathComponent("translator_apple").path
        if FileManager.default.fileExists(atPath: userScript)
            && FileManager.default.isExecutableFile(atPath: userAppleBin)
        {
            return userScript
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("translator.py").path,
           FileManager.default.fileExists(atPath: bundled)
        {
            return bundled
        }
        if FileManager.default.fileExists(atPath: userScript) {
            return userScript
        }
        return nil
    }

    /// 检查是否具备苹果本机离线翻译能力（macOS 26+ 原生 Translation 框架或外部 translator_apple）
    static var hasAppleOfflineTranslator: Bool {
        if NativeAppleTranslator.isSupportedOnCurrentOS {
            return true
        }
        return hasExternalAppleTranslatorBinary
    }

    static var hasExternalAppleTranslatorBinary: Bool {
        guard let scriptPath = translatorScriptPath else { return false }
        let dir = URL(fileURLWithPath: scriptPath).deletingLastPathComponent()
        let bin = dir.appendingPathComponent("translator_apple").path
        return FileManager.default.isExecutableFile(atPath: bin)
    }

    private static var nativeDoubaoBinaryPath: String {
        let direct = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/doubao_cli/app/current/doubao")
            .path
        if FileManager.default.isExecutableFile(atPath: direct) {
            return direct
        }
        let localBin = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".local/bin/doubao")
            .path
        if FileManager.default.isExecutableFile(atPath: localBin) {
            return localBin
        }
        return "/opt/homebrew/bin/doubao"
    }

    func cancelCurrent() {
        currentTaskID = nil
        currentAsyncTask?.cancel()
        currentAsyncTask = nil
        if let proc = currentProcess, proc.isRunning {
            proc.terminate()
        }
        currentProcess = nil
    }

    func run(
        action: QuickAction,
        text: String,
        config: QuickBarConfig,
        overrideTranslateEngine: TranslateEnginePref? = nil,
        callbacks: EngineCallbacks
    ) {
        cancelCurrent()
        let taskID = UUID()
        currentTaskID = taskID

        if action == .translate {
            let pref = overrideTranslateEngine ?? config.translateEngine
            if pref == .cli {
                let prompt = makeTranslatePrompt(for: text)
                runAI(
                    prompt: prompt,
                    engineLabel: "\(config.activeAIEngineDisplayName) · AI精译",
                    config: config,
                    taskID: taskID,
                    callbacks: callbacks
                )
            } else if pref == .apple {
                runAppleOfflineTranslate(
                    text: text,
                    taskID: taskID,
                    callbacks: callbacks
                )
            } else {
                runNativeBingTranslate(
                    text: text,
                    taskID: taskID,
                    callbacks: callbacks
                )
            }
        } else {
            let instruction: String
            switch action {
            case .summarize: instruction = config.summarizePrompt
            case .explain: instruction = config.explainPrompt
            case .custom: instruction = config.customActionPrompt
            case .translate: instruction = ""
            }
            let prompt = "\(instruction)\n\n\(text)"
            runAI(
                prompt: prompt,
                engineLabel: config.activeAIEngineDisplayName,
                config: config,
                taskID: taskID,
                callbacks: callbacks
            )
        }
    }

    private func runAI(
        prompt: String,
        engineLabel: String,
        config: QuickBarConfig,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        switch config.aiProvider {
        case .openaiAPI:
            runOpenAIAPI(
                prompt: prompt,
                engineLabel: engineLabel,
                config: config,
                taskID: taskID,
                callbacks: callbacks
            )
        case .doubaoCLI:
            runDoubaoCLI(
                prompt: prompt,
                engineLabel: engineLabel,
                config: config,
                taskID: taskID,
                callbacks: callbacks
            )
        }
    }

    private func makeTranslatePrompt(for text: String) -> String {
        let cjkCount = text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
        let letterCount = text.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
        let isMostlyChinese = cjkCount > 0 && cjkCount * 3 >= max(letterCount, 1)
        if isMostlyChinese {
            return "请将以下中文准确、自然地翻译成地道英文，直接输出译文，不要寒暄或解释：\n\n\(text)"
        }
        return "请将以下外文准确、自然地翻译成流畅简体中文（如遇学术术语请采用规范中文译法），直接输出译文，不要寒暄或解释：\n\n\(text)"
    }

    private func runNativeBingTranslate(
        text: String,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        callbacks.onStart("必应翻译")
        let startedAt = Date()
        currentAsyncTask = Task {
            do {
                let translated = try await NativeBingTranslator.shared.translate(text)
                let elapsed = Date().timeIntervalSince(startedAt)
                await MainActor.run {
                    guard self.currentTaskID == taskID else { return }
                    self.currentAsyncTask = nil
                    callbacks.onReplace(translated)
                    callbacks.onComplete(translated, "必应翻译", elapsed)
                }
            } catch is CancellationError {
                return
            } catch {
                let nsErr = error as NSError
                if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                    return
                }
                await MainActor.run {
                    guard self.currentTaskID == taskID else { return }
                    self.currentAsyncTask = nil
                    if Self.hasAppleOfflineTranslator {
                        self.runAppleOfflineTranslate(text: text, taskID: taskID, callbacks: callbacks)
                    } else {
                        callbacks.onError("必应翻译不可用：\(error.localizedDescription)")
                    }
                }
            }
        }
    }

    private func runAppleOfflineTranslate(
        text: String,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        if NativeAppleTranslator.isSupportedOnCurrentOS {
            callbacks.onStart("苹果本机翻译")
            let startedAt = Date()
            currentAsyncTask = Task {
                do {
                    let translated = try await NativeAppleTranslator.translate(text)
                    let elapsed = Date().timeIntervalSince(startedAt)
                    await MainActor.run {
                        guard self.currentTaskID == taskID else { return }
                        self.currentAsyncTask = nil
                        callbacks.onReplace(translated)
                        callbacks.onComplete(translated, "苹果本机翻译", elapsed)
                    }
                } catch is CancellationError {
                    return
                } catch {
                    await MainActor.run {
                        guard self.currentTaskID == taskID else { return }
                        self.currentAsyncTask = nil
                        if Self.hasExternalAppleTranslatorBinary {
                            self.runTranslatorScript(text: text, enginePref: .apple, taskID: taskID, callbacks: callbacks)
                        } else {
                            callbacks.onError("苹果本机翻译不可用（请确认已在系统设置 → 通用 → 语言与地区 → 翻译语言中下载中/英离线语言包）：\(error.localizedDescription)")
                        }
                    }
                }
            }
            return
        }
        runTranslatorScript(text: text, enginePref: .apple, taskID: taskID, callbacks: callbacks)
    }

    private func runTranslatorScript(
        text: String,
        enginePref: TranslateEnginePref,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        guard let scriptPath = Self.translatorScriptPath else {
            callbacks.onError("未找到本机翻译脚本（translator.py），可在设置中将翻译引擎切换为「AI 精译」。")
            return
        }
        if enginePref == .apple && !Self.hasAppleOfflineTranslator {
            callbacks.onError("当前未安装苹果离线翻译组件（translator_apple），请在设置中改用「必应在线」或「AI 精译」。")
            return
        }

        let startLabel = enginePref == .apple ? "苹果离线翻译" : "必应翻译"
        callbacks.onStart(startLabel)
        let startedAt = Date()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        var args = [scriptPath, "--json", "--no-clipboard"]
        if enginePref == .apple {
            args.append(contentsOf: ["--engine", "apple"])
        }
        proc.arguments = args

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        currentProcess = proc

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try proc.run()
                if let data = text.data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                }
                try? inPipe.fileHandleForWriting.close()

                var errData = Data()
                let errGroup = DispatchGroup()
                errGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData = Self.readCapped(errPipe.fileHandleForReading, maxBytes: 16 * 1024)
                    errGroup.leave()
                }

                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                errGroup.wait()
                proc.waitUntilExit()
                let elapsed = Date().timeIntervalSince(startedAt)

                Task { @MainActor in
                    guard self.currentTaskID == taskID else { return }
                    self.currentProcess = nil

                    if let json = try? JSONSerialization.jsonObject(with: outData) as? [String: Any] {
                        let ok = (json["ok"] as? Bool) ?? false
                        if ok, let translated = json["text"] as? String {
                            let used = (json["engine"] as? String) ?? "bing"
                            let label = used == "apple" ? "苹果离线翻译" : "必应翻译"
                            callbacks.onReplace(translated)
                            callbacks.onComplete(translated, label, elapsed)
                        } else {
                            let msg = (json["error"] as? String) ?? "翻译失败"
                            callbacks.onError(msg)
                        }
                    } else {
                        let rawErr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let rawOut = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        callbacks.onError(rawErr.isEmpty ? (rawOut.isEmpty ? "翻译进程异常退出" : rawOut) : rawErr)
                    }
                }
            } catch {
                Task { @MainActor in
                    guard self.currentTaskID == taskID else { return }
                    self.currentProcess = nil
                    callbacks.onError("无法启动翻译引擎：\(error.localizedDescription)")
                }
            }
        }
    }

    private func runOpenAIAPI(
        prompt: String,
        engineLabel: String,
        config: QuickBarConfig,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        guard let url = OpenAISSEParser.chatCompletionsURL(baseURL: config.openaiBaseURL) else {
            callbacks.onError("OpenAI 兼容接口地址无效，请在「设置 → 引擎与提示词」填写正确的 Base URL（如 https://api.deepseek.com/v1）。")
            return
        }
        let model = config.openaiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            callbacks.onError("未填写模型名称，请在「设置 → 引擎与提示词」填写模型名（如 deepseek-chat）。")
            return
        }
        let apiKey = config.openaiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocalhost = (url.host == "127.0.0.1" || url.host == "localhost" || url.host == "::1")
        if apiKey.isEmpty && !isLocalhost {
            callbacks.onError("未填写 API Key，请在「设置 → 引擎与提示词」填入对应平台的 Key（本机 Ollama 等本地接口可留空）。")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let payload: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": [
                ["role": "user", "content": prompt]
            ],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            callbacks.onError("无法序列化 API 请求体。")
            return
        }
        request.httpBody = bodyData

        callbacks.onStart(engineLabel)
        let startedAt = Date()

        currentAsyncTask = Task {
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard let http = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }

                if !(200...299).contains(http.statusCode) {
                    var errChunks: [String] = []
                    for try await line in bytes.lines {
                        errChunks.append(line)
                        if errChunks.count >= 40 { break }
                    }
                    let rawBody = errChunks.joined(separator: "\n")
                    let detail = OpenAISSEParser.extractErrorMessage(from: rawBody) ?? "请求被拒绝"
                    await MainActor.run {
                        guard self.currentTaskID == taskID else { return }
                        self.currentAsyncTask = nil
                        callbacks.onError("API 错误（HTTP \(http.statusCode)）：\(detail)")
                    }
                    return
                }

                var accumulated = ""
                var receivedAnyDelta = false
                var finalFullText: String?
                var reportedError: String?
                var rawLines: [String] = []

                for try await line in bytes.lines {
                    if Task.isCancelled { return }
                    let event = OpenAISSEParser.parseLine(line)
                    switch event {
                    case .delta(let chunk):
                        receivedAnyDelta = true
                        accumulated += chunk
                        await MainActor.run {
                            guard self.currentTaskID == taskID else { return }
                            callbacks.onDelta(chunk)
                        }
                    case .thinking:
                        if !receivedAnyDelta {
                            await MainActor.run {
                                guard self.currentTaskID == taskID else { return }
                                callbacks.onStart("\(engineLabel) · 深度思考中")
                            }
                        }
                    case .fullMessage(let full):
                        finalFullText = full
                    case .error(let msg):
                        reportedError = msg
                    case .done:
                        break
                    case .ignore:
                        if rawLines.count < 80 {
                            rawLines.append(line)
                        }
                    }
                    if case .done = event { break }
                }

                if !receivedAnyDelta && finalFullText == nil && reportedError == nil && !rawLines.isEmpty {
                    let joined = rawLines.joined(separator: "\n")
                    if case .fullMessage(let full) = OpenAISSEParser.parseLine(joined) {
                        finalFullText = full
                    } else if let err = OpenAISSEParser.extractErrorMessage(from: joined) {
                        reportedError = err
                    }
                }

                let elapsed = Date().timeIntervalSince(startedAt)
                await MainActor.run {
                    guard self.currentTaskID == taskID else { return }
                    self.currentAsyncTask = nil
                    if let err = reportedError {
                        callbacks.onError("API 返回错误：\(err)")
                        return
                    }
                    let finalResult = (finalFullText?.isEmpty == false) ? finalFullText! : accumulated
                    if !finalResult.isEmpty {
                        if !receivedAnyDelta {
                            callbacks.onReplace(finalResult)
                        }
                        callbacks.onComplete(finalResult, engineLabel, elapsed)
                    } else {
                        callbacks.onError("API 未返回有效文本，请检查 Base URL 与模型名是否正确。")
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                let nsErr = error as NSError
                if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                    return
                }
                await MainActor.run {
                    guard self.currentTaskID == taskID else { return }
                    self.currentAsyncTask = nil
                    callbacks.onError("API 请求失败：\(error.localizedDescription)")
                }
            }
        }
    }

    private func runDoubaoCLI(
        prompt: String,
        engineLabel: String,
        config: QuickBarConfig,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        let binPath = Self.nativeDoubaoBinaryPath
        guard FileManager.default.isExecutableFile(atPath: binPath) else {
            callbacks.onError("未找到豆包 CLI（请先执行 doubao login 登录，或在设置中切换为「OpenAI 兼容 HTTP API」）。")
            return
        }

        callbacks.onStart(engineLabel)
        let startedAt = Date()

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binPath)
        proc.arguments = [
            "--model", config.doubaoModel,
            "--effort", config.doubaoEffort,
            "--output-format", "stream-json",
            "-p", "-",
        ]
        var env = ProcessInfo.processInfo.environment
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        env["PATH"] = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        proc.environment = env

        let inPipe = Pipe()
        let outPipe = Pipe()
        let errPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = errPipe

        currentProcess = proc
        scheduleCLIRecycle(minutes: config.cliIdleRecycleMinutes)

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try proc.run()
                if let data = prompt.data(using: .utf8) {
                    inPipe.fileHandleForWriting.write(data)
                }
                try? inPipe.fileHandleForWriting.close()

                var errData = Data()
                let errGroup = DispatchGroup()
                errGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    errData = Self.readCapped(errPipe.fileHandleForReading, maxBytes: 16 * 1024)
                    errGroup.leave()
                }

                let handle = outPipe.fileHandleForReading
                var buffer = Data()
                var accumulated = ""
                var receivedAnyDelta = false
                var finalFullText: String?
                var reportedError: String?

                while true {
                    let chunk = handle.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)

                    while let nlIndex = buffer.firstIndex(of: 0x0A) {
                        let lineData = buffer.subdata(in: buffer.startIndex..<nlIndex)
                        buffer.removeSubrange(buffer.startIndex...nlIndex)
                        guard !lineData.isEmpty,
                              let obj = try? JSONSerialization.jsonObject(with: lineData) as? [String: Any]
                        else { continue }

                        let eventType = obj["type"] as? String ?? ""
                        if eventType == "stream_event",
                           let event = obj["event"] as? [String: Any],
                           (event["type"] as? String) == "content_block_delta",
                           let delta = event["delta"] as? [String: Any],
                           let text = delta["text"] as? String,
                           !text.isEmpty
                        {
                            receivedAnyDelta = true
                            accumulated += text
                            Task { @MainActor in
                                guard self.currentTaskID == taskID else { return }
                                callbacks.onDelta(text)
                            }
                        } else if eventType == "result" {
                            if let isErr = obj["is_error"] as? Bool, isErr {
                                if let res = obj["result"] as? [String: Any], let msg = res["content"] as? String {
                                    reportedError = msg
                                } else if let msg = obj["error"] as? String {
                                    reportedError = msg
                                } else {
                                    reportedError = "豆包 CLI 返回错误"
                                }
                            } else if let res = obj["result"] as? [String: Any],
                                      let content = res["content"] as? String,
                                      !content.isEmpty
                            {
                                finalFullText = content
                            }
                        } else if eventType == "assistant",
                                  let msg = obj["message"] as? [String: Any],
                                  let contents = msg["content"] as? [[String: Any]]
                        {
                            let joined = contents.compactMap { $0["text"] as? String }.joined()
                            if !joined.isEmpty {
                                finalFullText = joined
                            }
                        }
                    }
                }

                errGroup.wait()
                proc.waitUntilExit()
                let elapsed = Date().timeIntervalSince(startedAt)

                Task { @MainActor in
                    guard self.currentTaskID == taskID else { return }
                    self.currentProcess = nil
                    self.scheduleCLIRecycle(minutes: config.cliIdleRecycleMinutes)

                    if let errText = reportedError {
                        callbacks.onError(errText)
                        return
                    }
                    let finalResult = (finalFullText?.isEmpty == false) ? finalFullText! : accumulated
                    if !finalResult.isEmpty {
                        if !receivedAnyDelta {
                            callbacks.onReplace(finalResult)
                        }
                        callbacks.onComplete(finalResult, engineLabel, elapsed)
                        return
                    }
                    let stderrStr = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if proc.terminationStatus != 0 {
                        let snippet = stderrStr.components(separatedBy: .newlines).last ?? "豆包 CLI 调用失败（退出码 \(proc.terminationStatus)）"
                        callbacks.onError("豆包 CLI 异常：\(snippet)")
                    } else {
                        callbacks.onError("豆包 CLI 未返回内容，请检查登录状态（终端运行 doubao auth status）。")
                    }
                }
            } catch {
                Task { @MainActor in
                    guard self.currentTaskID == taskID else { return }
                    self.currentProcess = nil
                    callbacks.onError("无法启动豆包 CLI：\(error.localizedDescription)")
                }
            }
        }
    }

    private nonisolated static func readCapped(_ handle: FileHandle, maxBytes: Int) -> Data {
        var collected = Data()
        while true {
            let chunk = handle.availableData
            if chunk.isEmpty { break }
            if collected.count < maxBytes {
                let remaining = maxBytes - collected.count
                collected.append(chunk.prefix(remaining))
            }
        }
        return collected
    }

    func scheduleCLIRecycle(minutes: Int) {
        recycleTimer?.invalidate()
        recycleTimer = nil
        guard minutes > 0 else { return }
        recycleTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(minutes * 60), repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.currentProcess == nil else { return }
                Self.recycleDoubaoServiceNow()
            }
        }
    }

    static func testOpenAIConnection(config: QuickBarConfig) async -> Result<TimeInterval, Error> {
        struct ConnError: LocalizedError {
            let message: String
            var errorDescription: String? { message }
        }
        guard let url = OpenAISSEParser.chatCompletionsURL(baseURL: config.openaiBaseURL) else {
            return .failure(ConnError(message: "Base URL 格式无效"))
        }
        let model = config.openaiModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !model.isEmpty else {
            return .failure(ConnError(message: "请先填写模型名称"))
        }
        let apiKey = config.openaiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLocalhost = (url.host == "127.0.0.1" || url.host == "localhost" || url.host == "::1")
        if apiKey.isEmpty && !isLocalhost {
            return .failure(ConnError(message: "请先填写 API Key"))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        let payload: [String: Any] = [
            "model": model,
            "stream": false,
            "max_tokens": 1,
            "messages": [["role": "user", "content": "hi"]],
        ]
        guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failure(ConnError(message: "请求序列化失败"))
        }
        request.httpBody = bodyData

        let startedAt = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure(ConnError(message: "无效的 HTTP 响应"))
            }
            if (200...299).contains(http.statusCode) {
                return .success(Date().timeIntervalSince(startedAt))
            }
            let bodyStr = String(data: data, encoding: .utf8) ?? ""
            let detail = OpenAISSEParser.extractErrorMessage(from: bodyStr) ?? "HTTP \(http.statusCode)"
            return .failure(ConnError(message: "HTTP \(http.statusCode)：\(detail)"))
        } catch {
            return .failure(ConnError(message: error.localizedDescription))
        }
    }

    static func recycleDoubaoServiceNow() {
        let bin = nativeDoubaoBinaryPath
        guard FileManager.default.isExecutableFile(atPath: bin) else { return }
        DispatchQueue.global(qos: .utility).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: bin)
            p.arguments = ["exit", "--yes"]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
        }
    }
}
