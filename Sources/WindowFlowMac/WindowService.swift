import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import os
import WindowFlowCore

/// Handles all Accessibility and CoreGraphics window inspection, raising, and verification
/// on a dedicated background serial queue with a short AX messaging timeout.
/// `@unchecked Sendable`: mutable caches (`capturedAXTargets`, `lastCGWindowList`, `nextTargetToken`)
/// are accessed exclusively on `queue`, while `bundleIDCache` and `cachedPrimaryDisplayHeight` use
/// `OSAllocatedUnfairLock`. `systemWideElement` is immutable and thread-safe per AX docs.
public final class WindowService: @unchecked Sendable {
    public let queue = DispatchQueue(label: "com.windowflow.window-service", qos: .userInteractive)
    private let axTimeoutSeconds: Float = 0.15
    private let systemWideElement: AXUIElement

    private static let popUpMenuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))
    private static let mainMenuLayer = Int(CGWindowLevelForKey(.mainMenuWindow))
    private static let dockLayer = Int(CGWindowLevelForKey(.dockWindow))
    private static let desktopLayer = Int(CGWindowLevelForKey(.desktopWindow))

    // PID -> bundleIdentifier cache; evicted on NSWorkspace.didTerminateApplicationNotification.
    private let bundleIDCache = OSAllocatedUnfairLock<[Int32: String]>(initialState: [:])

    // Serial-queue-owned cache mapping capture tokens to resolved AXUIElements so
    // raiseAndActivate reuses the hovered element instead of doing a second hit test.
    private var nextTargetToken: UInt64 = 1
    private var capturedAXTargets: [UInt64: (key: String, element: AXUIElement)] = [:]
    private var lastCGWindowList: (frontPID: Int32, list: [[String: Any]])?

    public struct CoreGraphicsInspection: Sendable {
        public let window: WindowIdentifier?
        public let bounds: WindowBounds?
        public let cgPoint: PointerPoint
        public let isMenuOpen: Bool
        public let isSpotlightOpen: Bool
        public let isMissionControlActive: Bool
        public let frontmostPID: Int32?
        public let frontmostAppName: String?

        public init(
            window: WindowIdentifier?,
            bounds: WindowBounds?,
            cgPoint: PointerPoint,
            isMenuOpen: Bool,
            isSpotlightOpen: Bool,
            isMissionControlActive: Bool,
            frontmostPID: Int32?,
            frontmostAppName: String?
        ) {
            self.window = window
            self.bounds = bounds
            self.cgPoint = cgPoint
            self.isMenuOpen = isMenuOpen
            self.isSpotlightOpen = isSpotlightOpen
            self.isMissionControlActive = isMissionControlActive
            self.frontmostPID = frontmostPID
            self.frontmostAppName = frontmostAppName
        }
    }

    public struct AccessibilityInspection: Sendable {
        public let stageInput: AccessibilityStageInput
        public let resolvedTitle: String?
        public let targetToken: UInt64?

        public init(stageInput: AccessibilityStageInput, resolvedTitle: String?, targetToken: UInt64?) {
            self.stageInput = stageInput
            self.resolvedTitle = resolvedTitle
            self.targetToken = targetToken
        }
    }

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

    public func evictCachedPID(_ pid: Int32) {
        bundleIDCache.withLock { _ = $0.removeValue(forKey: pid) }
    }

    private func bundleIdentifier(for pid: Int32) -> String? {
        guard pid > 0 else { return nil }
        if let cached = bundleIDCache.withLock({ $0[pid] }) {
            return cached.isEmpty ? nil : cached
        }
        let resolved = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        bundleIDCache.withLock { $0[pid] = resolved ?? "" }
        return resolved
    }

    // MARK: - Staged Snapshot & Busy-State Detection

    /// Stage B (CoreGraphics only, 0 AX IPC): Single front-to-back pass over on-screen windows.
    public func inspectCoreGraphics(
        appKitPoint: NSPoint,
        checkMenuGuard: Bool,
        ownPID: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> CoreGraphicsInspection {
        let cgPoint = Self.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let pointer = PointerPoint(x: Double(cgPoint.x), y: Double(cgPoint.y))
        let frontApp = NSWorkspace.shared.frontmostApplication
        let frontPID = frontApp?.processIdentifier
        let frontName = frontApp?.localizedName

        let windowList = copyOnScreenWindowInfo()
        let result = scanWindowList(
            at: cgPoint,
            windowList: windowList,
            checkMenuGuard: checkMenuGuard,
            ownPID: ownPID
        )

        if let frontPID, result.window?.pid == frontPID {
            lastCGWindowList = (frontPID: frontPID, list: windowList)
        } else {
            lastCGWindowList = nil
        }

        return CoreGraphicsInspection(
            window: result.window,
            bounds: result.bounds,
            cgPoint: pointer,
            isMenuOpen: result.isMenuOpen,
            isSpotlightOpen: result.isSpotlightOpen,
            isMissionControlActive: result.isMissionControlActive,
            frontmostPID: frontPID,
            frontmostAppName: frontName
        )
    }

    /// Stage C (Accessibility): Only runs guards that are enabled, resolves the hovered AXUIElement
    /// once, and fetches window titles lazily (only when `windowID == nil` or `fetchTitle == true`).
    public func inspectAccessibility(
        target: WindowIdentifier,
        targetBounds: WindowBounds?,
        cgPoint: PointerPoint,
        frontmostPID: Int32?,
        menuGuardEnabled: Bool,
        pauseInFullScreen: Bool,
        fetchTitle: Bool
    ) -> AccessibilityInspection {
        var isMenuOpen = false
        var isDialogOpen = false
        var isFrontmostFullScreen = false
        var frontmostWindowKey: String?

        let isSameAppAsFrontmost = (frontmostPID != nil && target.pid == frontmostPID)
        let needFrontAppAX = (frontmostPID != nil) && (menuGuardEnabled || pauseInFullScreen || isSameAppAsFrontmost)

        if needFrontAppAX, let frontPID = frontmostPID {
            let appElement = AXUIElementCreateApplication(frontPID)
            AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

            if menuGuardEnabled,
               let focusedElement = copyAXElement(appElement, attribute: kAXFocusedUIElementAttribute as CFString) {
                AXUIElementSetMessagingTimeout(focusedElement, axTimeoutSeconds)
                if let role = copyAXString(focusedElement, attribute: kAXRoleAttribute as CFString),
                   role == "AXMenu" || role == "AXMenuItem" || role == "AXMenuBarItem" {
                    isMenuOpen = true
                }
            }

            if menuGuardEnabled || pauseInFullScreen || isSameAppAsFrontmost,
               let focusedWindow = copyAXElement(appElement, attribute: kAXFocusedWindowAttribute as CFString) {
                AXUIElementSetMessagingTimeout(focusedWindow, axTimeoutSeconds)
                if menuGuardEnabled,
                   let subrole = copyAXString(focusedWindow, attribute: kAXSubroleAttribute as CFString),
                   subrole == "AXDialog" || subrole == "AXSystemDialog" || subrole == "AXSheet" {
                    isDialogOpen = true
                }
                if pauseInFullScreen,
                   let fullScreen = copyAXBool(focusedWindow, attribute: "AXFullScreen" as CFString), fullScreen {
                    isFrontmostFullScreen = true
                }
                if isSameAppAsFrontmost {
                    let windowList: [[String: Any]]
                    if let cached = lastCGWindowList, cached.frontPID == frontPID {
                        windowList = cached.list
                        lastCGWindowList = nil
                    } else {
                        windowList = copyOnScreenWindowInfo()
                    }
                    frontmostWindowKey = resolveWindowIdentityKey(
                        forAXWindow: focusedWindow,
                        pid: frontPID,
                        windowList: windowList
                    )
                }
            }
        }

        // Resolve the hovered AXUIElement once so raiseAndActivate skips a second hit test.
        let axWindow = resolveAXWindow(
            pid: target.pid,
            bounds: targetBounds,
            title: target.windowTitle,
            point: CGPoint(x: cgPoint.x, y: cgPoint.y)
        )

        var resolvedTitle = target.windowTitle
        let needsTitle = (target.windowID == nil || fetchTitle)
        if needsTitle, (resolvedTitle == nil || resolvedTitle?.isEmpty == true), let axWindow {
            resolvedTitle = copyAXString(axWindow, attribute: kAXTitleAttribute as CFString)
        }

        var token: UInt64?
        if let axWindow {
            var enriched = target
            enriched.windowTitle = resolvedTitle
            token = storeCapturedAXElement(key: enriched.identityKey, element: axWindow)
        }

        return AccessibilityInspection(
            stageInput: AccessibilityStageInput(
                isMenuOpen: isMenuOpen,
                isDialogOpen: isDialogOpen,
                isFrontmostFullScreen: isFrontmostFullScreen,
                frontmostWindowKey: frontmostWindowKey
            ),
            resolvedTitle: resolvedTitle,
            targetToken: token
        )
    }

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
        let cgScan = scanWindowList(at: cgPoint, windowList: windowList, checkMenuGuard: true, ownPID: ownPID)

        var target = cgScan.window
        var isMenuOpen = cgScan.isMenuOpen
        var isDialogOpen = false
        var isFrontmostFullScreen = false
        var frontmostWindowKey: String?
        var token: UInt64?

        if trusted, let hitTarget = target, !hitTarget.isSystemSurface {
            let ax = inspectAccessibility(
                target: hitTarget,
                targetBounds: cgScan.bounds,
                cgPoint: pointer,
                frontmostPID: frontPID,
                menuGuardEnabled: true,
                pauseInFullScreen: true,
                fetchTitle: false
            )
            isMenuOpen = isMenuOpen || ax.stageInput.isMenuOpen
            isDialogOpen = ax.stageInput.isDialogOpen
            isFrontmostFullScreen = ax.stageInput.isFrontmostFullScreen
            frontmostWindowKey = ax.stageInput.frontmostWindowKey
            if let title = ax.resolvedTitle {
                target?.windowTitle = title
            }
            token = ax.targetToken
        }

        let snapshot = EnvironmentSnapshot(
            pointer: pointer,
            windowUnderPointer: target,
            frontmostPID: frontPID,
            frontmostAppName: frontName,
            frontmostWindowKey: frontmostWindowKey,
            isPauseKeyHeld: isPauseKeyHeld,
            isMouseButtonDown: isMouseButtonDown,
            lastKeystrokeTime: lastKeystrokeTime,
            isMenuOpen: isMenuOpen,
            isSpotlightOpen: cgScan.isSpotlightOpen,
            isMissionControlActive: cgScan.isMissionControlActive,
            isDialogOpen: isDialogOpen,
            isFrontmostFullScreen: isFrontmostFullScreen,
            accessibilityTrusted: trusted
        )
        return CapturedSnapshot(snapshot: snapshot, targetBounds: cgScan.bounds, targetToken: token)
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
        return scanWindowList(
            at: cgPoint,
            windowList: windowList,
            checkMenuGuard: false,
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

    /// Single front-to-back pass over `windowList`:
    /// - Filters cheaply by layer/alpha/bounds/ownerName before resolving bundle IDs.
    /// - Detects CG-only busy states (popUpMenu, Spotlight, Mission Control) when requested.
    /// - Identifies the top-most window under `cgPoint`.
    private func scanWindowList(
        at cgPoint: CGPoint,
        windowList: [[String: Any]],
        checkMenuGuard: Bool,
        ownPID: Int32
    ) -> (
        window: WindowIdentifier?,
        bounds: WindowBounds?,
        isMenuOpen: Bool,
        isSpotlightOpen: Bool,
        isMissionControlActive: Bool
    ) {
        var foundWindow: WindowIdentifier?
        var foundBounds: WindowBounds?
        var isMenuOpen = false
        var isSpotlightOpen = false
        var isMissionControlActive = false

        for info in windowList {
            guard let layer = info[kCGWindowLayer as String] as? Int else {
                continue
            }

            // Once we've matched the top-most window and exited elevated overlay layers,
            // no lower window can be a popup menu, Spotlight, Mission Control, or pointer target.
            if foundWindow != nil && layer <= 0 {
                break
            }

            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value ?? 0
            let ownerName = (info[kCGWindowOwnerName as String] as? String) ?? "Unknown"

            // Cheap CG-only busy-state checks (avoid bundleID lookup unless layer/owner matches).
            if checkMenuGuard && layer > 0 {
                if !isMenuOpen && layer == Self.popUpMenuLayer,
                   let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                   let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                   rect.width > 20, rect.height > 20 {
                    isMenuOpen = true
                }

                if !isSpotlightOpen && ownerName == "Spotlight",
                   let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                   let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                   rect.width > 200, rect.height > 40 {
                    isSpotlightOpen = true
                }

                if !isMissionControlActive && layer >= 18 && layer <= 20,
                   let name = info[kCGWindowName as String] as? String, !name.isEmpty,
                   let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                   let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                   rect.width > 300, rect.height > 300,
                   bundleIdentifier(for: pid) == "com.apple.dock" {
                    isMissionControlActive = true
                }
            }

            if foundWindow != nil { continue }
            if pid == 0 || pid == ownPID { continue }

            let alpha = (info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1.0
            if alpha <= 0.01 { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.contains(cgPoint) else {
                continue
            }

            if ownerName == "Window Server" { continue }

            let bundleID = bundleIdentifier(for: pid)
            if bundleID == "com.apple.WindowServer" { continue }

            let windowID = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value
            let title = info[kCGWindowName as String] as? String

            if layer >= Self.mainMenuLayer && cgPoint.y < 40 {
                foundWindow = WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .menuBar
                )
            } else if bundleID == "com.apple.dock" || layer == Self.dockLayer {
                foundWindow = WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .dock
                )
            } else if layer == Self.desktopLayer {
                foundWindow = WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .desktop
                )
            } else if layer > 0 {
                if bundleID == "com.apple.Spotlight" ||
                   bundleID == "com.apple.controlcenter" ||
                   bundleID == "com.apple.notificationcenterui" {
                    foundWindow = WindowIdentifier(
                        pid: pid,
                        bundleIdentifier: bundleID,
                        appName: ownerName,
                        windowID: windowID,
                        windowTitle: title,
                        role: .systemOverlay
                    )
                }
                continue
            } else {
                foundWindow = WindowIdentifier(
                    pid: pid,
                    bundleIdentifier: bundleID,
                    appName: ownerName,
                    windowID: windowID,
                    windowTitle: title,
                    role: .standardWindow
                )
                foundBounds = WindowBounds(
                    x: Double(rect.origin.x),
                    y: Double(rect.origin.y),
                    width: Double(rect.size.width),
                    height: Double(rect.size.height)
                )
            }

            if !checkMenuGuard || layer <= 0 {
                break
            }
        }

        if foundWindow == nil {
            foundWindow = WindowIdentifier(
                pid: 0,
                bundleIdentifier: "com.apple.finder",
                appName: "Desktop",
                role: .desktop
            )
        }

        return (foundWindow, foundBounds, isMenuOpen, isSpotlightOpen, isMissionControlActive)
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

        var lookupDetail: String?
        let axWin: AXUIElement
        if let cachedAXWindow {
            axWin = cachedAXWindow
        } else {
            let lookup = resolveAXWindowDetailed(
                pid: target.pid,
                bounds: targetBounds,
                title: target.windowTitle,
                point: nil
            )
            guard let resolved = lookup.element else {
                lookupDetail = lookup.failureDetail ?? "Target AX window could not be uniquely matched"
                return .raiseFailed(detail: lookupDetail!)
            }
            axWin = resolved
        }

        AXUIElementSetMessagingTimeout(axWin, axTimeoutSeconds)
        let raiseError = AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
        if raiseError == .invalidUIElement {
            return .targetGone
        }
        // Also make it main window when supported so multi-window apps focus the right one
        let mainError = AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)

        // Only call app.activate() when switching from another app; calling it when the app
        // is already frontmost is unnecessary and can disturb window z-order.
        let activated = wasSameAppFrontmost ? true : app.activate(options: [])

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

        let axDetail = "AXRaise=\(Self.describeAXError(raiseError)), kAXMain=\(Self.describeAXError(mainError))"
        if actualFront?.processIdentifier == target.pid && wasSameAppFrontmost {
            return .raiseFailed(detail: "Target window did not become focused (\(axDetail))")
        }

        if !activated && raiseError != .success {
            return .raiseFailed(detail: "\(axDetail), activate() returned false")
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

        var candidates: [WindowMatchCandidate] = []
        var candidateWindowIDs: [UInt32] = []
        var hasAnyCGTitle = false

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
            if let title, !title.isEmpty {
                hasAnyCGTitle = true
            }
            candidates.append(WindowMatchCandidate(
                index: candidates.count,
                pid: pid,
                bounds: bounds,
                title: title
            ))
            candidateWindowIDs.append(winID)
        }

        // Try bounds-only match first to avoid an unnecessary kAXTitleAttribute IPC call.
        let boundsOnlyQuery = WindowMatchQuery(pid: pid, bounds: axBounds, title: nil)
        if let matchedIndex = WindowMatcher.bestMatchIndex(query: boundsOnlyQuery, candidates: candidates) {
            return "\(pid):\(candidateWindowIDs[matchedIndex])"
        }

        guard hasAnyCGTitle else { return nil }
        let axTitle = copyAXString(axWindow, attribute: kAXTitleAttribute as CFString)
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
        resolveAXWindowDetailed(pid: pid, bounds: bounds, title: title, point: point).element
    }

    private func resolveAXWindowDetailed(
        pid: Int32,
        bounds: WindowBounds?,
        title: String?,
        point: CGPoint?
    ) -> (element: AXUIElement?, failureDetail: String?) {
        var hitErrorDetail: String?
        if let point {
            var hit: AXUIElement?
            let hitError = AXUIElementCopyElementAtPosition(systemWideElement, Float(point.x), Float(point.y), &hit)
            if hitError == .apiDisabled {
                return (nil, "AXElementAtPosition=\(Self.describeAXError(hitError))")
            }
            if hitError != .success {
                hitErrorDetail = "AXElementAtPosition=\(Self.describeAXError(hitError))"
            } else if let element = hit {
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
                                return (candidate, nil)
                            }
                        } else {
                            return (candidate, nil)
                        }
                    }
                }
            }
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, axTimeoutSeconds)

        var value: CFTypeRef?
        let windowsError = AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value)
        guard windowsError == .success else {
            let detail = "kAXWindows=\(Self.describeAXError(windowsError))"
            return (nil, hitErrorDetail.map { "\($0); \(detail)" } ?? detail)
        }
        guard let windows = value as? [AXUIElement], !windows.isEmpty else {
            let detail = "app exposed no AX windows"
            return (nil, hitErrorDetail.map { "\($0); \(detail)" } ?? detail)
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
            let detail = "ambiguous AX window match (\(windows.count) candidates)"
            return (nil, hitErrorDetail.map { "\($0); \(detail)" } ?? detail)
        }
        return (windows[matchedIndex], nil)
    }

    private static func describeAXError(_ error: AXError) -> String {
        let name: String
        switch error {
        case .success: name = "success"
        case .failure: name = "failure"
        case .illegalArgument: name = "illegalArgument"
        case .invalidUIElement: name = "invalidUIElement"
        case .invalidUIElementObserver: name = "invalidUIElementObserver"
        case .cannotComplete: name = "cannotComplete"
        case .attributeUnsupported: name = "attributeUnsupported"
        case .actionUnsupported: name = "actionUnsupported"
        case .notificationUnsupported: name = "notificationUnsupported"
        case .notImplemented: name = "notImplemented"
        case .notificationAlreadyRegistered: name = "notificationAlreadyRegistered"
        case .notificationNotRegistered: name = "notificationNotRegistered"
        case .apiDisabled: name = "apiDisabled"
        case .noValue: name = "noValue"
        case .parameterizedAttributeUnsupported: name = "parameterizedAttributeUnsupported"
        case .notEnoughPrecision: name = "notEnoughPrecision"
        @unknown default: name = "unknown"
        }
        return "\(name) (\(error.rawValue))"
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
