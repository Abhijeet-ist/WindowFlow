import Foundation

public struct PointerPoint: Equatable, Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: PointerPoint) -> Double {
        distanceSquared(to: other).squareRoot()
    }

    public func distanceSquared(to other: PointerPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return dx * dx + dy * dy
    }
}

public enum WindowRoleKind: String, Equatable, Hashable, Sendable, Codable {
    case standardWindow
    case desktop
    case dock
    case menuBar
    case systemOverlay
    case unknown
}

public struct WindowIdentifier: Equatable, Hashable, Sendable, Codable {
    public var pid: Int32
    public var bundleIdentifier: String?
    public var appName: String
    public var windowID: UInt32?
    public var windowTitle: String?
    public var role: WindowRoleKind

    public init(
        pid: Int32,
        bundleIdentifier: String?,
        appName: String,
        windowID: UInt32? = nil,
        windowTitle: String? = nil,
        role: WindowRoleKind = .standardWindow
    ) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.windowID = windowID
        self.windowTitle = windowTitle
        self.role = role
    }

    /// Stable key to tell whether the pointer moved to a different window.
    public var identityKey: String {
        if let windowID {
            return "\(pid):\(windowID)"
        }
        return "\(pid):\(windowTitle ?? "<untitled>")"
    }

    /// Matches rules by bundle ID first, falling back to app name.
    public var ruleKey: String {
        if let bundleIdentifier, !bundleIdentifier.isEmpty {
            return bundleIdentifier
        }
        return appName
    }

    public var isSystemSurface: Bool {
        switch role {
        case .desktop, .dock, .menuBar, .systemOverlay:
            return true
        case .standardWindow, .unknown:
            return false
        }
    }
}

public enum PauseModifierKey: String, CaseIterable, Equatable, Hashable, Sendable, Codable, Identifiable {
    case none
    case option
    case control
    case shift
    case command

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .none: return "None"
        case .option: return "Option (⌥)"
        case .control: return "Control (⌃)"
        case .shift: return "Shift (⇧)"
        case .command: return "Command (⌘)"
        }
    }
}

public enum DelayPreset: String, CaseIterable, Equatable, Hashable, Sendable, Codable, Identifiable {
    case instant
    case balanced
    case calm

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .instant: return "Instant"
        case .balanced: return "Balanced"
        case .calm: return "Calm"
        }
    }

    public var summary: String {
        switch self {
        case .instant: return "40 ms delay · snappy switching"
        case .balanced: return "100 ms delay · recommended default"
        case .calm: return "220 ms delay · extra protection"
        }
    }

    public var delayMs: Int {
        switch self {
        case .instant: return 40
        case .balanced: return 100
        case .calm: return 220
        }
    }

    public var typingQuietMs: Int {
        switch self {
        case .instant: return 350
        case .balanced: return 500
        case .calm: return 750
        }
    }
}

public struct AppRule: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String { key }
    public var key: String
    public var appName: String
    public var excluded: Bool
    /// Optional custom hover delay in milliseconds for this app.
    public var customDelayMs: Int?

    public init(
        key: String,
        appName: String,
        excluded: Bool = false,
        customDelayMs: Int? = nil
    ) {
        self.key = key
        self.appName = appName
        self.excluded = excluded
        self.customDelayMs = customDelayMs
    }
}

public struct WindowFlowSettings: Equatable, Sendable, Codable {
    public static let currentSchemaVersion = 1

    public var schemaVersion: Int
    public var enabled: Bool
    /// If non-nil and in the future relative to current time, hover switching is paused.
    public var pausedUntil: Date?
    public var hoverDelayMs: Int
    public var movementThresholdPoints: Double
    public var typingQuietMs: Int
    public var pauseKey: PauseModifierKey
    public var pauseInFullScreen: Bool
    public var typingGuardEnabled: Bool
    public var menuGuardEnabled: Bool
    public var dragGuardEnabled: Bool
    public var respectKeyboardSwitching: Bool
    public var launchAtLogin: Bool
    public var hasCompletedOnboarding: Bool
    public var appRules: [AppRule]

    public init(
        schemaVersion: Int = WindowFlowSettings.currentSchemaVersion,
        enabled: Bool = true,
        pausedUntil: Date? = nil,
        hoverDelayMs: Int = 100,
        movementThresholdPoints: Double = 3.0,
        typingQuietMs: Int = 500,
        pauseKey: PauseModifierKey = .option,
        pauseInFullScreen: Bool = true,
        typingGuardEnabled: Bool = true,
        menuGuardEnabled: Bool = true,
        dragGuardEnabled: Bool = true,
        respectKeyboardSwitching: Bool = true,
        launchAtLogin: Bool = false,
        hasCompletedOnboarding: Bool = false,
        appRules: [AppRule] = []
    ) {
        self.schemaVersion = schemaVersion
        self.enabled = enabled
        self.pausedUntil = pausedUntil
        self.hoverDelayMs = hoverDelayMs
        self.movementThresholdPoints = movementThresholdPoints
        self.typingQuietMs = typingQuietMs
        self.pauseKey = pauseKey
        self.pauseInFullScreen = pauseInFullScreen
        self.typingGuardEnabled = typingGuardEnabled
        self.menuGuardEnabled = menuGuardEnabled
        self.dragGuardEnabled = dragGuardEnabled
        self.respectKeyboardSwitching = respectKeyboardSwitching
        self.launchAtLogin = launchAtLogin
        self.hasCompletedOnboarding = hasCompletedOnboarding
        self.appRules = appRules
    }

    public mutating func apply(preset: DelayPreset) {
        hoverDelayMs = preset.delayMs
        typingQuietMs = preset.typingQuietMs
    }

    public var matchingPreset: DelayPreset? {
        DelayPreset.allCases.first {
            $0.delayMs == hoverDelayMs && $0.typingQuietMs == typingQuietMs
        }
    }

    public func rule(for window: WindowIdentifier) -> AppRule? {
        if let bundle = window.bundleIdentifier, !bundle.isEmpty,
           let match = appRules.first(where: { $0.key == bundle }) {
            return match
        }
        return appRules.first(where: { $0.key == window.appName })
    }

    public mutating func upsertRule(_ rule: AppRule) {
        if let idx = appRules.firstIndex(where: { $0.key == rule.key }) {
            appRules[idx] = rule
        } else {
            appRules.append(rule)
        }
        appRules.sort { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
    }

    public mutating func removeRule(key: String) {
        appRules.removeAll { $0.key == key }
    }

    public func isPaused(at now: Date) -> Bool {
        if !enabled { return true }
        if let pausedUntil, pausedUntil > now { return true }
        return false
    }

    /// Seconds remaining until a timed pause expires, or `nil` if manually disabled or not paused.
    public func remainingPauseInterval(at now: Date) -> TimeInterval? {
        guard enabled, let pausedUntil, pausedUntil > now else { return nil }
        return pausedUntil.timeIntervalSince(now)
    }

    /// Shortest delay (in ms) that could trigger a switch, accounting for non-excluded per-app custom delays.
    public var initialDwellDelayMs: Int {
        let global = max(0, hoverDelayMs)
        let shortestCustom = appRules
            .lazy
            .filter { !$0.excluded }
            .compactMap(\.customDelayMs)
            .map { max(0, $0) }
            .min()
        guard let shortestCustom else { return global }
        return min(global, shortestCustom)
    }
}

public enum BusyReason: String, Equatable, Hashable, Sendable, Codable {
    case mouseButtonDown
    case menuOpen
    case spotlightOpen
    case missionControlActive
    case dialogOpen
    case fullScreenActive
}

public struct WindowBounds: Equatable, Hashable, Sendable, Codable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public func contains(_ point: PointerPoint, tolerance: Double = 0) -> Bool {
        point.x >= x - tolerance &&
        point.x <= x + width + tolerance &&
        point.y >= y - tolerance &&
        point.y <= y + height + tolerance
    }

    public func approximatelyEquals(_ other: WindowBounds, tolerance: Double = 2.0) -> Bool {
        abs(x - other.x) <= tolerance &&
        abs(y - other.y) <= tolerance &&
        abs(width - other.width) <= tolerance &&
        abs(height - other.height) <= tolerance
    }
}

public struct WindowMatchQuery: Equatable, Sendable {
    public var pid: Int32
    public var bounds: WindowBounds?
    public var title: String?

    public init(pid: Int32, bounds: WindowBounds?, title: String?) {
        self.pid = pid
        self.bounds = bounds
        self.title = title
    }
}

public struct WindowMatchCandidate: Equatable, Sendable {
    public var index: Int
    public var pid: Int32
    public var bounds: WindowBounds?
    public var title: String?

    public init(index: Int, pid: Int32, bounds: WindowBounds?, title: String?) {
        self.index = index
        self.pid = pid
        self.bounds = bounds
        self.title = title
    }
}

/// Public-API window matcher used to correlate CoreGraphics and Accessibility windows
/// by PID, position, size, and title. Returns `nil` when ambiguous — never falls back to `first`.
public enum WindowMatcher {
    public static func bestMatchIndex(
        query: WindowMatchQuery,
        candidates: [WindowMatchCandidate],
        tolerance: Double = 2.0
    ) -> Int? {
        let samePID = candidates.filter { $0.pid == query.pid }
        guard !samePID.isEmpty else { return nil }

        let normalizedTitle = query.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTitle = normalizedTitle.map { !$0.isEmpty } ?? false

        if let targetBounds = query.bounds {
            let boundsMatches = samePID.filter { candidate in
                candidate.bounds?.approximatelyEquals(targetBounds, tolerance: tolerance) == true
            }
            if boundsMatches.count == 1 {
                return boundsMatches[0].index
            }
            if boundsMatches.count > 1 {
                if hasTitle, let title = normalizedTitle {
                    let exactTitle = boundsMatches.filter {
                        $0.title?.trimmingCharacters(in: .whitespacesAndNewlines) == title
                    }
                    if exactTitle.count == 1 {
                        return exactTitle[0].index
                    }
                }
                return nil
            }
        }

        if hasTitle, let title = normalizedTitle {
            let titleMatches = samePID.filter {
                $0.title?.trimmingCharacters(in: .whitespacesAndNewlines) == title
            }
            if titleMatches.count == 1 {
                return titleMatches[0].index
            }
        }

        if query.bounds == nil && samePID.count == 1 {
            return samePID[0].index
        }

        return nil
    }
}

public struct EnvironmentSnapshot: Equatable, Sendable {
    public var pointer: PointerPoint
    public var windowUnderPointer: WindowIdentifier?
    public var frontmostPID: Int32?
    public var frontmostAppName: String?
    public var frontmostWindowKey: String?
    public var isPauseKeyHeld: Bool
    public var isMouseButtonDown: Bool
    public var lastKeystrokeTime: TimeInterval?
    public var isMenuOpen: Bool
    public var isSpotlightOpen: Bool
    public var isMissionControlActive: Bool
    public var isDialogOpen: Bool
    public var isFrontmostFullScreen: Bool
    public var accessibilityTrusted: Bool

    public init(
        pointer: PointerPoint,
        windowUnderPointer: WindowIdentifier?,
        frontmostPID: Int32? = nil,
        frontmostAppName: String? = nil,
        frontmostWindowKey: String? = nil,
        isPauseKeyHeld: Bool = false,
        isMouseButtonDown: Bool = false,
        lastKeystrokeTime: TimeInterval? = nil,
        isMenuOpen: Bool = false,
        isSpotlightOpen: Bool = false,
        isMissionControlActive: Bool = false,
        isDialogOpen: Bool = false,
        isFrontmostFullScreen: Bool = false,
        accessibilityTrusted: Bool = true
    ) {
        self.pointer = pointer
        self.windowUnderPointer = windowUnderPointer
        self.frontmostPID = frontmostPID
        self.frontmostAppName = frontmostAppName
        self.frontmostWindowKey = frontmostWindowKey
        self.isPauseKeyHeld = isPauseKeyHeld
        self.isMouseButtonDown = isMouseButtonDown
        self.lastKeystrokeTime = lastKeystrokeTime
        self.isMenuOpen = isMenuOpen
        self.isSpotlightOpen = isSpotlightOpen
        self.isMissionControlActive = isMissionControlActive
        self.isDialogOpen = isDialogOpen
        self.isFrontmostFullScreen = isFrontmostFullScreen
        self.accessibilityTrusted = accessibilityTrusted
    }
}

public enum DecisionOutcome: String, Equatable, Hashable, Sendable, Codable {
    case switched
    case skipped
    case waiting
    case failed
}

public enum DecisionReason: Equatable, Hashable, Sendable, Codable {
    case disabled
    case pausedUntil(Date)
    case pauseKeyHeld
    case accessibilityMissing
    case dragInProgress
    case menuOpen
    case spotlightOpen
    case missionControlActive
    case dialogOpen
    case fullScreenPaused
    case typingGuardActive(remainingMs: Int)
    case noWindowUnderPointer
    case ignoredSystemSurface(WindowRoleKind)
    case sameWindow
    case alreadyFrontmost
    case keyboardSwitchProtected
    case appExcluded(String)
    case waitingForAppDelay(remainingMs: Int, targetDelayMs: Int)
    case switchSucceeded(addedLatencyMs: Double)
    case activationNotConfirmed(expectedApp: String, actualFrontApp: String?)
    case raiseFailed(detail: String)
    case targetWindowGone

    public var summary: String {
        switch self {
        case .disabled:
            return "WindowFlow is turned off"
        case .pausedUntil(let date):
            return "Paused until \(date.formatted(date: .omitted, time: .shortened))"
        case .pauseKeyHeld:
            return "Pause key is held"
        case .accessibilityMissing:
            return "Accessibility permission is missing"
        case .dragInProgress:
            return "Drag guard: mouse button is down"
        case .menuOpen:
            return "Menu guard: a menu or popup is open"
        case .spotlightOpen:
            return "Menu guard: Spotlight is active"
        case .missionControlActive:
            return "Menu guard: Mission Control is active"
        case .dialogOpen:
            return "Menu guard: a dialog or sheet is open"
        case .fullScreenPaused:
            return "Paused while frontmost app is full screen"
        case .typingGuardActive(let remainingMs):
            return "Typing guard: active typing (\(remainingMs) ms left)"
        case .noWindowUnderPointer:
            return "No window found under pointer"
        case .ignoredSystemSurface(let role):
            switch role {
            case .desktop: return "Ignored system surface: Desktop"
            case .dock: return "Ignored system surface: Dock"
            case .menuBar: return "Ignored system surface: Menu bar"
            case .systemOverlay: return "Ignored system surface: System overlay"
            case .standardWindow, .unknown: return "Ignored surface"
            }
        case .sameWindow:
            return "Pointer is still in the same window"
        case .alreadyFrontmost:
            return "Target window is already frontmost"
        case .keyboardSwitchProtected:
            return "Respecting keyboard switch (Cmd-Tab) until pointer enters another window"
        case .appExcluded(let appName):
            return "Excluded by app rule: \(appName)"
        case .waitingForAppDelay(let remainingMs, let targetDelayMs):
            return "Waiting for app delay (\(remainingMs) ms left of \(targetDelayMs) ms)"
        case .switchSucceeded(let addedLatencyMs):
            return String(format: "Switched and confirmed (+%.1f ms over delay)", addedLatencyMs)
        case .activationNotConfirmed(let expected, let actual):
            if let actual {
                return "Activation not confirmed: expected \(expected), frontmost is \(actual)"
            }
            return "Activation not confirmed: expected \(expected), frontmost unknown"
        case .raiseFailed(let detail):
            return "Raise failed: \(detail)"
        case .targetWindowGone:
            return "Target window disappeared before switch"
        }
    }

    public var category: String {
        switch self {
        case .disabled, .pausedUntil, .pauseKeyHeld, .accessibilityMissing:
            return "State"
        case .dragInProgress:
            return "Drag Guard"
        case .menuOpen, .spotlightOpen, .missionControlActive, .dialogOpen:
            return "Menu Guard"
        case .fullScreenPaused:
            return "Full Screen"
        case .typingGuardActive:
            return "Typing Guard"
        case .noWindowUnderPointer, .ignoredSystemSurface, .sameWindow, .alreadyFrontmost:
            return "Pointer"
        case .keyboardSwitchProtected:
            return "Keyboard Switch"
        case .appExcluded, .waitingForAppDelay:
            return "App Rule"
        case .switchSucceeded, .activationNotConfirmed, .raiseFailed, .targetWindowGone:
            return "Switch"
        }
    }
}

public struct DecisionEntry: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: UUID
    public var timestamp: Date
    public var outcome: DecisionOutcome
    public var reason: DecisionReason
    public var targetApp: String?
    public var targetBundleID: String?
    public var targetWindowTitle: String?
    public var frontmostApp: String?
    public var configuredDelayMs: Int?
    public var addedLatencyMs: Double?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        outcome: DecisionOutcome,
        reason: DecisionReason,
        targetApp: String? = nil,
        targetBundleID: String? = nil,
        targetWindowTitle: String? = nil,
        frontmostApp: String? = nil,
        configuredDelayMs: Int? = nil,
        addedLatencyMs: Double? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.outcome = outcome
        self.reason = reason
        self.targetApp = targetApp
        self.targetBundleID = targetBundleID
        self.targetWindowTitle = targetWindowTitle
        self.frontmostApp = frontmostApp
        self.configuredDelayMs = configuredDelayMs
        self.addedLatencyMs = addedLatencyMs
    }
}

public enum SwitchResult: Equatable, Sendable {
    case confirmed(actualFrontApp: String?)
    case notConfirmed(actualFrontApp: String?)
    case raiseFailed(detail: String)
    case targetGone
}

public enum EngineAction: Equatable, Sendable {
    case none
    case scheduleTimer(afterMs: Int)
    case cancelTimer
    case performSwitch(
        target: WindowIdentifier,
        configuredDelayMs: Int,
        timerFiredAt: TimeInterval
    )
}

/// Guards a single reused dwell timer so stale callbacks queued just before
/// cancellation or re-arming never trigger an outdated evaluation.
public struct DwellTimerGate: Equatable, Sendable {
    public private(set) var scheduledFireNanoseconds: UInt64?

    public init() {}

    public mutating func arm(fireAtNanoseconds: UInt64) {
        scheduledFireNanoseconds = fireAtNanoseconds
    }

    public mutating func cancel() {
        scheduledFireNanoseconds = nil
    }

    /// Returns `true` and disarms if a deadline is currently armed and reached.
    public mutating func consumeIfDue(nowNanoseconds: UInt64) -> Bool {
        guard let fireAt = scheduledFireNanoseconds, nowNanoseconds >= fireAt else {
            return false
        }
        scheduledFireNanoseconds = nil
        return true
    }
}
