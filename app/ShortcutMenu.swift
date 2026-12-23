import AppKit
import ApplicationServices

// Drive only the Shortcuts library, never the final confirmation dialog.
@MainActor enum ShortcutMenu {
    static func value<T>(_ node: AXUIElement, _ attribute: String) -> T? {
        var output: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &output) == .success else { return nil }
        return output as? T
    }
    static func text(_ node: AXUIElement, _ key: String) -> String {
        value(node,key) ?? ""
    }
    static func nodes(_ root: AXUIElement) -> [AXUIElement] {
        var queue = [root], index = 0
        while index < queue.count && index < 600 {
            let children: [AXUIElement] = value(queue[index],kAXChildrenAttribute) ?? []
            queue.append(contentsOf: children)
            index += 1
        }
        return queue
    }
    static func wait<T>(_ check: () -> T?) async throws -> T? {
        let deadline = ContinuousClock.now + .seconds(4)
        repeat {
            if let result = check() { return result }
            try await Task.sleep(for:.milliseconds(120))
        } while ContinuousClock.now < deadline
        return nil
    }

    static func labelled(_ node:AXUIElement, _ name:String) -> Bool {
        text(node,kAXRoleAttribute) == "AXButton" &&
        (text(node,kAXTitleAttribute) == name || text(node,kAXDescriptionAttribute) == name)
    }
    static func rightClick(_ card: AXUIElement, app:NSRunningApplication, root:AXUIElement) -> Bool {
        // Some Shortcuts versions expose no AXShowMenu on a library card.
        var origin = CGPoint.zero, size = CGSize.zero
        guard let p: AXValue = value(card,kAXPositionAttribute),
              let s: AXValue = value(card,kAXSizeAttribute),
              AXValueGetValue(p,.cgPoint,&origin), AXValueGetValue(s,.cgSize,&size),
              size.width > 0, size.height > 0 else { return false }
        let point = CGPoint(x:origin.x + size.width/2,y:origin.y + size.height/2)
        var hit: AXUIElement?
        guard app.isActive, AXUIElementCopyElementAtPosition(root,Float(point.x),Float(point.y),&hit) == .success,
              let hit, CFEqual(hit,card),
              let down = CGEvent(mouseEventSource:nil,mouseType:.rightMouseDown,mouseCursorPosition:point,mouseButton:.right),
              let up = CGEvent(mouseEventSource:nil,mouseType:.rightMouseUp,mouseCursorPosition:point,mouseButton:.right) else { return false }
        for event in [down,up] {
            event.setIntegerValueField(.mouseEventClickState,value:1)
            event.post(tap:.cghidEventTap)
        }
        return true
    }

    static func request(_ item: LibraryItem) async throws -> String {
        guard AXIsProcessTrusted() else { throw Problem(L("Allow TapLaunch to use Accessibility first.")) }
        let matches = try await Task.detached { try Engine().library().filter { $0.name == item.name } }.value
        guard matches == [item] else { throw Problem(L("The name is duplicated or the shortcut changed. Refresh and check again.")) }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.shortcuts") else {
            throw Problem(L("The Shortcuts app could not be found."))
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let app = try await NSWorkspace.shared.openApplication(at:url,configuration:config)
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root,0.6)
        func libraryWindow() -> AXUIElement? {
            let windows: [AXUIElement] = value(root,kAXWindowsAttribute) ?? []
            return windows.first { window in
                let children = nodes(window)
                return children.contains { text($0,kAXIdentifierAttribute) == "library.sidebar" }
                    && children.contains { text($0,kAXSubroleAttribute) == "AXSearchField" }
            }
        }
        guard let window = try await wait(libraryWindow) else {
            throw Problem(L("Library window not found. Open All Shortcuts and try again."))
        }
        AXUIElementPerformAction(window,kAXRaiseAction as CFString)
        func focused() -> Bool {
            guard app.isActive, let current:AXUIElement = value(root,kAXFocusedWindowAttribute) else { return false }
            return CFEqual(window,current)
        }
        guard try await wait({ focused() ? true : nil }) != nil,
              let field = nodes(window).first(where:{ text($0,kAXSubroleAttribute) == "AXSearchField" }) else {
            throw Problem(L("Could not focus the Shortcuts library."))
        }
        AXUIElementSetAttributeValue(field,kAXFocusedAttribute as CFString,kCFBooleanTrue)
        guard AXUIElementSetAttributeValue(field,kAXValueAttribute as CFString,item.name as CFString) == .success else {
            throw Problem(L("Could not enter the search name. Search manually in Shortcuts."))
        }
        func target() -> AXUIElement? {
            guard focused(), text(field,kAXValueAttribute) == item.name else { return nil }
            let cards = nodes(window).filter { labelled($0,item.name) }
            return cards.count == 1 ? cards[0] : nil
        }
        try await Task.sleep(for:.milliseconds(350))
        guard try await wait(target) != nil else {
            throw Problem(L("No unique matching shortcut was found. Switch to All Shortcuts and try again."))
        }
        func key(_ code: CGKeyCode) {
            guard focused() else { return }
            for down in [true,false] {
                let event = CGEvent(keyboardEventSource:nil,virtualKey:code,keyDown:down)
                event?.flags = []
                event?.postToPid(app.processIdentifier)
            }
        }
        func gridFocused() -> Bool {
            guard focused(), let focus: AXUIElement = value(root,kAXFocusedUIElementAttribute) else { return false }
            return text(focus,kAXIdentifierAttribute) == "library.grid"
        }
        func selectedCard() -> AXUIElement? {
            guard focused(), text(field,kAXValueAttribute) == item.name else { return nil }
            let selected = nodes(window).filter {
                text($0,kAXRoleAttribute) == "AXButton" && (value($0,kAXSelectedAttribute) as Bool?) == true
            }
            guard selected.count == 1, labelled(selected[0],item.name) else { return nil }
            return selected[0]
        }
        if let focus:AXUIElement = value(root,kAXFocusedUIElementAttribute), CFEqual(field,focus) {
            key(48) // Tab from the search field into the grid.
        }
        try await Task.sleep(for:.milliseconds(180))
        if gridFocused(), selectedCard() == nil, let grid:AXUIElement = value(root,kAXFocusedUIElementAttribute),
           nodes(grid).filter({text($0,kAXRoleAttribute) == "AXButton"}).count == 1 {
            key(124) // Right selects the only result.
            try await Task.sleep(for:.milliseconds(180))
        }
        guard let card = target(), rightClick(card,app:app,root:root) else {
            throw Problem(L("Could not confirm the target card position. Make sure the Shortcuts window is in front."))
        }
        func command() -> AXUIElement? {
            guard selectedCard() != nil else { return nil }
            let commands = nodes(window).filter { text($0,kAXIdentifierAttribute) == "deleteMenuItemActivated:" }
            return commands.count == 1 ? commands[0] : nil
        }
        guard let action = try await wait(command),
              AXUIElementPerformAction(action,kAXPressAction as CFString) == .success else {
            throw Problem(L("Could not verify the menu selection; stopped. Check the shortcut name."))
        }
        func confirmation() -> Bool? {
            guard let dialog:AXUIElement = value(root,kAXFocusedWindowAttribute) else { return nil }
            let elements = nodes(dialog)
            guard elements.contains(where:{text($0,kAXRoleAttribute) == "AXStaticText" && text($0,kAXValueAttribute).contains(item.name)}),
                  elements.contains(where:{text($0,kAXIdentifierAttribute) == "action-button-2"}) else {return nil}
            return true
        }
        guard try await wait(confirmation) != nil else { throw Problem(L("Could not verify the system confirmation dialog. Check the Shortcuts window.")) }
        return Lf("Check “%@” and confirm deletion in the system window.", item.name)
    }
}
