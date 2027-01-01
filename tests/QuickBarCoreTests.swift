import Foundation

private var failures: [String] = []

private func check(_ condition: Bool, _ message: String, line: Int = #line) {
    if !condition {
        failures.append("FAIL [line \(line)]: \(message)")
    }
}

private func checkEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String, line: Int = #line) {
    if actual != expected {
        failures.append("FAIL [line \(line)]: \(message) (expected \(expected), got \(actual))")
    }
}

@main
enum QuickBarCoreTests {
    static func main() {
        testConfigBackwardCompatibility()
        testConfigOpenAIRoundTripAndExclusions()
        testOpenAIURLNormalization()
        testOpenAISSEParser()
        testBingTranslateHelper()
        testHistoryItemFormatting()
        testMarkdownFormatterCodeBlocks()

        if failures.isEmpty {
            print("All QuickBarCoreTests passed ✓")
            exit(0)
        } else {
            for f in failures {
                fputs(f + "\n", stderr)
            }
            exit(1)
        }
    }

    private static func testConfigBackwardCompatibility() {
        // v1.1.0 legacy JSON without aiProvider / openai* fields
        let legacyJSON = """
        {
          "appearance": "dark",
          "autoPopupOnSelection": false,
          "doubaoModel": "seed-2-2-preview",
          "maxHistoryCount": 50,
          "translateEngine": "cli"
        }
        """
        let data = Data(legacyJSON.utf8)
        let cfg = try? JSONDecoder().decode(QuickBarConfig.self, from: data)
        check(cfg != nil, "Legacy config should decode cleanly")
        guard let cfg else { return }
        checkEqual(cfg.appearance, .dark, "Legacy appearance preserved")
        checkEqual(cfg.autoPopupOnSelection, false, "Legacy autoPopup preserved")
        checkEqual(cfg.doubaoModel, "seed-2-2-preview", "Legacy doubaoModel preserved")
        checkEqual(cfg.maxHistoryCount, 50, "Legacy maxHistoryCount preserved")
        checkEqual(cfg.translateEngine, .cli, "Legacy translateEngine preserved")
        checkEqual(cfg.aiProvider, .doubaoCLI, "Missing aiProvider defaults to doubaoCLI")
        checkEqual(cfg.hotkeyPreset, .optionD, "Legacy hotkey defaults to optionD")
        checkEqual(cfg.enableCustomAction, false, "Legacy enableCustomAction defaults to false")
        checkEqual(cfg.customActionTitle, "润色", "Default customActionTitle")
        checkEqual(cfg.openaiBaseURL, "https://api.deepseek.com/v1", "Default OpenAI baseURL set")
        checkEqual(cfg.activeAIEngineDisplayName, "豆包 2.2 Turbo", "Active label resolves Doubao model name")
    }

    private static func testConfigOpenAIRoundTripAndExclusions() {
        var cfg = QuickBarConfig.defaultConfig
        cfg.aiProvider = .openaiAPI
        cfg.openaiBaseURL = "https://openrouter.ai/api/v1"
        cfg.openaiAPIKey = "sk-test-123"
        cfg.openaiModel = "deepseek/deepseek-chat"
        cfg.excludedApps = ["com.apple.finder", "Terminal"]

        let encoded = try? JSONEncoder().encode(cfg)
        check(encoded != nil, "Config should encode")
        let decoded = encoded.flatMap { try? JSONDecoder().decode(QuickBarConfig.self, from: $0) }
        check(decoded != nil, "Config should round-trip decode")
        guard let decoded else { return }

        checkEqual(decoded.aiProvider, .openaiAPI, "aiProvider round-trips")
        checkEqual(decoded.openaiBaseURL, "https://openrouter.ai/api/v1", "openaiBaseURL round-trips")
        checkEqual(decoded.openaiAPIKey, "sk-test-123", "openaiAPIKey round-trips")
        checkEqual(decoded.openaiModel, "deepseek/deepseek-chat", "openaiModel round-trips")
        checkEqual(decoded.activeAIEngineDisplayName, "deepseek/deepseek-chat", "Active label uses OpenAI model")

        check(decoded.isAppExcluded(bundleID: "COM.APPLE.FINDER", appName: "Finder"), "Case-insensitive bundleID exclusion")
        check(decoded.isAppExcluded(bundleID: "com.example.term", appName: "terminal"), "Case-insensitive appName exclusion")
        check(!decoded.isAppExcluded(bundleID: "com.apple.Safari", appName: "Safari"), "Non-excluded app allowed")

        // Hotkey preset matching & custom action title truncation
        check(HotkeyPreset.optionD.matches(keyCode: 2, modifiers: .option), "Option+D matches")
        check(!HotkeyPreset.optionD.matches(keyCode: 2, modifiers: [.command, .option]), "Option+D rejects Cmd+Option+D")
        check(HotkeyPreset.cmdShiftD.matches(keyCode: 2, modifiers: [.command, .shift]), "Cmd+Shift+D matches")
        var customCfg = QuickBarConfig.defaultConfig
        customCfg.customActionTitle = "学术润色长名字"
        checkEqual(QuickAction.custom.title(with: customCfg), "学术润色", "Custom title truncates cleanly to 4 chars")
    }

    private static func testOpenAIURLNormalization() {
        checkEqual(
            OpenAISSEParser.chatCompletionsURL(baseURL: "https://api.deepseek.com/v1")?.absoluteString,
            "https://api.deepseek.com/v1/chat/completions",
            "Appends /chat/completions to standard v1 URL"
        )
        checkEqual(
            OpenAISSEParser.chatCompletionsURL(baseURL: "https://api.openai.com/v1///")?.absoluteString,
            "https://api.openai.com/v1/chat/completions",
            "Strips multiple trailing slashes"
        )
        checkEqual(
            OpenAISSEParser.chatCompletionsURL(baseURL: "http://127.0.0.1:11434/v1/chat/completions")?.absoluteString,
            "http://127.0.0.1:11434/v1/chat/completions",
            "Does not duplicate /chat/completions"
        )
        check(OpenAISSEParser.chatCompletionsURL(baseURL: "") == nil, "Empty URL returns nil")
        check(OpenAISSEParser.chatCompletionsURL(baseURL: "ftp://example.com/v1") == nil, "Unsupported scheme returns nil")
    }

    private static func testOpenAISSEParser() {
        let deltaLine = #"data: {"choices":[{"delta":{"content":"你好，"}}]}"#
        checkEqual(OpenAISSEParser.parseLine(deltaLine), .delta("你好，"), "Parses SSE delta content")

        let thinkingLine = #"data: {"choices":[{"delta":{"reasoning_content":"先分析问题"}}]}"#
        checkEqual(OpenAISSEParser.parseLine(thinkingLine), .thinking, "Parses reasoning_content as thinking")

        let arrayDeltaLine = #"data: {"choices":[{"delta":{"content":[{"type":"text","text":"分片A"},{"type":"text","text":"分片B"}]}}]}"#
        checkEqual(OpenAISSEParser.parseLine(arrayDeltaLine), .delta("分片A分片B"), "Parses array-typed delta content")

        checkEqual(OpenAISSEParser.parseLine("data: [DONE]"), .done, "Parses [DONE] sentinel")
        checkEqual(OpenAISSEParser.parseLine(": keep-alive"), .ignore, "Ignores SSE comment")
        checkEqual(OpenAISSEParser.parseLine("   "), .ignore, "Ignores blank line")

        let nonStream = #"{"choices":[{"message":{"content":"完整响应"}}]}"#
        checkEqual(OpenAISSEParser.parseLine(nonStream), .fullMessage("完整响应"), "Parses non-streaming message")

        let errLine = #"data: {"error":{"message":"Invalid API key"}}"#
        checkEqual(OpenAISSEParser.parseLine(errLine), .error("Invalid API key"), "Parses inline SSE error")

        checkEqual(
            OpenAISSEParser.extractErrorMessage(from: #"{"error":{"message":"Rate limit exceeded"}}"#),
            "Rate limit exceeded",
            "Extracts structured error message"
        )
        checkEqual(
            OpenAISSEParser.extractErrorMessage(from: "Bad Gateway"),
            "Bad Gateway",
            "Falls back to plain text error"
        )
    }

    private static func testBingTranslateHelper() {
        checkEqual(BingTranslateHelper.chooseTarget(for: "这是一段中文测试文本"), "en", "Chinese targets en")
        checkEqual(BingTranslateHelper.chooseTarget(for: "Empirical evidence across regions."), "zh-Hans", "English targets zh-Hans")

        let longText = String(repeating: "第一句用于测试分段。", count: 40) + "\n" + String(repeating: "Second sentence. ", count: 40)
        let chunks = BingTranslateHelper.splitChunks(longText, maxChars: 200)
        check(chunks.count > 2, "Splits long text into multiple chunks")
        for ch in chunks {
            check(ch.count <= 200, "Each Bing chunk respects maxChars")
        }

        let sampleHTML = #"var params_AbusePreventionHelper = [1735689600000,"AbCdEfGhIjKlMnOpQrSt1234",3600000]; IG:"ABC123DEF", IID:"translator.5028""#
        let parsed = BingTranslateHelper.parseToken(from: sampleHTML)
        check(parsed != nil, "Parses valid Bing token HTML")
        checkEqual(parsed?.key, "1735689600000", "Parses Bing key")
        checkEqual(parsed?.ig, "ABC123DEF", "Parses Bing IG")
        checkEqual(parsed?.iid, "translator.5028", "Parses Bing IID")
        check(BingTranslateHelper.parseToken(from: "<html>captcha</html>") == nil, "Returns nil on malformed Bing HTML")

        let encoded = String(data: BingTranslateHelper.formEncode([("text", "a+b&c=1")]), encoding: .utf8)
        checkEqual(encoded, "text=a%2Bb%26c%3D1", "Form-encodes reserved characters properly")
    }

    private static func testHistoryItemFormatting() {
        let longText = "第一行\n" + String(repeating: "测", count: 50)
        let item = HistoryItem(
            id: UUID(),
            timestamp: Date(timeIntervalSince1970: 1_767_225_600),
            action: .summarize,
            sourceText: longText,
            resultText: "要点 1",
            engineLabel: "deepseek-chat",
            sourceApp: "Safari"
        )
        check(!item.shortSourcePreview.contains("\n"), "shortSourcePreview flattens newlines")
        check(item.shortSourcePreview.hasSuffix("…"), "shortSourcePreview truncates long text")
        checkEqual(item.shortSourcePreview.count, 45, "shortSourcePreview keeps 44 chars + ellipsis")
        check(!item.formattedTime.isEmpty, "formattedTime returns formatted date")
    }

    private static func testMarkdownFormatterCodeBlocks() {
        let md = """
        ### 标题
        - **粗体** 和 `inline`
        ```swift
        let x = 1
        ```
        """
        let rendered = MarkdownFormatter.render(md)
        let plain = rendered.string
        check(plain.contains("标题"), "Heading text kept")
        check(plain.contains("• 粗体"), "Bullet and bold rendered")
        check(plain.contains("let x = 1"), "Code block body kept")
        check(!plain.contains("```"), "Markdown code fences stripped from output")
    }
}
