import AppKit
import ApplicationServices
import Carbon
import Foundation

@MainActor
enum TextCapture {
    private static let nonTextRoles: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton",
        "AXMenuButton", "AXSlider", "AXScrollBar", "AXValueIndicator",
        "AXSplitter", "AXTitleBar", "AXCloseButton", "AXMinimizeButton",
        "AXZoomButton", "AXToolbar", "AXDockItem", "AXMenuItem",
        "AXImage", "AXColorWell", "AXTabGroup",
    ]

    static func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    static func promptAccessibilityPermission() {
        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func focusedElementRole() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        guard err == .success, let ref = focusedRef else { return nil }
        let elem = ref as! AXUIElement
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(elem, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String
        {
            return role
        }
        return nil
    }

    static func isFocusedElementLikelyNonText() -> Bool {
        guard let role = focusedElementRole() else { return false }
        return nonTextRoles.contains(role)
    }

    static func readSelectedTextViaAX() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let systemWide = AXUIElementCreateSystemWide()
        var focusedRef: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedRef)
        guard err == .success, let ref = focusedRef else { return nil }
        let elem = ref as! AXUIElement

        var selectedRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(elem, kAXSelectedTextAttribute as CFString, &selectedRef) == .success,
           let str = selectedRef as? String
        {
            let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }

    /// 单次剪贴板无损快照内存上限（8 MiB），避免用户刚复制大图/视频时触发高内存分配或覆写大图
    private static let maxSnapshotBytes = 8 * 1024 * 1024
    private static let maxSingleTypeBytes = 4 * 1024 * 1024

    static func captureSelectedText(
        allowClipboardFallback: Bool,
        completion: @escaping @MainActor (String?) -> Void
    ) {
        if let axText = readSelectedTextViaAX() {
            completion(sanitize(axText))
            return
        }

        guard allowClipboardFallback, AXIsProcessTrusted() else {
            completion(nil)
            return
        }

        let pb = NSPasteboard.general
        guard let snapshot = snapshotPasteboard(pb) else {
            // 剪贴板当前包含超大二进制对象（如高分辨率原图），跳过 Cmd+C 兜底以保护内存和剪贴板内容
            completion(nil)
            return
        }
        let beforeCount = pb.changeCount
        sendCommandC()
        pollPasteboard(pb: pb, beforeCount: beforeCount, snapshot: snapshot, attempt: 0, maxAttempts: 8, completion: completion)
    }

    private static func pollPasteboard(
        pb: NSPasteboard,
        beforeCount: Int,
        snapshot: [[(NSPasteboard.PasteboardType, Data)]],
        attempt: Int,
        maxAttempts: Int,
        completion: @escaping @MainActor (String?) -> Void
    ) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.022) {
            if pb.changeCount != beforeCount {
                let grabbed = pb.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                restorePasteboard(pb, from: snapshot)
                if let text = grabbed, !text.isEmpty {
                    completion(sanitize(text))
                } else {
                    completion(nil)
                }
                return
            }
            if attempt + 1 >= maxAttempts {
                completion(nil)
                return
            }
            pollPasteboard(
                pb: pb,
                beforeCount: beforeCount,
                snapshot: snapshot,
                attempt: attempt + 1,
                maxAttempts: maxAttempts,
                completion: completion
            )
        }
    }

    private static func sanitize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.count > 6000 {
            return String(trimmed.prefix(6000))
        }
        return trimmed
    }

    private static func snapshotPasteboard(_ pb: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]]? {
        guard let items = pb.pasteboardItems else { return [] }
        var saved: [[(NSPasteboard.PasteboardType, Data)]] = []
        var totalBytes = 0
        for item in items {
            var pairs: [(NSPasteboard.PasteboardType, Data)] = []
            for t in item.types {
                if let data = item.data(forType: t) {
                    if data.count > maxSingleTypeBytes || totalBytes + data.count > maxSnapshotBytes {
                        return nil
                    }
                    totalBytes += data.count
                    pairs.append((t, data))
                }
            }
            if !pairs.isEmpty {
                saved.append(pairs)
            }
        }
        return saved
    }

    private static func restorePasteboard(_ pb: NSPasteboard, from snapshot: [[(NSPasteboard.PasteboardType, Data)]]) {
        pb.clearContents()
        guard !snapshot.isEmpty else { return }
        var items: [NSPasteboardItem] = []
        for pairs in snapshot {
            let item = NSPasteboardItem()
            for (t, data) in pairs {
                item.setData(data, forType: t)
            }
            items.append(item)
        }
        pb.writeObjects(items)
    }

    private static func sendCommandC() {
        let src = CGEventSource(stateID: .combinedSessionState)
        let keyC = CGKeyCode(kVK_ANSI_C)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: keyC, keyDown: true),
           let up = CGEvent(keyboardEventSource: src, virtualKey: keyC, keyDown: false)
        {
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
        }
    }
}
