import Foundation

/// Pure hover-to-focus decision engine. Zero macOS/AppKit dependencies so every
/// check can be unit-tested deterministically without moving a real pointer.
public final class DecisionEngine: @unchecked Sendable {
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
            let moved = anchor.distance(to: point)
            if moved < settings.movementThresholdPoints {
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

    /// Evaluates the 7-step hover decision flow when the dwell timer fires.
    public func evaluate(
        snapshot: EnvironmentSnapshot,
        timestamp: TimeInterval,
        settings: WindowFlowSettings,
        now: Date = Date()
    ) -> (action: EngineAction, entry: DecisionEntry?) {
        let baseTarget = snapshot.windowUnderPointer
        isTimerPending = false

        func skip(_ reason: DecisionReason, target: WindowIdentifier? = baseTarget, record: Bool = true) -> (EngineAction, DecisionEntry?) {
            pendingTargetKey = nil
            timerStartedAt = nil
            guard record else { return (.none, nil) }
            let entry = DecisionEntry(
                timestamp: now,
                outcome: .skipped,
                reason: reason,
                targetApp: target?.appName,
                targetBundleID: target?.bundleIdentifier,
                targetWindowTitle: target?.windowTitle,
                frontmostApp: snapshot.frontmostAppName,
                configuredDelayMs: target.flatMap { settings.rule(for: $0)?.customDelayMs } ?? settings.hoverDelayMs
            )
            return (.none, entry)
        }

        // Step 1: Is WindowFlow active?
        if !snapshot.accessibilityTrusted {
            return skip(.accessibilityMissing)
        }
        if !settings.enabled {
            return skip(.disabled)
        }
        if let pausedUntil = settings.pausedUntil, pausedUntil > now {
            return skip(.pausedUntil(pausedUntil))
        }
        if snapshot.isPauseKeyHeld {
            return skip(.pauseKeyHeld)
        }

        // Step 2: Is the user busy?
        if settings.dragGuardEnabled && snapshot.isMouseButtonDown {
            return skip(.dragInProgress)
        }
        if settings.menuGuardEnabled {
            if snapshot.isMissionControlActive {
                return skip(.missionControlActive)
            }
            if snapshot.isSpotlightOpen {
                return skip(.spotlightOpen)
            }
            if snapshot.isMenuOpen {
                return skip(.menuOpen)
            }
            if snapshot.isDialogOpen {
                return skip(.dialogOpen)
            }
        }
        if settings.pauseInFullScreen && snapshot.isFrontmostFullScreen {
            return skip(.fullScreenPaused)
        }
        if settings.typingGuardEnabled, let lastKey = snapshot.lastKeystrokeTime {
            let elapsedMs = (timestamp - lastKey) * 1000.0
            let remaining = settings.typingQuietMs - Int(elapsedMs.rounded(.down))
            if remaining > 0 {
                return skip(.typingGuardActive(remainingMs: remaining))
            }
        }

        // Step 3: What is under the pointer?
        guard let target = snapshot.windowUnderPointer else {
            return skip(.noWindowUnderPointer, target: nil)
        }
        if target.isSystemSurface {
            return skip(.ignoredSystemSurface(target.role), target: target)
        }

        let targetKey = target.identityKey

        // Step 4: Did the pointer enter a new window? (and respect keyboard switching)
        if settings.respectKeyboardSwitching, let blockedKey = keyboardSwitchBlockedWindowKey {
            if blockedKey == targetKey {
                return skip(.keyboardSwitchProtected, target: target)
            }
            // Pointer entered a different window — release the keyboard-switch lock.
            keyboardSwitchBlockedWindowKey = nil
        }

        if let frontPID = snapshot.frontmostPID, target.pid == frontPID {
            if let frontWindowKey = snapshot.frontmostWindowKey {
                if frontWindowKey == targetKey {
                    lastObservedWindowKey = targetKey
                    return skip(.alreadyFrontmost, target: target, record: false)
                }
            } else {
                lastObservedWindowKey = targetKey
                return skip(.alreadyFrontmost, target: target, record: false)
            }
        }

        if let lastKey = lastObservedWindowKey, lastKey == targetKey, pendingTargetKey != targetKey {
            return skip(.sameWindow, target: target, record: false)
        }

        // Step 5: Do the rules allow it?
        let rule = settings.rule(for: target)
        if let rule, rule.excluded {
            lastObservedWindowKey = targetKey
            return skip(.appExcluded(target.appName), target: target)
        }

        let effectiveDelayMs = max(0, rule?.customDelayMs ?? settings.hoverDelayMs)
        let started = timerStartedAt ?? lastMovementTimestamp ?? timestamp
        let waitedMs = Int(((timestamp - started) * 1000.0).rounded())
        if effectiveDelayMs > waitedMs {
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
                    frontmostApp: snapshot.frontmostAppName,
                    configuredDelayMs: effectiveDelayMs
                )
            } else {
                // Early wake triggered solely by another app's shorter custom delay.
                entry = nil
            }
            return (.scheduleTimer(afterMs: remaining), entry)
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
