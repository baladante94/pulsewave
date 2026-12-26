import AppKit

/// Spots another app filling a screen, such as a film or a game. Window bounds need no permission.
enum FullScreenApps {
    @MainActor
    static func coveredScreens() -> [NSScreen] {
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              front.bundleIdentifier != "com.apple.finder",
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height
        else { return [] }

        func bounds(_ window: [String: Any]) -> CGRect? {
            (window[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
        }
        let menuBars = windows
            .filter { ($0[kCGWindowOwnerName as String] as? String) == "Window Server" && ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.mainMenuWindow)) }
            .compactMap(bounds)
        let appWindows = windows
            .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) == front.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap(bounds)

        // macOS 27 lists a menu bar even in full screen, but puts a backdrop behind the app that no other space has.
        let backdrops = windows
            .filter { ($0[kCGWindowOwnerName as String] as? String) == "WindowManager" && ($0[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.desktopWindow)) + 1 }
            .compactMap(bounds)
        let otherWindows = windows
            .filter { ($0[kCGWindowOwnerPID as String] as? pid_t) != ProcessInfo.processInfo.processIdentifier && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap(bounds)

        return NSScreen.screens.filter { screen in
            let frame = screen.frame
            let area = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
            if backdrops.contains(where: { $0.equalTo(area) }) { return otherWindows.contains { area.contains(CGPoint(x: $0.midX, y: $0.midY)) } }
            // A maximised window can be as tall as a notched full-screen one, but it leaves the menu bar showing.
            guard !menuBars.contains(where: { area.contains(CGPoint(x: $0.midX, y: $0.midY)) }) else { return false }
            return appWindows.contains { window in
                abs(window.minX - area.minX) < 2 && abs(window.width - area.width) < 2
                    && abs(window.maxY - area.maxY) < 2 && window.height >= area.height - screen.safeAreaInsets.top - 2
            }
        }
    }
}
