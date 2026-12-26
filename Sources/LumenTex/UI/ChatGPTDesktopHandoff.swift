import AppKit
import ApplicationServices
import Security
import LumenTexCore

/// The desktop action is separate from the local Codex RPC client. A handoff
/// cannot issue a turn. Returning false asks the user to confirm in ChatGPT.
@MainActor
protocol DesktopArchiveDriver {
    func reveal(_ target: HandoffTarget) async throws
    func archiveIfVerified(_ target: HandoffTarget) async throws -> Bool
}

@MainActor
final class ChatGPTDesktopHandoff: DesktopArchiveDriver {
    private var desktop: NSRunningApplication?
    private static let bundleID = "com.openai.codex"

    static func requestPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private static func official(_ app: NSRunningApplication) -> Bool {
        guard app.bundleIdentifier == bundleID, !app.isTerminated else { return false }
        let guest = [kSecGuestAttributePid as String: app.processIdentifier] as CFDictionary
        let rule = #"anchor apple generic and identifier "com.openai.codex" and certificate leaf[subject.OU] = "2DC432GLL2""#
        var code: SecCode?
        var requirement: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, guest, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement
        else { return false }
        return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    func reveal(_ target: HandoffTarget) async throws {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID)
        guard apps.count == 1, let app = apps.first, Self.official(app), let url = app.bundleURL
        else { throw HandoffFailure.desktopUnavailable }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = false
        let opened = try await NSWorkspace.shared.open([target.link], withApplicationAt: url, configuration: config)
        guard opened.processIdentifier == app.processIdentifier else { throw HandoffFailure.desktopUnavailable }
        desktop = app
        for _ in 0..<25 {
            if app.isActive { return }
            try await Task.sleep(nanoseconds: 80_000_000)
        }
        throw HandoffFailure.desktopUnavailable
    }

    private static func attribute(_ node: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, name as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ node: AXUIElement, _ name: String) -> AXUIElement? {
        guard let value = attribute(node, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func children(_ node: AXUIElement) -> [AXUIElement] {
        attribute(node, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }

    private static func focusedWindow(_ app: AXUIElement) -> AXUIElement? {
        guard let window = element(app, kAXFocusedWindowAttribute),
              attribute(window, kAXRoleAttribute) as? String == kAXWindowRole,
              attribute(window, kAXModalAttribute) as? Bool != true,
              !children(window).contains(where: { attribute($0, kAXRoleAttribute) as? String == kAXSheetRole })
        else { return nil }
        return window
    }

    // Inspect only menu metadata. Do not read conversation text or guess screen
    // coordinates. Require a unique, enabled action with the expected modifiers.
    private static func menuActions(_ app: AXUIElement) -> (copy: AXUIElement, archive: AXUIElement)? {
        guard let bar = element(app, kAXMenuBarAttribute) else { return nil }
        var copy: [AXUIElement] = [], archive: [AXUIElement] = []
        let copyTitles = ["copy chat deep link", "copy thread deep link", "copy deep link", "copy chat link",
                          "copy thread link", "复制对话深层链接", "复制聊天深层链接", "复制对话链接", "复制聊天链接",
                          "コピー用リンク", "チャットのディープリンクをコピー", "채팅 딥 링크 복사", "chat-deeplink kopieren"]
        let archiveTitles = ["archive chat", "archive thread", "archive conversation", "archive", "归档对话",
                             "归档聊天", "将对话归档", "归档", "聊天归档", "チャットをアーカイブ", "スレッドをアーカイブ",
                             "채팅 보관", "채팅 보관하기", "chat archivieren", "unterhaltung archivieren"]
        for top in children(bar) {
            for menu in children(top) {
                for item in children(menu) {
                    guard let key = (attribute(item,kAXMenuItemCmdCharAttribute) as? String)?.uppercased(),
                          key == "A" || key == "L",
                          let modifiers = attribute(item,kAXMenuItemCmdModifiersAttribute) as? Int,
                          let title = (attribute(item,kAXTitleAttribute) as? String)?.lowercased()
                            .trimmingCharacters(in: CharacterSet(charactersIn: ".… ")),
                          attribute(item,kAXEnabledAttribute) as? Bool == true else { continue }
                    if key == "L" && modifiers == 2 && copyTitles.contains(title) { copy.append(item) }
                    if key == "A" && modifiers == 1 && archiveTitles.contains(title) { archive.append(item) }
                }
            }
        }
        guard copy.count == 1 && archive.count == 1 else { return nil }
        return (copy[0],archive[0])
    }

    func archiveIfVerified(_ target: HandoffTarget) async throws -> Bool {
        guard AXIsProcessTrusted(), let desktop, Self.official(desktop), desktop.isActive else { return false }
        let app = AXUIElementCreateApplication(desktop.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.35)
        guard let window = Self.focusedWindow(app), let actions = Self.menuActions(app) else { return false }
        let board = NSPasteboard.general
        let previous = board.changeCount
        guard desktop.isActive, AXUIElementPerformAction(actions.copy, kAXPressAction as CFString) == .success
        else { return false }
        for _ in 0..<20 {
            try await Task.sleep(nanoseconds: 40_000_000)
            guard desktop.isActive, let current = Self.focusedWindow(app), CFEqual(current, window) else { return false }
            guard board.changeCount != previous else { continue }
            let change = board.changeCount
            guard let copied = board.string(forType: .string) ?? board.string(forType: .URL),
                  target.matches(copied),
                  Self.attribute(actions.archive, kAXEnabledAttribute) as? Bool == true,
                  desktop.isActive, board.changeCount == change, !Task.isCancelled else { return false }
            // After dispatch, observe the exact ID even if the AX request timed
            // out. Never repeat an ambiguous archive command.
            let status = AXUIElementPerformAction(actions.archive, kAXPressAction as CFString)
            return status == .success || status == .cannotComplete
        }
        return false
    }
}
