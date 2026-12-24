import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import os
import WindowFlowCore

/// Handles all Accessibility and CoreGraphics window inspection, raising, and verification
/// on a dedicated background serial queue with a short AX messaging timeout.
public final class WindowService: @unchecked Sendable {
    public let queue = DispatchQueue(label: "com.windowflow.window-service", qos: .userInteractive)
    private let axTimeoutSeconds: Float = 0.15
    private let systemWideElement: AXUIElement

    // Serial-queue-owned cache mapping capture tokens to resolved AXUIElements so
    // raiseAndActivate reuses the hovered element instead of doing a second hit test.
    private var nextTargetToken: UInt64 = 1
    private var capturedAXTargets: [UInt64: (key: String, element: AXUIElement)] = [:]

    public struct CapturedSnapshot: Sendable {
        public let snapshot: EnvironmentSnapshot
        public let targetBounds: WindowBounds?
        public let targetToken: UInt64?

        public init(snapshot: EnvironmentSnapshot, targetBounds: WindowBounds? = nil, targetToken: UInt64? = nil) {
            self.snapshot = snapshot
            self.targetBounds = targetBounds
            self.targetToken = targetToken
        }
    }

    public struct WindowTarget: Sendable {
        public let identifier: WindowIdentifier
        public let bounds: WindowBounds

        public init(identifier: WindowIdentifier, bounds: WindowBounds) {
            self.identifier = identifier
            self.bounds = bounds
        }
    }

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

    private static let cachedPrimaryDisplayHeight = OSAllocatedUnfairLock<CGFloat>(
        initialState: CGDisplayBounds(CGMainDisplayID()).height
    )

    // MARK: - Coordinate Conversion

    /// Refreshes the cached main display height (call on `NSApplication.didChangeScreenParametersNotification`).
    public static func refreshPrimaryDisplayHeight() {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        cachedPrimaryDisplayHeight.withLock { $0 = height }
    }

    /// Converts AppKit screen coordinates (bottom-left origin) to CG/AX coordinates (top-left origin).
    public static func cgPoint(fromAppKitScreenPoint point: NSPoint) -> CGPoint {
        let primaryHeight = cachedPrimaryDisplayHeight.withLock { $0 }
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
        captureSnapshotWithHandle(
            appKitPoint: appKitPoint,
            isPauseKeyHeld: isPauseKeyHeld,
            isMouseButtonDown: isMouseButtonDown,
            lastKeystrokeTime: lastKeystrokeTime,
            ownPID: ownPID
        ).snapshot
    }

    public func captureSnapshotWithHandle(
        appKitPoint: NSPoint,
        isPauseKeyHeld: Bool,
        isMouseButtonDown: Bool,
        lastKeystrokeTime: TimeInterval?,
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> CapturedSnapshot {
        let trusted = Self.isAccessibilityTrusted()
        let cgPoint = Self.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let pointer = PointerPoint(x: Double(cgPoint.x), y: Double(cgPoint.y))

        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontPID = frontApp?.processIdentifier
        let frontName = frontApp?.localizedName

        let windowList = copyOnScreenWindowInfo()
        let (busy, focusedWindow) = detectBusyState(windowList: windowList, frontPID: frontPID, trusted: trusted)
        let frontmostWindowKey = focusedWindow.flatMap { axWindow in
            frontPID.flatMap { pid in
                resolveWindowIdentityKey(forAXWindow: axWindow, pid: pid, windowList: windowList)
            }
        }
        let hit = findWindowDetailed(at: cgPoint, windowList: windowList, trusted: trusted, ownPID: ownPID)

        var token: UInt64?
        if let target = hit.window, let axElement = hit.axElement {
            token = storeCapturedAXElement(key: target.identityKey, element: axElement)
        }

        let snapshot = EnvironmentSnapshot(
            pointer: pointer,
            windowUnderPointer: hit.window,
            frontmostPID: frontPID,
            frontmostAppName: frontName,
            frontmostWindowKey: frontmostWindowKey,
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
        return CapturedSnapshot(snapshot: snapshot, targetBounds: hit.bounds, targetToken: token)
    }

    public func releaseCapturedTarget(token: UInt64?) {
        guard let token else { return }
        capturedAXTargets.removeValue(forKey: token)
    }

    private func storeCapturedAXElement(key: String, element: AXUIElement) -> UInt64 {
        let token = nextTargetToken
        nextTargetToken &+= 1
        if capturedAXTargets.count >= 4, let oldest = capturedAXTargets.keys.min() {
            capturedAXTargets.removeValue(forKey: oldest)
        }
        capturedAXTargets[token] = (key: key, element: element)
        return token
    }

    public func findWindowUnderPointer(
        appKitPoint: NSPoint,
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> WindowIdentifier? {
        let cgPoint = Self.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let windowList = copyOnScreenWindowInfo()
        return findWindowDetailed(
            at: cgPoint,
            windowList: windowList,
            trusted: Self.isAccessibilityTrusted(),
            ownPID: ownPID
        ).window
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
    ) -> (ObservedBusyState, AXUIElement?) {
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
            return (state, nil)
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
        let focusedWindow = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as CFString)
        if let focusedWindow {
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

        return (state, focusedWindow)
    }

    private func findWindowDetailed(
        at cgPoint: CGPoint,
        windowList: [[String: Any]],
        trusted: Bool,
        ownPID: Int32
    ) -> (window: WindowIdentifier?, bounds: WindowBounds?, axElement: AXUIElement?) {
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
                return (WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .menuBar
                ), nil, nil)
            }

            if bundleID == "com.apple.dock" || layer == dockLayer {
                return (WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .dock
                ), nil, nil)
            }

            if layer == desktopLayer {
                return (WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .desktop
                ), nil, nil)
            }

            // Skip non-normal utility/overlay layers other than popups
            if layer > 0 {
                if bundleID == "com.apple.Spotlight" || bundleID == "com.apple.controlcenter" || bundleID == "com.apple.notificationcenterui" {
                    return (WindowIdentifier(
                        pid: pid,
                        bundleIdentifier: bundleID,
                        appName: ownerName,
                        windowID: windowID,
                        windowTitle: title,
                        role: .systemOverlay
                    ), nil, nil)
                }
                continue
            }

            let cgBounds = WindowBounds(
                x: Double(rect.origin.x),
                y: Double(rect.origin.y),
                width: Double(rect.size.width),
                height: Double(rect.size.height)
            )

            // Resolve the exact AXUIElement once during snapshot capture so raiseAndActivate
            // does not need a second hit test or guess windows.first.
            var resolvedTitle = title
            var resolvedAXWindow: AXUIElement?
            if trusted {
                resolvedAXWindow = resolveAXWindow(
                    pid: pid,
                    bounds: cgBounds,
                    title: title,
                    point: cgPoint
                )
                if (resolvedTitle == nil || resolvedTitle?.isEmpty == true), let resolvedAXWindow {
                    resolvedTitle = copyAXString(resolvedAXWindow, attribute: kAXTitleAttribute as CFString)
                }
            }

            return (WindowIdentifier(
                pid: pid,
                bundleIdentifier: bundleID,
                appName: ownerName,
                windowID: windowID,
                windowTitle: resolvedTitle,
                role: .standardWindow
            ), cgBounds, resolvedAXWindow)
        }

        // If no window matched, user is likely over Desktop wallpaper.
        return (WindowIdentifier(
            pid: 0,
            bundleIdentifier: "com.apple.finder",
            appName: "Desktop",
            role: .desktop
        ), nil, nil)
    }

    // MARK: - Raise, Activate & Verify

    public func raiseAndActivate(
        target: WindowIdentifier,
        targetBounds: WindowBounds? = nil,
        targetToken: UInt64? = nil
    ) -> SwitchResult {
        let cachedAXWindow: AXUIElement?
        if let targetToken, let entry = capturedAXTargets.removeValue(forKey: targetToken), entry.key == target.identityKey {
            cachedAXWindow = entry.element
        } else {
            cachedAXWindow = nil
        }

        guard let app = NSRunningApplication(processIdentifier: target.pid) else {
            return .targetGone
        }

        let wasSameAppFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid

        guard let axWin = cachedAXWindow ?? resolveAXWindow(
            pid: target.pid,
            bounds: targetBounds,
            title: target.windowTitle,
            point: nil
        ) else {
            return .raiseFailed(detail: "Target AX window could not be uniquely matched")
        }

        AXUIElementSetMessagingTimeout(axWin, axTimeoutSeconds)
        let raiseError = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        // Also make it main window when supported so multi-window apps focus the right one
        AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)

        let activated = app.activate(options: [])

        // Verify frontmost app (and focused window when switching within the same app)
        let deadline = Date().addingTimeInterval(0.045)
        var actualFront: NSRunningApplication? = NSWorkspace.shared.frontmostApplication
        var verified = false

        while true {
            if actualFront?.processIdentifier == target.pid {
                if !wasSameAppFrontmost || isWindowFocused(axWin, pid: target.pid) {
                    verified = true
                    break
                }
            }
            if Date() >= deadline {
                break
            }
            Thread.sleep(forTimeInterval: 0.005)
            actualFront = NSWorkspace.shared.frontmostApplication
        }

        if verified {
            return .confirmed(actualFrontApp: actualFront?.localizedName)
        }

        if actualFront?.processIdentifier == target.pid && wasSameAppFrontmost {
            return .raiseFailed(detail: "Target window did not become focused (AXError \(raiseError.rawValue))")
        }

        if !activated && raiseError != .success {
            return .raiseFailed(detail: "AXError \(raiseError.rawValue) and activate() returned false")
        }

        return .notConfirmed(actualFrontApp: actualFront?.localizedName)
    }

    private func isWindowFocused(_ targetAXWindow: AXUIElement, pid: Int32) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)
        if let focused = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as CFString),
           CFEqual(focused, targetAXWindow) {
            return true
        }
        return copyAXBool(targetAXWindow, attribute: kAXMainAttribute as CFString) == true
    }

    /// Returns currently visible standard windows (used by the Stage 0 reliability probe).
    public func listStandardWindows(ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) -> [WindowIdentifier] {
        listStandardWindowTargets(ownPID: ownPID).map(\.identifier)
    }

    public func listStandardWindowTargets(ownPID: Int32 = ProcessInfo.processInfo.processIdentifier) -> [WindowTarget] {
        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        var seenPIDs = Set<Int32>()
        var results: [WindowTarget] = []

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
            let identifier = WindowIdentifier(
                pid: pid,
                bundleIdentifier: app.bundleIdentifier,
                appName: app.localizedName ?? "Unknown",
                windowID: windowID,
                windowTitle: title,
                role: .standardWindow
            )
            let bounds = WindowBounds(
                x: Double(rect.origin.x),
                y: Double(rect.origin.y),
                width: Double(rect.size.width),
                height: Double(rect.size.height)
            )
            results.append(WindowTarget(identifier: identifier, bounds: bounds))
        }

        return results.sorted { $0.identifier.appName.localizedCaseInsensitiveCompare($1.identifier.appName) == .orderedAscending }
    }

    // MARK: - AX Helpers

    private func resolveWindowIdentityKey(
        forAXWindow axWindow: AXUIElement,
        pid: Int32,
        windowList: [[String: Any]]
    ) -> String? {
        let axBounds = copyAXWindowBounds(axWindow)
        let axTitle = copyAXString(axWindow, attribute: kAXTitleAttribute as CFString)

        var candidates: [WindowMatchCandidate] = []
        var candidateWindowIDs: [UInt32] = []

        for info in windowList {
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                  let winPID = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, winPID == pid,
                  let winID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value else {
                continue
            }
            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            if alpha <= 0.01 { continue }

            let bounds: WindowBounds?
            if let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
               let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) {
                bounds = WindowBounds(
                    x: Double(rect.origin.x),
                    y: Double(rect.origin.y),
                    width: Double(rect.size.width),
                    height: Double(rect.size.height)
                )
            } else {
                bounds = nil
            }
            let title = info[kCGWindowName as String] as? String
            candidates.append(WindowMatchCandidate(
                index: candidates.count,
                pid: pid,
                bounds: bounds,
                title: title
            ))
            candidateWindowIDs.append(winID)
        }

        let query = WindowMatchQuery(pid: pid, bounds: axBounds, title: axTitle)
        guard let matchedIndex = WindowMatcher.bestMatchIndex(query: query, candidates: candidates) else {
            return nil
        }
        return "\(pid):\(candidateWindowIDs[matchedIndex])"
    }

    private func resolveAXWindow(
        pid: Int32,
        bounds: WindowBounds?,
        title: String?,
        point: CGPoint?
    ) -> AXUIElement? {
        if let point {
            var hit: AXUIElement?
            if AXUIElementCopyElementAtPosition(systemWideElement, Float(point.x), Float(point.y), &hit) == .success,
               let element = hit {
                AXUIElementSetMessagingTimeout(element, axTimeoutSeconds)
                let candidate: AXUIElement?
                if let win = copyAXElement(element, attribute: kAXWindowAttribute as CFString) {
                    candidate = win
                } else if let role = copyAXString(element, attribute: kAXRoleAttribute as CFString), role == "AXWindow" {
                    candidate = element
                } else {
                    candidate = nil
                }

                if let candidate {
                    AXUIElementSetMessagingTimeout(candidate, axTimeoutSeconds)
                    var hitPID: pid_t = 0
                    if AXUIElementGetPid(candidate, &hitPID) == .success, hitPID == pid {
                        let pointer = PointerPoint(x: Double(point.x), y: Double(point.y))
                        if let axBounds = copyAXWindowBounds(candidate) {
                            if axBounds.contains(pointer, tolerance: 4.0) {
                                return candidate
                            }
                        } else {
                            return candidate
                        }
                    }
                }
            }
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement], !windows.isEmpty else {
            return nil
        }

        var candidates: [WindowMatchCandidate] = []
        candidates.reserveCapacity(windows.count)
        for (idx, win) in windows.enumerated() {
            AXUIElementSetMessagingTimeout(win, axTimeoutSeconds)
            candidates.append(WindowMatchCandidate(
                index: idx,
                pid: pid,
                bounds: copyAXWindowBounds(win),
                title: copyAXString(win, attribute: kAXTitleAttribute as CFString)
            ))
        }

        let query = WindowMatchQuery(pid: pid, bounds: bounds, title: title)
        guard let matchedIndex = WindowMatcher.bestMatchIndex(query: query, candidates: candidates) else {
            return nil
        }
        return windows[matchedIndex]
    }

    private func copyAXWindowBounds(_ element: AXUIElement) -> WindowBounds? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posRef, let sizeRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(),
              CFGetTypeID(sizeRef) == AXValueGetTypeID() else {
            return nil
        }
        let posVal = posRef as! AXValue
        let sizeVal = sizeRef as! AXValue
        var origin = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal, .cgPoint, &origin),
              AXValueGetValue(sizeVal, .cgSize, &size) else {
            return nil
        }
        return WindowBounds(
            x: Double(origin.x),
            y: Double(origin.y),
            width: Double(size.width),
            height: Double(size.height)
        )
    }

    private func copyAXElement(_ element: AXUIElement, attribute: CFString) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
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
}
