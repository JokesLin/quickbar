import Foundation

struct EngineCallbacks: Sendable {
    let onStart: @MainActor @Sendable (String) -> Void
    let onDelta: @MainActor @Sendable (String) -> Void
    let onReplace: @MainActor @Sendable (String) -> Void
    let onComplete: @MainActor @Sendable (String, String, TimeInterval) -> Void
    let onError: @MainActor @Sendable (String) -> Void
}

@MainActor
final class ActionRunner {
    private var currentProcess: Process?
    private var currentTaskID: UUID?
    private var recycleTimer: Timer?

    /// 优先复用用户本机划词翻译服务（可带苹果离线兜底），否则回退到 App 内置 translator.py
    private static var translatorScriptPath: String? {
        let userService = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Services/划词翻译.workflow/Contents/Resources/translator.py")
            .path
        if FileManager.default.fileExists(atPath: userService) {
            return userService
        }
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("translator.py").path,
           FileManager.default.fileExists(atPath: bundled)
        {
            return bundled
        }
        return nil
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
                runDoubaoCLI(
                    prompt: prompt,
                    engineLabel: "\(config.modelDisplayName) · AI精译",
                    config: config,
                    taskID: taskID,
                    callbacks: callbacks
                )
            } else {
                runTranslatorScript(
                    text: text,
                    enginePref: pref,
                    taskID: taskID,
                    callbacks: callbacks
                )
            }
        } else {
            let instruction = (action == .summarize) ? config.summarizePrompt : config.explainPrompt
            let prompt = "\(instruction)\n\n\(text)"
            runDoubaoCLI(
                prompt: prompt,
                engineLabel: config.modelDisplayName,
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

    private func runTranslatorScript(
        text: String,
        enginePref: TranslateEnginePref,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        guard let scriptPath = Self.translatorScriptPath else {
            callbacks.onError("未找到本机翻译脚本（translator.py），可在设置中将翻译引擎切换为「豆包 CLI 精译」。")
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

                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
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

    private func runDoubaoCLI(
        prompt: String,
        engineLabel: String,
        config: QuickBarConfig,
        taskID: UUID,
        callbacks: EngineCallbacks
    ) {
        let binPath = Self.nativeDoubaoBinaryPath
        guard FileManager.default.isExecutableFile(atPath: binPath) else {
            callbacks.onError("未找到豆包 CLI（请先安装并执行 doubao login 登录）。")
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

                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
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
