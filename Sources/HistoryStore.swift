import Foundation

struct HistoryItem: Codable, Identifiable, Equatable {
    let id: UUID
    let timestamp: Date
    let action: QuickAction
    let sourceText: String
    let resultText: String
    let engineLabel: String
    let sourceApp: String

    private static let displayFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "zh_CN")
        fmt.dateFormat = "MM-dd HH:mm"
        return fmt
    }()

    var formattedTime: String {
        Self.displayFormatter.string(from: timestamp)
    }

    var shortSourcePreview: String {
        let singleLine = sourceText
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if singleLine.count > 44 {
            return String(singleLine.prefix(44)) + "…"
        }
        return singleLine
    }
}

@MainActor
final class HistoryStore {
    static let shared = HistoryStore()
    static let didChangeNotification = Notification.Name("com.local.quickbar.historyDidChange")

    private(set) var items: [HistoryItem] = []

    static var fileURL: URL {
        QuickBarConfig.configDirURL.appendingPathComponent("history.json")
    }

    private init() {
        load()
    }

    func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else {
            items = []
            return
        }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        if let decoded = try? dec.decode([HistoryItem].self, from: data) {
            items = decoded
        } else {
            items = []
        }
    }

    func save() {
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted]
        if let data = try? enc.encode(items) {
            try? data.write(to: url, options: .atomic)
        }
        NotificationCenter.default.post(name: Self.didChangeNotification, object: nil)
    }

    func add(
        action: QuickAction,
        sourceText: String,
        resultText: String,
        engineLabel: String,
        sourceApp: String,
        maxCount: Int
    ) {
        let trimmedResult = resultText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSource.isEmpty, !trimmedResult.isEmpty else { return }

        // 若刚刚保存过完全相同的动作+原文，直接更新到最顶部避免重复堆叠
        if let first = items.first,
           first.action == action,
           first.sourceText == trimmedSource
        {
            items.removeFirst()
        }

        let item = HistoryItem(
            id: UUID(),
            timestamp: Date(),
            action: action,
            sourceText: trimmedSource,
            resultText: trimmedResult,
            engineLabel: engineLabel,
            sourceApp: sourceApp
        )
        items.insert(item, at: 0)
        trim(maxCount: maxCount)
        save()
    }

    func trim(maxCount: Int) {
        guard maxCount > 0, items.count > maxCount else { return }
        items = Array(items.prefix(maxCount))
    }

    func delete(id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        items.removeAll()
        save()
    }

    func filtered(query: String, actionFilter: QuickAction?) -> [HistoryItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return items.filter { item in
            if let filter = actionFilter, item.action != filter {
                return false
            }
            if q.isEmpty { return true }
            return item.sourceText.lowercased().contains(q)
                || item.resultText.lowercased().contains(q)
                || item.engineLabel.lowercased().contains(q)
                || item.sourceApp.lowercased().contains(q)
        }
    }

    private static let exportFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return fmt
    }()

    func exportMarkdown(items targetItems: [HistoryItem]) -> String {
        let fmt = Self.exportFormatter
        var lines: [String] = [
            "# QuickBar 划词历史导出",
            "",
            "> 导出时间：\(fmt.string(from: Date())) · 共 \(targetItems.count) 条",
            "",
        ]
        for item in targetItems {
            let appTag = item.sourceApp.isEmpty ? "" : " · \(item.sourceApp)"
            lines.append("## [\(item.action.title)] \(fmt.string(from: item.timestamp))（\(item.engineLabel)\(appTag)）")
            lines.append("")
            lines.append("**原文：**")
            lines.append("")
            lines.append("> " + item.sourceText.replacingOccurrences(of: "\n", with: "\n> "))
            lines.append("")
            lines.append("**结果：**")
            lines.append("")
            lines.append(item.resultText)
            lines.append("")
            lines.append("---")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
