import Foundation

public struct CoreGraphicsStageInput: Equatable, Sendable {
    public var windowUnderPointer: WindowIdentifier?
    public var frontmostPID: Int32?
    public var frontmostAppName: String?
    public var isMenuOpen: Bool
    public var isSpotlightOpen: Bool
    public var isMissionControlActive: Bool

    public init(
        windowUnderPointer: WindowIdentifier?,
        frontmostPID: Int32?,
        frontmostAppName: String?,
        isMenuOpen: Bool = false,
        isSpotlightOpen: Bool = false,
        isMissionControlActive: Bool = false
    ) {
        self.windowUnderPointer = windowUnderPointer
        self.frontmostPID = frontmostPID
        self.frontmostAppName = frontmostAppName
        self.isMenuOpen = isMenuOpen
        self.isSpotlightOpen = isSpotlightOpen
        self.isMissionControlActive = isMissionControlActive
    }
}

public enum CoreGraphicsStageResult: Equatable, Sendable {
    case blocked(DecisionEntry?)
    case wait(afterMs: Int, entry: DecisionEntry?)
    case continueToAccessibility(target: WindowIdentifier, effectiveDelayMs: Int, rule: AppRule?)
}

public struct AccessibilityStageInput: Equatable, Sendable {
    public var isMenuOpen: Bool
    public var isDialogOpen: Bool
    public var isFrontmostFullScreen: Bool
    public var frontmostWindowKey: String?

    public init(
        isMenuOpen: Bool = false,
        isDialogOpen: Bool = false,
        isFrontmostFullScreen: Bool = false,
        frontmostWindowKey: String? = nil
    ) {
        self.isMenuOpen = isMenuOpen
        self.isDialogOpen = isDialogOpen
        self.isFrontmostFullScreen = isFrontmostFullScreen
        self.frontmostWindowKey = frontmostWindowKey
    }
}

/// Pure hover-to-focus decision engine. Zero macOS/AppKit dependencies so every
/// check can be unit-tested deterministically without moving a real pointer.
/// Owned and mutated exclusively on `@MainActor` (or sequentially in unit tests).
public final class DecisionEngine {
    public private(set) var lastMovementAnchor: PointerPoint?
    public private(set) var lastMovementTimestamp: TimeInterval?
    public private(set) var lastObservedWindowKey: String?
    /// Set when the user switches apps via keyboard (e.g. Cmd-Tab). While set,
    /// hover switching is blocked until the pointer enters a window whose key
    /// differs from `keyboardSwitchBlockedWindowKey`.
    public private(set) var keyboardSwitchBlockedWindowKey: String?
    public private(set) var isTimerPending: Bool = false
    private var pendingTargetKey: String?
    private var pendingDelayMs: Int = 0
    private var timerStartedAt: TimeInterval?

    public init() {}

    public func reset() {
        lastMovementAnchor = nil
        lastMovementTimestamp = nil
        lastObservedWindowKey = nil
        keyboardSwitchBlockedWindowKey = nil
        isTimerPending = false
        pendingTargetKey = nil
        pendingDelayMs = 0
        timerStartedAt = nil
    }

    /// Record a keyboard-initiated app switch (e.g., Cmd-Tab).
    /// Blocks hover switching back until the pointer enters another window.
    public func handleKeyboardSwitch(pointerWindow: WindowIdentifier?, newFrontmostPID: Int32) {
        keyboardSwitchBlockedWindowKey = pointerWindow?.identityKey ?? "__none__"
        isTimerPending = false
        pendingTargetKey = nil
        timerStartedAt = nil
    }

    /// Called whenever the pointer moves. Restarts the dwell timer only if
    /// the pointer moved at least `settings.movementThresholdPoints` from the anchor.
    public func handlePointerMoved(
        to point: PointerPoint,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date()
    ) -> EngineAction {
        guard !settings.isPaused(at: now) else {
            if isTimerPending {
                isTimerPending = false
                pendingTargetKey = nil
                timerStartedAt = nil
                return .cancelTimer
            }
            return .none
        }

        if let anchor = lastMovementAnchor {
            let threshold = max(0, settings.movementThresholdPoints)
            if anchor.distanceSquared(to: point) < threshold * threshold {
                return .none
            }
        }

        lastMovementAnchor = point
        lastMovementTimestamp = timestamp
        isTimerPending = true
        pendingTargetKey = nil
        pendingDelayMs = settings.initialDwellDelayMs
        timerStartedAt = timestamp
        return .scheduleTimer(afterMs: pendingDelayMs)
    }

    private func makeSkipEntry(
        _ reason: DecisionReason,
        target: WindowIdentifier?,
        frontmostAppName: String?,
        settings: WindowFlowSettings,
        now: Date
    ) -> DecisionEntry {
        pendingTargetKey = nil
        timerStartedAt = nil
        return DecisionEntry(
            timestamp: now,
            outcome: .skipped,
            reason: reason,
            targetApp: target?.appName,
            targetBundleID: target?.bundleIdentifier,
            targetWindowTitle: target?.windowTitle,
            frontmostApp: frontmostAppName,
            configuredDelayMs: target.flatMap { settings.rule(for: $0)?.customDelayMs } ?? settings.hoverDelayMs
        )
    }

    /// Stage A (Local, 0 IPC): Checks trust, enabled/paused state, pause key, drag guard, and typing guard.
    /// Returns a skip `DecisionEntry` if blocked, or `nil` to proceed to Stage B (CoreGraphics).
    public func evaluateLocalStage(
        accessibilityTrusted: Bool,
        isPauseKeyHeld: Bool,
        isMouseButtonDown: Bool,
        lastKeystrokeTime: TimeInterval?,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date(),
        frontmostAppName: String? = nil,
        target: WindowIdentifier? = nil
    ) -> DecisionEntry? {
        isTimerPending = false

        func block(_ reason: DecisionReason) -> DecisionEntry {
            makeSkipEntry(reason, target: target, frontmostAppName: frontmostAppName, settings: settings, now: now)
        }

        if !accessibilityTrusted {
            return block(.accessibilityMissing)
        }
        if !settings.enabled {
            return block(.disabled)
        }
        if let pausedUntil = settings.pausedUntil, pausedUntil > now {
            return block(.pausedUntil(pausedUntil))
        }
        if isPauseKeyHeld {
            return block(.pauseKeyHeld)
        }
        if settings.dragGuardEnabled && isMouseButtonDown {
            return block(.dragInProgress)
        }
        if settings.typingGuardEnabled, let lastKey = lastKeystrokeTime {
            let elapsedMs = (timestamp - lastKey) * 1000.0
            let remaining = settings.typingQuietMs - Int(elapsedMs.rounded(.down))
            if remaining > 0 {
                return block(.typingGuardActive(remainingMs: remaining))
            }
        }
        return nil
    }

    /// Stage B (CoreGraphics only, 0 AX IPC): Checks CG-only busy states, target surface,
    /// Cmd-Tab lock, same-window check, app exclusions, and early custom delay waits (for other apps).
    public func evaluateCoreGraphicsStage(
        _ input: CoreGraphicsStageInput,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date()
    ) -> CoreGraphicsStageResult {
        let baseTarget = input.windowUnderPointer
        isTimerPending = false

        func block(_ reason: DecisionReason, target: WindowIdentifier? = baseTarget, record: Bool = true) -> CoreGraphicsStageResult {
            pendingTargetKey = nil
            timerStartedAt = nil
            guard record else { return .blocked(nil) }
            return .blocked(makeSkipEntry(reason, target: target, frontmostAppName: input.frontmostAppName, settings: settings, now: now))
        }

        if settings.menuGuardEnabled {
            if input.isMissionControlActive {
                return block(.missionControlActive)
            }
            if input.isSpotlightOpen {
                return block(.spotlightOpen)
            }
            if input.isMenuOpen {
                return block(.menuOpen)
            }
        }

        // Step 3: What is under the pointer?
        guard let target = input.windowUnderPointer else {
            return block(.noWindowUnderPointer, target: nil)
        }
        if target.isSystemSurface {
            return block(.ignoredSystemSurface(target.role), target: target)
        }

        let targetKey = target.identityKey

        // Step 4: Respect keyboard switching & skip repeated same-window checks.
        if settings.respectKeyboardSwitching, let blockedKey = keyboardSwitchBlockedWindowKey {
            if blockedKey == targetKey {
                return block(.keyboardSwitchProtected, target: target)
            }
            keyboardSwitchBlockedWindowKey = nil
        }

        // Same-app window-level comparison requires AX focused window in Stage C.
        let isSameAppAsFrontmost = (input.frontmostPID != nil && target.pid == input.frontmostPID)

        if !isSameAppAsFrontmost, let lastKey = lastObservedWindowKey, lastKey == targetKey, pendingTargetKey != targetKey {
            return block(.sameWindow, target: target, record: false)
        }

        // Step 5: App rules (exclusion + effective delay).
        let rule = settings.rule(for: target)
        if !isSameAppAsFrontmost, let rule, rule.excluded {
            lastObservedWindowKey = targetKey
            return block(.appExcluded(target.appName), target: target)
        }

        let effectiveDelayMs = max(0, rule?.customDelayMs ?? settings.hoverDelayMs)

        // When targeting a different app with an active dwell timer, wait before paying AX IPC cost.
        if !isSameAppAsFrontmost,
           (timerStartedAt != nil || lastMovementTimestamp != nil),
           let waitResult = checkRemainingDelay(
            target: target,
            targetKey: targetKey,
            effectiveDelayMs: effectiveDelayMs,
            rule: rule,
            frontmostAppName: input.frontmostAppName,
            timestamp: timestamp,
            now: now
        ) {
            return .wait(afterMs: waitResult.afterMs, entry: waitResult.entry)
        }

        return .continueToAccessibility(target: target, effectiveDelayMs: effectiveDelayMs, rule: rule)
    }

    /// Stage C (Accessibility): Checks AX-only guards, compares frontmost window when same app,
    /// checks remaining delay if deferred from Stage B, and emits `.performSwitch`.
    public func evaluateAccessibilityStage(
        _ input: AccessibilityStageInput,
        target: WindowIdentifier,
        effectiveDelayMs: Int,
        rule: AppRule?,
        frontmostPID: Int32?,
        frontmostAppName: String?,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date()
    ) -> (action: EngineAction, entry: DecisionEntry?) {
        isTimerPending = false

        func block(_ reason: DecisionReason, record: Bool = true) -> (EngineAction, DecisionEntry?) {
            pendingTargetKey = nil
            timerStartedAt = nil
            guard record else { return (.none, nil) }
            return (.none, makeSkipEntry(reason, target: target, frontmostAppName: frontmostAppName, settings: settings, now: now))
        }

        if settings.menuGuardEnabled {
            if input.isMenuOpen {
                return block(.menuOpen)
            }
            if input.isDialogOpen {
                return block(.dialogOpen)
            }
        }
        if settings.pauseInFullScreen && input.isFrontmostFullScreen {
            return block(.fullScreenPaused)
        }

        let targetKey = target.identityKey
        if let frontPID = frontmostPID, target.pid == frontPID {
            if let frontWindowKey = input.frontmostWindowKey {
                if frontWindowKey == targetKey {
                    lastObservedWindowKey = targetKey
                    return block(.alreadyFrontmost, record: false)
                }
            } else {
                lastObservedWindowKey = targetKey
                return block(.alreadyFrontmost, record: false)
            }

            if let lastKey = lastObservedWindowKey, lastKey == targetKey, pendingTargetKey != targetKey {
                return block(.sameWindow, record: false)
            }

            if let rule, rule.excluded {
                lastObservedWindowKey = targetKey
                return block(.appExcluded(target.appName))
            }
        }

        if let waitResult = checkRemainingDelay(
            target: target,
            targetKey: targetKey,
            effectiveDelayMs: effectiveDelayMs,
            rule: rule,
            frontmostAppName: frontmostAppName,
            timestamp: timestamp,
            now: now
        ) {
            return (.scheduleTimer(afterMs: waitResult.afterMs), waitResult.entry)
        }

        // Step 6: Switch and confirm (executed by WindowService).
        lastObservedWindowKey = targetKey
        pendingTargetKey = nil
        timerStartedAt = nil
        return (
            .performSwitch(
                target: target,
                configuredDelayMs: effectiveDelayMs,
                timerFiredAt: timestamp
            ),
            nil
        )
    }

    private func checkRemainingDelay(
        target: WindowIdentifier,
        targetKey: String,
        effectiveDelayMs: Int,
        rule: AppRule?,
        frontmostAppName: String?,
        timestamp: TimeInterval,
        now: Date
    ) -> (afterMs: Int, entry: DecisionEntry?)? {
        let started = timerStartedAt ?? lastMovementTimestamp ?? timestamp
        let waitedMs = Int(((timestamp - started) * 1000.0).rounded())
        guard effectiveDelayMs > waitedMs else { return nil }
        let remaining = effectiveDelayMs - waitedMs
        isTimerPending = true
        pendingTargetKey = targetKey
        pendingDelayMs = effectiveDelayMs
        let entry: DecisionEntry?
        if rule?.customDelayMs != nil {
            entry = DecisionEntry(
                timestamp: now,
                outcome: .waiting,
                reason: .waitingForAppDelay(remainingMs: remaining, targetDelayMs: effectiveDelayMs),
                targetApp: target.appName,
                targetBundleID: target.bundleIdentifier,
                targetWindowTitle: target.windowTitle,
                frontmostApp: frontmostAppName,
                configuredDelayMs: effectiveDelayMs
            )
        } else {
            // Early wake triggered solely by another app's shorter custom delay.
            entry = nil
        }
        return (remaining, entry)
    }

    /// Evaluates the full 7-step hover decision flow by running Stages A → B → C in order.
    public func evaluate(
        snapshot: EnvironmentSnapshot,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date()
    ) -> (action: EngineAction, entry: DecisionEntry?) {
        if let localEntry = evaluateLocalStage(
            accessibilityTrusted: snapshot.accessibilityTrusted,
            isPauseKeyHeld: snapshot.isPauseKeyHeld,
            isMouseButtonDown: snapshot.isMouseButtonDown,
            lastKeystrokeTime: snapshot.lastKeystrokeTime,
            timestamp: timestamp,
            settings: settings,
            now: now,
            frontmostAppName: snapshot.frontmostAppName,
            target: snapshot.windowUnderPointer
        ) {
            return (.none, localEntry)
        }

        let cgResult = evaluateCoreGraphicsStage(
            CoreGraphicsStageInput(
                windowUnderPointer: snapshot.windowUnderPointer,
                frontmostPID: snapshot.frontmostPID,
                frontmostAppName: snapshot.frontmostAppName,
                isMenuOpen: false,
                isSpotlightOpen: snapshot.isSpotlightOpen,
                isMissionControlActive: snapshot.isMissionControlActive
            ),
            timestamp: timestamp,
            settings: settings,
            now: now
        )

        switch cgResult {
        case .blocked(let entry):
            return (.none, entry)
        case .wait(let afterMs, let entry):
            return (.scheduleTimer(afterMs: afterMs), entry)
        case .continueToAccessibility(let target, let effectiveDelayMs, let rule):
            return evaluateAccessibilityStage(
                AccessibilityStageInput(
                    isMenuOpen: snapshot.isMenuOpen,
                    isDialogOpen: snapshot.isDialogOpen,
                    isFrontmostFullScreen: snapshot.isFrontmostFullScreen,
                    frontmostWindowKey: snapshot.frontmostWindowKey
                ),
                target: target,
                effectiveDelayMs: effectiveDelayMs,
                rule: rule,
                frontmostPID: snapshot.frontmostPID,
                frontmostAppName: snapshot.frontmostAppName,
                timestamp: timestamp,
                settings: settings,
                now: now
            )
        }
    }

    /// Step 7: Record the switch verification result from WindowService.
    public func recordSwitchResult(
        target: WindowIdentifier,
        configuredDelayMs: Int,
        timerFiredAt: TimeInterval,
        completedAt: TimeInterval,
        frontmostAppBefore: String?,
        result: SwitchResult,
        now: Date = Date()
    ) -> DecisionEntry {
        let addedLatencyMs = max(0.0, (completedAt - timerFiredAt) * 1000.0)
        switch result {
        case .confirmed:
            return DecisionEntry(
                timestamp: now,
                outcome: .switched,
                reason: .switchSucceeded(addedLatencyMs: addedLatencyMs),
                targetApp: target.appName,
                targetBundleID: target.bundleIdentifier,
                targetWindowTitle: target.windowTitle,
                frontmostApp: frontmostAppBefore,
                configuredDelayMs: configuredDelayMs,
                addedLatencyMs: addedLatencyMs
            )
        case .notConfirmed(let actualFrontApp):
            return DecisionEntry(
                timestamp: now,
                outcome: .failed,
                reason: .activationNotConfirmed(expectedApp: target.appName, actualFrontApp: actualFrontApp),
                targetApp: target.appName,
                targetBundleID: target.bundleIdentifier,
                targetWindowTitle: target.windowTitle,
                frontmostApp: actualFrontApp ?? frontmostAppBefore,
                configuredDelayMs: configuredDelayMs,
                addedLatencyMs: addedLatencyMs
            )
        case .raiseFailed(let detail):
            return DecisionEntry(
                timestamp: now,
                outcome: .failed,
                reason: .raiseFailed(detail: detail),
                targetApp: target.appName,
                targetBundleID: target.bundleIdentifier,
                targetWindowTitle: target.windowTitle,
                frontmostApp: frontmostAppBefore,
                configuredDelayMs: configuredDelayMs,
                addedLatencyMs: addedLatencyMs
            )
        case .targetGone:
            return DecisionEntry(
                timestamp: now,
                outcome: .failed,
                reason: .targetWindowGone,
                targetApp: target.appName,
                targetBundleID: target.bundleIdentifier,
                targetWindowTitle: target.windowTitle,
                frontmostApp: frontmostAppBefore,
                configuredDelayMs: configuredDelayMs,
                addedLatencyMs: addedLatencyMs
            )
        }
    }
}
