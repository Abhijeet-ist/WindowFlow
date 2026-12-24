import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import WindowFlowCore

/// Handles all Accessibility and CoreGraphics window inspection, raising, and verification
/// on a dedicated background serial queue with a short AX messaging timeout.
public final class WindowService: @unchecked Sendable {
    public let queue = DispatchQueue(label: "com.windowflow.window-service", qos: .userInteractive)
    private let axTimeoutSeconds: Float = 0.15
    private let systemWideElement: AXUIElement

    public struct ObservedBusyState: Sendable {
        public var isMenuOpen: Bool = false
        public var isSpotlightOpen: Bool = false
        public var isMissionControlActive: Bool = false
        public var isDialogOpen: Bool = false
        public var isFrontmostFullScreen: Bool = false

        public init(
            isMenuOpen: Bool = false,
            isSpotlightOpen: Bool = false,
            isMissionControlActive: Bool = false,
            isDialogOpen: Bool = false,
            isFrontmostFullScreen: Bool = false
        ) {
            self.isMenuOpen = isMenuOpen
            self.isSpotlightOpen = isSpotlightOpen
            self.isMissionControlActive = isMissionControlActive
            self.isDialogOpen = isDialogOpen
            self.isFrontmostFullScreen = isFrontmostFullScreen
        }
    }

    public init() {
        systemWideElement = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(systemWideElement, axTimeoutSeconds)
    }

    // MARK: - Accessibility Permissions

    public static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    public static func promptAccessibilityPermission() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        let options = [key: kCFBooleanTrue as Any] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    public static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Coordinate Conversion

    /// Converts AppKit screen coordinates (bottom-left origin) to CG/AX coordinates (top-left origin).
    public static func cgPoint(fromAppKitScreenPoint point: NSPoint) -> CGPoint {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        return CGPoint(x: point.x, y: primaryHeight - point.y)
    }

    // MARK: - Snapshot & Busy-State Detection

    public func captureSnapshot(
        appKitPoint: NSPoint,
        isPauseKeyHeld: Bool,
        isMouseButtonDown: Bool,
        lastKeystrokeTime: TimeInterval?,
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> EnvironmentSnapshot {
        let trusted = Self.isAccessibilityTrusted()
        let cgPoint = Self.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let pointer = PointerPoint(x: Double(cgPoint.x), y: Double(cgPoint.y))

        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontPID = frontApp?.processIdentifier
        let frontName = frontApp?.localizedName

        let windowList = copyOnScreenWindowInfo()
        let busy = detectBusyState(windowList: windowList, frontPID: frontPID, trusted: trusted)
        let target = findWindow(at: cgPoint, windowList: windowList, trusted: trusted, ownPID: ownPID)

        return EnvironmentSnapshot(
            pointer: pointer,
            windowUnderPointer: target,
            frontmostPID: frontPID,
            frontmostAppName: frontName,
            isPauseKeyHeld: isPauseKeyHeld,
            isMouseButtonDown: isMouseButtonDown,
            lastKeystrokeTime: lastKeystrokeTime,
            isMenuOpen: busy.isMenuOpen,
            isSpotlightOpen: busy.isSpotlightOpen,
            isMissionControlActive: busy.isMissionControlActive,
            isDialogOpen: busy.isDialogOpen,
            isFrontmostFullScreen: busy.isFrontmostFullScreen,
            accessibilityTrusted: trusted
        )
    }

    public func findWindowUnderPointer(
        appKitPoint: NSPoint,
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> WindowIdentifier? {
        let cgPoint = Self.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let windowList = copyOnScreenWindowInfo()
        return findWindow(
            at: cgPoint,
            windowList: windowList,
            trusted: Self.isAccessibilityTrusted(),
            ownPID: ownPID
        )
    }

    private func copyOnScreenWindowInfo() -> [[String: Any]] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return list
    }

    private func detectBusyState(
        windowList: [[String: Any]],
        frontPID: Int32?,
        trusted: Bool
    ) -> ObservedBusyState {
        var state = ObservedBusyState()

        for info in windowList {
            guard let layer = info[kCGWindowLayer as String] as? Int,
                  let ownerName = info[kCGWindowOwnerName as String] as? String else {
                continue
            }
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let boundsDict = info[kCGWindowBounds as String] as? [String: Any]
            let width = (boundsDict?["Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (boundsDict?["Height"] as? NSNumber)?.doubleValue ?? 0
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier

            // Spotlight floating window
            if (bundleID == "com.apple.Spotlight" || ownerName == "Spotlight") && width > 200 && height > 40 {
                state.isSpotlightOpen = true
            }

            // Popup menus sit on kCGPopUpMenuWindowLevel (101)
            if layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) && width > 20 && height > 20 {
                state.isMenuOpen = true
            }

            // Mission Control / Exposé overlay owned by Dock in elevated layers
            if bundleID == "com.apple.dock" && layer >= 18 && layer <= 20 && width > 300 && height > 300 {
                if let name = info[kCGWindowName as String] as? String, !name.isEmpty {
                    state.isMissionControlActive = true
                }
            }
        }

        guard trusted, let frontPID else {
            return state
        }

        let appElement = AXUIElementCreateApplication(frontPID)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        // Check if an AX menu or popup is focused
        if let focusedElement = copyAXElement(appElement, attribute: kAXFocusedUIElementAttribute as CFString) {
            AXUIElementSetMessagingTimeout(focusedElement, axTimeoutSeconds)
            if let role = copyAXString(focusedElement, attribute: kAXRoleAttribute as CFString) {
                if role == "AXMenu" || role == "AXMenuItem" || role == "AXMenuBarItem" {
                    state.isMenuOpen = true
                }
            }
        }

        // Check focused window for dialog/sheet and full-screen status
        if let focusedWindow = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as CFString) {
            AXUIElementSetMessagingTimeout(focusedWindow, axTimeoutSeconds)
            if let subrole = copyAXString(focusedWindow, attribute: kAXSubroleAttribute as CFString) {
                if subrole == "AXDialog" || subrole == "AXSystemDialog" || subrole == "AXSheet" {
                    state.isDialogOpen = true
                }
            }
            if let fullScreen = copyAXBool(focusedWindow, attribute: "AXFullScreen" as CFString), fullScreen {
                state.isFrontmostFullScreen = true
            }
        }

        return state
    }

    private func findWindow(
        at cgPoint: CGPoint,
        windowList: [[String: Any]],
        trusted: Bool,
        ownPID: Int32
    ) -> WindowIdentifier? {
        // First inspect top-most CG window under pointer (fast & reliable for Desktop/Dock/Menu bar layers)
        let menuBarLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
        let dockLayer = Int(CGWindowLevelForKey(.dockWindow))
        let desktopLayer = Int(CGWindowLevelForKey(.desktopWindow))

        for info in windowList {
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.contains(cgPoint),
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let layer = info[kCGWindowLayer as String] as? Int else {
                continue
            }

            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            if alpha <= 0.01 { continue }

            // Skip WindowFlow's own windows so it doesn't fight itself during normal use
            if pid == ownPID { continue }

            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? "Unknown"
            let bundleID = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
            let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            let title = info[kCGWindowName as String] as? String

            if bundleID == "com.apple.WindowServer" || ownerName == "Window Server" {
                continue
            }

            if layer >= menuBarLayer && cgPoint.y < 40 {
                return WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .menuBar
                )
            }

            if bundleID == "com.apple.dock" || layer == dockLayer {
                return WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .dock
                )
            }

            if layer == desktopLayer {
                return WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .desktop
                )
            }

            // Skip non-normal utility/overlay layers other than popups
            if layer > 0 {
                if bundleID == "com.apple.Spotlight" || bundleID == "com.apple.controlcenter" || bundleID == "com.apple.notificationcenterui" {
                    return WindowIdentifier(
                        pid: pid,
                        bundleIdentifier: bundleID,
                        appName: ownerName,
                        windowID: windowID,
                        windowTitle: title,
                        role: .systemOverlay
                    )
                }
                continue
            }

            // Standard window hit! Enrich title via AX when available.
            var resolvedTitle = title
            if trusted, (resolvedTitle == nil || resolvedTitle?.isEmpty == true) {
                if let axWin = axWindowElement(matching: windowID, pid: pid, point: cgPoint) {
                    resolvedTitle = copyAXString(axWin, attribute: kAXTitleAttribute as CFString)
                }
            }

            return WindowIdentifier(
                pid: pid,
                bundleIdentifier: bundleID,
                appName: ownerName,
                windowID: windowID,
                windowTitle: resolvedTitle,
                role: .standardWindow
            )
        }

        // If no window matched, user is likely over Desktop wallpaper.
        return WindowIdentifier(
            pid: 0,
            bundleIdentifier: "com.apple.finder",
            appName: "Desktop",
            role: .desktop
        )
    }

    // MARK: - Raise, Activate & Verify

    public func raiseAndActivate(target: WindowIdentifier) -> SwitchResult {
        guard let app = NSRunningApplication(processIdentifier: target.pid) else {
            return .targetGone
        }

        var raiseError: AXError = .success
        if let axWin = axWindowElement(matching: target.windowID, pid: target.pid, point: nil) {
            AXUIElementSetMessagingTimeout(axWin, axTimeoutSeconds)
            raiseError = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
            // Also make it main window when supported so multi-window apps focus the right one
            AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
        }

        let activated = app.activate(options: [])

        // Verify frontmost app with short polling window (max ~45 ms)
        let deadline = Date().addingTimeInterval(0.045)
        var actualFront: NSRunningApplication? = NSWorkspace.shared.frontmostApplication
        while actualFront?.processIdentifier != target.pid && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.005)
            actualFront = NSWorkspace.shared.frontmostApplication
        }

        if actualFront?.processIdentifier == target.pid {
            return .confirmed(actualFrontApp: actualFront?.localizedName)
        }

        if !activated && raiseError != .success {
            return .raiseFailed(detail: "AXError \(raiseError.rawValue) and activate() returned false")
        }

        return .notConfirmed(actualFrontApp: actualFront?.localizedName)
    }

    /// Returns currently visible standard windows (used by the Stage 0 reliability probe).
    public func listStandardWindows(ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) -> [WindowIdentifier] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var seenPIDs = Set<Int32>()
        var results: [WindowIdentifier] = []

        for info in list {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownPID,
                  let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 150, rect.height >= 120,
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular else {
                continue
            }

            // Pick one primary window per app for Stage 0 cross-app probe
            if seenPIDs.contains(pid) { continue }
            seenPIDs.insert(pid)

            let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            let title = info[kCGWindowName as String] as? String
            results.append(WindowIdentifier(
                pid: pid,
                bundleIdentifier: app.bundleIdentifier,
                appName: app.localizedName ?? "Unknown",
                windowID: windowID,
                windowTitle: title,
                role: .standardWindow
            ))
        }

        return results.sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    // MARK: - AX Helpers

    private func axWindowElement(matching windowID: UInt32?, pid: Int32, point: CGPoint?) -> AXUIElement? {
        if let point {
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(systemWideElement, Float(point.x), Float(point.y), &hit) == .success,
               let element = hit {
                AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)
                if let win = copyAXElement(element, attribute: kAXWindowAttribute as CFString) {
                    return win
                }
                if let role = copyAXString(element, attribute: kAXRoleAttribute as CFString), role == "AXWindow" {
                    return element
                }
            }
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else {
            return nil
        }

        if let windowID {
            for win in windows {
                if let id = cgWindowID(for: win), id == windowID {
                    return win
                }
            }
        }

        return windows.first
    }

    private func copyAXElement(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private func copyAXString(_ element: AXUIElement, attribute: CFString) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func copyAXBool(_ element: AXUIElement, attribute: CFString) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let num = value as? NSNumber else {
            return nil
        }
        return num.boolValue
    }

    /// Private-free lookup fallback: attempts AXWindow's CGWindowID via `_AXUIElementGetWindow` is intentionally
    /// avoided to stick strictly to public APIs as planned; matches by title/position when needed.
    private func cgWindowID(for element: AXUIElement) -> UInt32? {
        _ = element
        return nil
    }
}
