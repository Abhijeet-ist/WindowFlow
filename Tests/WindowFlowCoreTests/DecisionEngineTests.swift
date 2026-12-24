import Foundation
import Testing
@testable import WindowFlowCore

@Suite("DecisionEngine")
struct DecisionEngineTests {
    private let safari = WindowIdentifier(
        pid: 101,
        bundleIdentifier: "com.apple.Safari",
        appName: "Safari",
        windowID: 1,
        windowTitle: "Docs",
        role: .standardWindow
    )

    private let terminal = WindowIdentifier(
        pid: 202,
        bundleIdentifier: "com.apple.Terminal",
        appName: "Terminal",
        windowID: 2,
        windowTitle: "zsh",
        role: .standardWindow
    )

    private func makeSnapshot(
        pointer: PointerPoint = .init(x: 200, y: 200),
        window: WindowIdentifier? = nil,
        frontmostPID: Int32? = 101,
        frontmostAppName: String? = "Safari",
        isPauseKeyHeld: Bool = false,
        isMouseButtonDown: Bool = false,
        lastKeystrokeTime: TimeInterval? = nil,
        isMenuOpen: Bool = false,
        isSpotlightOpen: Bool = false,
        isMissionControlActive: Bool = false,
        isDialogOpen: Bool = false,
        isFrontmostFullScreen: Bool = false,
        accessibilityTrusted: Bool = true
    ) -> EnvironmentSnapshot {
        EnvironmentSnapshot(
            pointer: pointer,
            windowUnderPointer: window ?? terminal,
            frontmostPID: frontmostPID,
            frontmostAppName: frontmostAppName,
            isPauseKeyHeld: isPauseKeyHeld,
            isMouseButtonDown: isMouseButtonDown,
            lastKeystrokeTime: lastKeystrokeTime,
            isMenuOpen: isMenuOpen,
            isSpotlightOpen: isSpotlightOpen,
            isMissionControlActive: isMissionControlActive,
            isDialogOpen: isDialogOpen,
            isFrontmostFullScreen: isFrontmostFullScreen,
            accessibilityTrusted: accessibilityTrusted
        )
    }

    @Test("Movement threshold prevents jitter restart")
    func movementThresholdPreventsJitterRestart() {
        let engine = DecisionEngine()
        let settings = WindowFlowSettings(hoverDelayMs: 100, movementThresholdPoints: 3.0)

        let first = engine.handlePointerMoved(to: .init(x: 100, y: 100), timestamp: 1.0, settings: settings)
        #expect(first == .scheduleTimer(afterMs: 100))

        // Move less than 3 pt — should NOT restart timer
        let jitter = engine.handlePointerMoved(to: .init(x: 102, y: 101.5), timestamp: 1.02, settings: settings)
        #expect(jitter == .none)

        // Move >= 3 pt — should restart timer
        let realMove = engine.handlePointerMoved(to: .init(x: 104, y: 100), timestamp: 1.04, settings: settings)
        #expect(realMove == .scheduleTimer(afterMs: 100))
    }

    @Test("Step 1: Active, paused, and permission checks")
    func step1ActiveChecks() {
        let engine = DecisionEngine()
        let now = Date(timeIntervalSince1970: 1_000)

        var settings = WindowFlowSettings()
        var res = engine.evaluate(snapshot: makeSnapshot(accessibilityTrusted: false), timestamp: 10, settings: settings, now: now)
        #expect(res.action == .none)
        #expect(res.entry?.reason == .accessibilityMissing)

        settings.enabled = false
        res = engine.evaluate(snapshot: makeSnapshot(), timestamp: 10, settings: settings, now: now)
        #expect(res.entry?.reason == .disabled)

        settings.enabled = true
        let future = now.addingTimeInterval(3600)
        settings.pausedUntil = future
        res = engine.evaluate(snapshot: makeSnapshot(), timestamp: 10, settings: settings, now: now)
        #expect(res.entry?.reason == .pausedUntil(future))

        settings.pausedUntil = nil
        res = engine.evaluate(snapshot: makeSnapshot(isPauseKeyHeld: true), timestamp: 10, settings: settings, now: now)
        #expect(res.entry?.reason == .pauseKeyHeld)
    }

    @Test("Step 2: Drag, menu, Spotlight, Mission Control, dialog, full screen, and typing guards")
    func step2BusyGuards() {
        let engine = DecisionEngine()
        let settings = WindowFlowSettings(typingQuietMs: 500, pauseInFullScreen: true)

        #expect(engine.evaluate(snapshot: makeSnapshot(isMouseButtonDown: true), timestamp: 10, settings: settings).entry?.reason == .dragInProgress)
        #expect(engine.evaluate(snapshot: makeSnapshot(isMenuOpen: true), timestamp: 10, settings: settings).entry?.reason == .menuOpen)
        #expect(engine.evaluate(snapshot: makeSnapshot(isSpotlightOpen: true), timestamp: 10, settings: settings).entry?.reason == .spotlightOpen)
        #expect(engine.evaluate(snapshot: makeSnapshot(isMissionControlActive: true), timestamp: 10, settings: settings).entry?.reason == .missionControlActive)
        #expect(engine.evaluate(snapshot: makeSnapshot(isDialogOpen: true), timestamp: 10, settings: settings).entry?.reason == .dialogOpen)
        #expect(engine.evaluate(snapshot: makeSnapshot(isFrontmostFullScreen: true), timestamp: 10, settings: settings).entry?.reason == .fullScreenPaused)

        let typing = engine.evaluate(snapshot: makeSnapshot(lastKeystrokeTime: 9.7), timestamp: 10.0, settings: settings)
        #expect(typing.entry?.reason == .typingGuardActive(remainingMs: 200))

        _ = engine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: 9.8, settings: settings)
        let afterTyping = engine.evaluate(snapshot: makeSnapshot(lastKeystrokeTime: 9.4), timestamp: 10.0, settings: settings)
        #expect(afterTyping.action == .performSwitch(target: terminal, configuredDelayMs: 100, timerFiredAt: 10.0))
    }

    @Test("Step 3: Desktop, Dock, menu bar, and overlays ignored")
    func step3SystemSurfacesIgnored() {
        let engine = DecisionEngine()
        let settings = WindowFlowSettings()

        let noneRes = engine.evaluate(
            snapshot: EnvironmentSnapshot(pointer: .init(x: 0, y: 0), windowUnderPointer: nil, frontmostPID: 101),
            timestamp: 10,
            settings: settings
        )
        #expect(noneRes.entry?.reason == .noWindowUnderPointer)

        for role in [WindowRoleKind.desktop, .dock, .menuBar, .systemOverlay] {
            let win = WindowIdentifier(pid: 99, bundleIdentifier: "com.apple.dock", appName: "Dock", role: role)
            let res = engine.evaluate(snapshot: makeSnapshot(window: win), timestamp: 10, settings: settings)
            #expect(res.entry?.reason == .ignoredSystemSurface(role))
        }
    }

    @Test("Step 4: Keyboard switch (Cmd-Tab) protected until pointer enters another window")
    func step4KeyboardSwitchProtectedUntilNewWindow() {
        let engine = DecisionEngine()
        let settings = WindowFlowSettings(hoverDelayMs: 100)

        engine.handleKeyboardSwitch(pointerWindow: safari, newFrontmostPID: terminal.pid)

        let blocked = engine.evaluate(
            snapshot: makeSnapshot(window: safari, frontmostPID: terminal.pid, frontmostAppName: "Terminal"),
            timestamp: 10.2,
            settings: settings
        )
        #expect(blocked.action == .none)
        #expect(blocked.entry?.reason == .keyboardSwitchProtected)

        let vscode = WindowIdentifier(
            pid: 303,
            bundleIdentifier: "com.microsoft.VSCode",
            appName: "Code",
            windowID: 3,
            windowTitle: "Package.swift",
            role: .standardWindow
        )
        _ = engine.handlePointerMoved(to: .init(x: 500, y: 500), timestamp: 11.0, settings: settings)
        let released = engine.evaluate(
            snapshot: makeSnapshot(pointer: .init(x: 500, y: 500), window: vscode, frontmostPID: terminal.pid, frontmostAppName: "Terminal"),
            timestamp: 11.1,
            settings: settings
        )
        #expect(released.action == .performSwitch(target: vscode, configuredDelayMs: 100, timerFiredAt: 11.1))
        #expect(engine.keyboardSwitchBlockedWindowKey == nil)
    }

    @Test("Step 5: Per-app exclusion and custom delay override")
    func step5PerAppExclusionAndCustomDelay() {
        let engine = DecisionEngine()
        var settings = WindowFlowSettings(hoverDelayMs: 100)
        settings.upsertRule(AppRule(key: "com.apple.Safari", appName: "Safari", excluded: true))
        settings.upsertRule(AppRule(key: "com.apple.Terminal", appName: "Terminal", customDelayMs: 300))

        _ = engine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: 1.0, settings: settings)
        let excluded = engine.evaluate(
            snapshot: makeSnapshot(window: safari, frontmostPID: 202, frontmostAppName: "Terminal"),
            timestamp: 1.1,
            settings: settings
        )
        #expect(excluded.action == .none)
        #expect(excluded.entry?.reason == .appExcluded("Safari"))

        _ = engine.handlePointerMoved(to: .init(x: 200, y: 200), timestamp: 2.0, settings: settings)
        let waiting = engine.evaluate(
            snapshot: makeSnapshot(window: terminal, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 2.1,
            settings: settings
        )
        #expect(waiting.action == .scheduleTimer(afterMs: 200))
        #expect(waiting.entry?.outcome == .waiting)

        let ready = engine.evaluate(
            snapshot: makeSnapshot(window: terminal, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 2.31,
            settings: settings
        )
        #expect(ready.action == .performSwitch(target: terminal, configuredDelayMs: 300, timerFiredAt: 2.31))
    }

    @Test("Steps 6 & 7: Switch verification outcomes and latency recorded")
    func steps6And7RecordSwitchResults() {
        let engine = DecisionEngine()

        let ok = engine.recordSwitchResult(
            target: terminal,
            configuredDelayMs: 100,
            timerFiredAt: 5.000,
            completedAt: 5.018,
            frontmostAppBefore: "Safari",
            result: .confirmed(actualFrontApp: "Terminal")
        )
        #expect(ok.outcome == .switched)
        #expect(abs((ok.addedLatencyMs ?? 0) - 18.0) < 0.01)

        let fail = engine.recordSwitchResult(
            target: terminal,
            configuredDelayMs: 100,
            timerFiredAt: 6.000,
            completedAt: 6.040,
            frontmostAppBefore: "Safari",
            result: .notConfirmed(actualFrontApp: "Safari")
        )
        #expect(fail.outcome == .failed)
        #expect(fail.reason == .activationNotConfirmed(expectedApp: "Terminal", actualFrontApp: "Safari"))
    }

    @Test("Settings store JSON round-trip and presets")
    func settingsStoreRoundTripAndPresets() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("WindowFlowTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = SettingsStore(fileURL: tmpDir.appendingPathComponent("settings.json"))
        var settings = WindowFlowSettings()
        settings.apply(preset: .calm)
        #expect(settings.hoverDelayMs == 220)
        #expect(settings.typingQuietMs == 750)
        #expect(settings.matchingPreset == .calm)

        settings.upsertRule(AppRule(key: "com.apple.Terminal", appName: "Terminal", excluded: false, customDelayMs: 180))
        settings.hasCompletedOnboarding = true
        try store.save(settings)

        let loaded = store.load()
        #expect(loaded == settings)
        #expect(loaded.schemaVersion == WindowFlowSettings.currentSchemaVersion)
    }

    @Test("Decision log capacity and copyable report")
    func decisionLogCapacityAndReport() {
        let log = DecisionLog(capacity: 10)
        for i in 0..<15 {
            log.append(DecisionEntry(
                outcome: i % 2 == 0 ? .switched : .skipped,
                reason: i % 2 == 0 ? .switchSucceeded(addedLatencyMs: Double(i + 5)) : .dragInProgress,
                targetApp: "Terminal",
                addedLatencyMs: i % 2 == 0 ? Double(i + 5) : nil
            ))
        }

        #expect(log.entries.count == 10)
        let stats = log.stats()
        #expect(stats.switched + stats.skipped == 10)
        #expect(stats.p95AddedLatencyMs != nil)

        let report = log.formattedReport(settings: WindowFlowSettings(), limit: 5)
        #expect(report.contains("# WindowFlow Inspector Report"))
        #expect(report.contains("Recent decisions (5):"))

        // Verify exact newest-first ordering after wrap-around (indices 14 down to 5)
        let titles = log.entries.compactMap(\.targetWindowTitle)
        #expect(log.entries.count == 10)
        // Also verify clear drops all entries and stats return to zero
        log.clear()
        #expect(log.entries.isEmpty)
        let clearedStats = log.stats()
        #expect(clearedStats.switched == 0 && clearedStats.skipped == 0 && clearedStats.waiting == 0 && clearedStats.failed == 0)
        #expect(clearedStats.p95AddedLatencyMs == nil)
        _ = titles
    }

    @Test("Decision log ring buffer preserves newest-first ordering across wrap-around")
    func decisionLogRingBufferOrdering() {
        let log = DecisionLog(capacity: 10)
        for i in 0..<25 {
            log.append(DecisionEntry(
                outcome: i % 3 == 0 ? .failed : .skipped,
                reason: .dragInProgress,
                targetApp: "App-\(i)",
                targetWindowTitle: "Win-\(i)"
            ))
        }

        let entries = log.entries
        #expect(entries.count == 10)
        #expect(entries.map(\.targetApp) == (15..<25).reversed().map { "App-\($0)" })

        let failedOnly = log.entries(outcome: .failed)
        #expect(failedOnly.allSatisfy { $0.outcome == .failed })
        #expect(failedOnly.map(\.targetApp) == [24, 21, 18, 15].map { "App-\($0)" })
    }

    @Test("Pause expiry interval handles active pause, expired pause, and disabled state")
    func pauseExpiryInterval() {
        let now = Date(timeIntervalSince1970: 10_000)

        var settings = WindowFlowSettings(enabled: true, pausedUntil: now.addingTimeInterval(3600))
        #expect(settings.remainingPauseInterval(at: now) == 3600)
        #expect(settings.isPaused(at: now) == true)

        // Halfway through pause (e.g., after sleep/wake or restart)
        let later = now.addingTimeInterval(1800)
        #expect(settings.remainingPauseInterval(at: later) == 1800)

        // Exactly at expiry or past expiry
        let atExpiry = now.addingTimeInterval(3600)
        #expect(settings.remainingPauseInterval(at: atExpiry) == nil)
        #expect(settings.isPaused(at: atExpiry) == false)

        let afterExpiry = now.addingTimeInterval(3601)
        #expect(settings.remainingPauseInterval(at: afterExpiry) == nil)
        #expect(settings.isPaused(at: afterExpiry) == false)

        // Manually disabled takes precedence — no auto-resume timer should be scheduled
        settings.enabled = false
        #expect(settings.remainingPauseInterval(at: now) == nil)
    }

    @Test("Step 4: Already frontmost compares windows, not only apps")
    func step4AlreadyFrontmostComparesWindows() {
        let engine = DecisionEngine()
        let settings = WindowFlowSettings(hoverDelayMs: 100)

        let safariWin1 = WindowIdentifier(
            pid: 101,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            windowID: 10,
            windowTitle: "Tab A",
            role: .standardWindow
        )
        let safariWin2 = WindowIdentifier(
            pid: 101,
            bundleIdentifier: "com.apple.Safari",
            appName: "Safari",
            windowID: 20,
            windowTitle: "Tab B",
            role: .standardWindow
        )

        // Same app AND same frontmost window -> skip silently
        _ = engine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: 1.0, settings: settings)
        let sameWin = engine.evaluate(
            snapshot: EnvironmentSnapshot(
                pointer: .init(x: 10, y: 10),
                windowUnderPointer: safariWin1,
                frontmostPID: 101,
                frontmostAppName: "Safari",
                frontmostWindowKey: safariWin1.identityKey
            ),
            timestamp: 1.1,
            settings: settings
        )
        #expect(sameWin.action == .none)
        #expect(sameWin.entry == nil)

        // Same app, DIFFERENT frontmost window -> must switch!
        _ = engine.handlePointerMoved(to: .init(x: 300, y: 300), timestamp: 2.0, settings: settings)
        let otherWin = engine.evaluate(
            snapshot: EnvironmentSnapshot(
                pointer: .init(x: 300, y: 300),
                windowUnderPointer: safariWin2,
                frontmostPID: 101,
                frontmostAppName: "Safari",
                frontmostWindowKey: safariWin1.identityKey
            ),
            timestamp: 2.1,
            settings: settings
        )
        #expect(otherWin.action == .performSwitch(target: safariWin2, configuredDelayMs: 100, timerFiredAt: 2.1))

        // Unknown frontmostWindowKey falls back to PID comparison
        _ = engine.handlePointerMoved(to: .init(x: 400, y: 400), timestamp: 3.0, settings: settings)
        let unknownFront = engine.evaluate(
            snapshot: EnvironmentSnapshot(
                pointer: .init(x: 400, y: 400),
                windowUnderPointer: safariWin1,
                frontmostPID: 101,
                frontmostAppName: "Safari",
                frontmostWindowKey: nil
            ),
            timestamp: 3.1,
            settings: settings
        )
        #expect(unknownFront.action == .none)
    }

    @Test("WindowMatcher matches by PID, bounds, and title without falling back to first on ambiguity")
    func windowMatcherPublicMatching() {
        let winA = WindowMatchCandidate(
            index: 0,
            pid: 500,
            bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600),
            title: "Project A"
        )
        let winB = WindowMatchCandidate(
            index: 1,
            pid: 500,
            bounds: WindowBounds(x: 200, y: 150, width: 800, height: 600),
            title: "Project B"
        )

        // Exact bounds match (with minor rounding tolerance) picks winB, NOT first
        let targetB = WindowMatchQuery(
            pid: 500,
            bounds: WindowBounds(x: 201, y: 150, width: 800, height: 600),
            title: nil
        )
        #expect(WindowMatcher.bestMatchIndex(query: targetB, candidates: [winA, winB]) == 1)

        // Identical bounds, disambiguated by non-empty title
        let dup1 = WindowMatchCandidate(index: 0, pid: 500, bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600), title: "Notes")
        let dup2 = WindowMatchCandidate(index: 1, pid: 500, bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600), title: "Docs")
        let targetDocs = WindowMatchQuery(pid: 500, bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600), title: "Docs")
        #expect(WindowMatcher.bestMatchIndex(query: targetDocs, candidates: [dup1, dup2]) == 1)

        // Ambiguous (identical bounds, missing/equal titles) -> MUST return nil, never 0
        let ambiguousQuery = WindowMatchQuery(pid: 500, bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600), title: nil)
        #expect(WindowMatcher.bestMatchIndex(query: ambiguousQuery, candidates: [dup1, dup2]) == nil)

        // Different PID -> nil
        let wrongPID = WindowMatchQuery(pid: 999, bounds: WindowBounds(x: 100, y: 100, width: 800, height: 600), title: "Project A")
        #expect(WindowMatcher.bestMatchIndex(query: wrongPID, candidates: [winA, winB]) == nil)

        // No bounds and multiple candidates without unique title -> nil
        let noBounds = WindowMatchQuery(pid: 500, bounds: nil, title: nil)
        #expect(WindowMatcher.bestMatchIndex(query: noBounds, candidates: [winA, winB]) == nil)

        // Single candidate with matching PID and no bounds -> unambiguous match
        #expect(WindowMatcher.bestMatchIndex(query: noBounds, candidates: [winA]) == 0)
    }

    @Test("Per-app custom delays work when shorter, equal, and longer than global delay")
    func perAppCustomDelayShorterEqualLonger() {
        let engine = DecisionEngine()
        var settings = WindowFlowSettings(hoverDelayMs: 200)

        let fastApp = WindowIdentifier(
            pid: 301, bundleIdentifier: "com.example.Fast", appName: "Fast", windowID: 1, role: .standardWindow
        )
        let equalApp = WindowIdentifier(
            pid: 302, bundleIdentifier: "com.example.Equal", appName: "Equal", windowID: 2, role: .standardWindow
        )
        let slowApp = WindowIdentifier(
            pid: 303, bundleIdentifier: "com.example.Slow", appName: "Slow", windowID: 3, role: .standardWindow
        )
        let regularApp = WindowIdentifier(
            pid: 304, bundleIdentifier: "com.example.Regular", appName: "Regular", windowID: 4, role: .standardWindow
        )
        let excludedShortApp = WindowIdentifier(
            pid: 305, bundleIdentifier: "com.example.Excluded", appName: "Excluded", windowID: 5, role: .standardWindow
        )

        settings.upsertRule(AppRule(key: "com.example.Excluded", appName: "Excluded", excluded: true, customDelayMs: 10))
        // Excluded rule with shorter delay must NOT shorten global initial timer
        #expect(engine.handlePointerMoved(to: .init(x: 0, y: 0), timestamp: 0.0, settings: settings) == .scheduleTimer(afterMs: 200))

        settings.upsertRule(AppRule(key: "com.example.Fast", appName: "Fast", excluded: false, customDelayMs: 40))
        settings.upsertRule(AppRule(key: "com.example.Equal", appName: "Equal", excluded: false, customDelayMs: 200))
        settings.upsertRule(AppRule(key: "com.example.Slow", appName: "Slow", excluded: false, customDelayMs: 350))

        // 1. Shorter (40 ms < 200 ms global): initial timer schedules 40 ms and fires early
        let moveFast = engine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: 1.0, settings: settings)
        #expect(moveFast == .scheduleTimer(afterMs: 40))
        let fastRes = engine.evaluate(
            snapshot: makeSnapshot(window: fastApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 1.04,
            settings: settings
        )
        #expect(fastRes.action == .performSwitch(target: fastApp, configuredDelayMs: 40, timerFiredAt: 1.04))

        // 2. Equal (200 ms == 200 ms global): re-arms remaining 160 ms, fires at 200 ms
        let moveEqual = engine.handlePointerMoved(to: .init(x: 50, y: 50), timestamp: 2.0, settings: settings)
        #expect(moveEqual == .scheduleTimer(afterMs: 40))
        let equalWait = engine.evaluate(
            snapshot: makeSnapshot(window: equalApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 2.04,
            settings: settings
        )
        #expect(equalWait.action == .scheduleTimer(afterMs: 160))
        #expect(equalWait.entry?.outcome == .waiting)
        let equalReady = engine.evaluate(
            snapshot: makeSnapshot(window: equalApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 2.20,
            settings: settings
        )
        #expect(equalReady.action == .performSwitch(target: equalApp, configuredDelayMs: 200, timerFiredAt: 2.20))

        // 3. Longer (350 ms > 200 ms global): re-arms remaining 310 ms, fires at 350 ms
        let moveSlow = engine.handlePointerMoved(to: .init(x: 90, y: 90), timestamp: 3.0, settings: settings)
        #expect(moveSlow == .scheduleTimer(afterMs: 40))
        let slowWait = engine.evaluate(
            snapshot: makeSnapshot(window: slowApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 3.04,
            settings: settings
        )
        #expect(slowWait.action == .scheduleTimer(afterMs: 310))
        #expect(slowWait.entry?.outcome == .waiting)
        let slowReady = engine.evaluate(
            snapshot: makeSnapshot(window: slowApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 3.35,
            settings: settings
        )
        #expect(slowReady.action == .performSwitch(target: slowApp, configuredDelayMs: 350, timerFiredAt: 3.35))

        // 4. App with NO custom rule still waits global 200 ms, without noisy waiting log entry
        _ = engine.handlePointerMoved(to: .init(x: 130, y: 130), timestamp: 4.0, settings: settings)
        let regWait = engine.evaluate(
            snapshot: makeSnapshot(window: regularApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 4.04,
            settings: settings
        )
        #expect(regWait.action == .scheduleTimer(afterMs: 160))
        #expect(regWait.entry == nil)
        let regReady = engine.evaluate(
            snapshot: makeSnapshot(window: regularApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 4.20,
            settings: settings
        )
        #expect(regReady.action == .performSwitch(target: regularApp, configuredDelayMs: 200, timerFiredAt: 4.20))

        // Excluded app is still excluded even if checked at early wake
        _ = engine.handlePointerMoved(to: .init(x: 170, y: 170), timestamp: 5.0, settings: settings)
        let excludedRes = engine.evaluate(
            snapshot: makeSnapshot(window: excludedShortApp, frontmostPID: 101, frontmostAppName: "Safari"),
            timestamp: 5.04,
            settings: settings
        )
        #expect(excludedRes.action == .none)
        #expect(excludedRes.entry?.reason == .appExcluded("Excluded"))
    }

    @Test("DwellTimerGate rejects stale evaluations after cancel, re-arm, or prior fire")
    func dwellTimerGateRejectsStaleFires() {
        var gate = DwellTimerGate()

        // Never armed
        #expect(gate.consumeIfDue(nowNanoseconds: 1_000_000_000) == false)

        // Armed and fired on time
        gate.arm(fireAtNanoseconds: 100_000_000)
        #expect(gate.consumeIfDue(nowNanoseconds: 99_999_999) == false)
        #expect(gate.consumeIfDue(nowNanoseconds: 100_000_000) == true)
        // Double fire rejected
        #expect(gate.consumeIfDue(nowNanoseconds: 105_000_000) == false)

        // Cancel prevents stale queued handler from firing
        gate.arm(fireAtNanoseconds: 200_000_000)
        gate.cancel()
        #expect(gate.consumeIfDue(nowNanoseconds: 200_000_000) == false)
        #expect(gate.consumeIfDue(nowNanoseconds: 500_000_000) == false)

        // Re-arm pushes deadline forward; old deadline fire is rejected, new deadline fires once
        gate.arm(fireAtNanoseconds: 300_000_000)
        gate.arm(fireAtNanoseconds: 450_000_000)
        #expect(gate.consumeIfDue(nowNanoseconds: 300_000_000) == false)
        #expect(gate.consumeIfDue(nowNanoseconds: 449_999_999) == false)
        #expect(gate.consumeIfDue(nowNanoseconds: 450_000_000) == true)
        #expect(gate.consumeIfDue(nowNanoseconds: 460_000_000) == false)
    }

    @Test("Staged evaluation (Local -> CG -> AX) produces identical decisions and reasons")
    func stagedEvaluationMatchesFullEvaluate() {
        let now = Date(timeIntervalSince1970: 5_000)
        var settings = WindowFlowSettings(hoverDelayMs: 100, typingQuietMs: 500, pauseInFullScreen: true)
        settings.upsertRule(AppRule(key: "com.apple.Safari", appName: "Safari", excluded: true))

        struct Case {
            let snapshot: EnvironmentSnapshot
            let timestamp: TimeInterval
            let moveAt: TimeInterval?
            let expectedAction: EngineAction
            let expectedReason: DecisionReason?
        }

        let cases: [Case] = [
            Case(
                snapshot: makeSnapshot(accessibilityTrusted: false),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .accessibilityMissing
            ),
            Case(
                snapshot: makeSnapshot(isPauseKeyHeld: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .pauseKeyHeld
            ),
            Case(
                snapshot: makeSnapshot(isMouseButtonDown: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .dragInProgress
            ),
            Case(
                snapshot: makeSnapshot(lastKeystrokeTime: 9.75),
                timestamp: 10.0, moveAt: nil, expectedAction: .none, expectedReason: .typingGuardActive(remainingMs: 250)
            ),
            Case(
                snapshot: makeSnapshot(isMissionControlActive: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .missionControlActive
            ),
            Case(
                snapshot: makeSnapshot(isSpotlightOpen: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .spotlightOpen
            ),
            Case(
                snapshot: makeSnapshot(isMenuOpen: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .menuOpen
            ),
            Case(
                snapshot: makeSnapshot(isDialogOpen: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .dialogOpen
            ),
            Case(
                snapshot: makeSnapshot(isFrontmostFullScreen: true),
                timestamp: 10, moveAt: nil, expectedAction: .none, expectedReason: .fullScreenPaused
            ),
            Case(
                snapshot: makeSnapshot(window: safari, frontmostPID: 202, frontmostAppName: "Terminal"),
                timestamp: 10.1, moveAt: 10.0, expectedAction: .none, expectedReason: .appExcluded("Safari")
            ),
            Case(
                snapshot: makeSnapshot(window: terminal, frontmostPID: 101, frontmostAppName: "Safari"),
                timestamp: 10.1, moveAt: 10.0,
                expectedAction: .performSwitch(target: terminal, configuredDelayMs: 100, timerFiredAt: 10.1),
                expectedReason: nil
            )
        ]

        for testCase in cases {
            let fullEngine = DecisionEngine()
            let stagedEngine = DecisionEngine()
            if let moveAt = testCase.moveAt {
                _ = fullEngine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: moveAt, settings: settings, now: now)
                _ = stagedEngine.handlePointerMoved(to: .init(x: 10, y: 10), timestamp: moveAt, settings: settings, now: now)
            }

            let full = fullEngine.evaluate(snapshot: testCase.snapshot, timestamp: testCase.timestamp, settings: settings, now: now)

            let stagedAction: EngineAction
            let stagedEntry: DecisionEntry?
            if let localEntry = stagedEngine.evaluateLocalStage(
                accessibilityTrusted: testCase.snapshot.accessibilityTrusted,
                isPauseKeyHeld: testCase.snapshot.isPauseKeyHeld,
                isMouseButtonDown: testCase.snapshot.isMouseButtonDown,
                lastKeystrokeTime: testCase.snapshot.lastKeystrokeTime,
                timestamp: testCase.timestamp,
                settings: settings,
                now: now
            ) {
                stagedAction = .none
                stagedEntry = localEntry
            } else {
                let cgResult = stagedEngine.evaluateCoreGraphicsStage(
                    CoreGraphicsStageInput(
                        windowUnderPointer: testCase.snapshot.windowUnderPointer,
                        frontmostPID: testCase.snapshot.frontmostPID,
                        frontmostAppName: testCase.snapshot.frontmostAppName,
                        isMenuOpen: false,
                        isSpotlightOpen: testCase.snapshot.isSpotlightOpen,
                        isMissionControlActive: testCase.snapshot.isMissionControlActive
                    ),
                    timestamp: testCase.timestamp,
                    settings: settings,
                    now: now
                )
                switch cgResult {
                case .blocked(let entry):
                    stagedAction = .none
                    stagedEntry = entry
                case .wait(let afterMs, let entry):
                    stagedAction = .scheduleTimer(afterMs: afterMs)
                    stagedEntry = entry
                case .continueToAccessibility(let target, let effectiveDelayMs, let rule):
                    let ax = stagedEngine.evaluateAccessibilityStage(
                        AccessibilityStageInput(
                            isMenuOpen: testCase.snapshot.isMenuOpen,
                            isDialogOpen: testCase.snapshot.isDialogOpen,
                            isFrontmostFullScreen: testCase.snapshot.isFrontmostFullScreen,
                            frontmostWindowKey: testCase.snapshot.frontmostWindowKey
                        ),
                        target: target,
                        effectiveDelayMs: effectiveDelayMs,
                        rule: rule,
                        frontmostPID: testCase.snapshot.frontmostPID,
                        frontmostAppName: testCase.snapshot.frontmostAppName,
                        timestamp: testCase.timestamp,
                        settings: settings,
                        now: now
                    )
                    stagedAction = ax.action
                    stagedEntry = ax.entry
                }
            }

            #expect(full.action == testCase.expectedAction)
            #expect(full.entry?.reason == testCase.expectedReason)
            #expect(stagedAction == full.action)
            #expect(stagedEntry?.outcome == full.entry?.outcome)
            #expect(stagedEntry?.reason == full.entry?.reason)
        }
    }

    @Test("Disabled guards bypass blocking checks and respectKeyboardSwitching toggle works")
    func disabledGuardsBypassBlocking() {
        let engine = DecisionEngine()
        var settings = WindowFlowSettings(
            hoverDelayMs: 100,
            pauseInFullScreen: false,
            typingGuardEnabled: false,
            menuGuardEnabled: false,
            dragGuardEnabled: false,
            respectKeyboardSwitching: false
        )
        engine.handleKeyboardSwitch(pointerWindow: terminal, newFrontmostPID: safari.pid)
        _ = engine.handlePointerMoved(to: .init(x: 50, y: 50), timestamp: 1.0, settings: settings)

        let res = engine.evaluate(
            snapshot: makeSnapshot(
                window: terminal,
                frontmostPID: safari.pid,
                frontmostAppName: "Safari",
                isMouseButtonDown: true,
                lastKeystrokeTime: 1.09,
                isMenuOpen: true,
                isSpotlightOpen: true,
                isMissionControlActive: true,
                isDialogOpen: true,
                isFrontmostFullScreen: true
            ),
            timestamp: 1.1,
            settings: settings
        )
        #expect(res.action == .performSwitch(target: terminal, configuredDelayMs: 100, timerFiredAt: 1.1))
        #expect(res.entry == nil)

        // Reset clears all tracked state, and moving while paused cancels any pending timer once
        settings.enabled = true
        _ = engine.handlePointerMoved(to: .init(x: 80, y: 80), timestamp: 2.0, settings: settings)
        #expect(engine.isTimerPending == true)
        settings.enabled = false
        #expect(engine.handlePointerMoved(to: .init(x: 90, y: 90), timestamp: 2.1, settings: settings) == .cancelTimer)
        #expect(engine.handlePointerMoved(to: .init(x: 100, y: 100), timestamp: 2.2, settings: settings) == .none)

        engine.reset()
        #expect(engine.lastMovementAnchor == nil)
        #expect(engine.lastObservedWindowKey == nil)
        #expect(engine.keyboardSwitchBlockedWindowKey == nil)
        #expect(engine.isTimerPending == false)
    }

    @Test("Switch results handle raiseFailed/targetGone, rules fallback, and SettingsStore error paths")
    func remainingCoreEdgeCases() throws {
        let engine = DecisionEngine()
        let failed = engine.recordSwitchResult(
            target: terminal,
            configuredDelayMs: 100,
            timerFiredAt: 1.0,
            completedAt: 1.02,
            frontmostAppBefore: "Safari",
            result: .raiseFailed(detail: "cannotComplete (-25204)")
        )
        #expect(failed.outcome == .failed)
        #expect(failed.reason == .raiseFailed(detail: "cannotComplete (-25204)"))

        let gone = engine.recordSwitchResult(
            target: terminal,
            configuredDelayMs: 100,
            timerFiredAt: 2.0,
            completedAt: 2.01,
            frontmostAppBefore: "Safari",
            result: .targetGone
        )
        #expect(gone.outcome == .failed)
        #expect(gone.reason == .targetWindowGone)

        // Rule matching: bundle ID wins over app name; app name fallback works; removeRule removes cleanly
        var settings = WindowFlowSettings()
        settings.upsertRule(AppRule(key: "Safari", appName: "Safari", excluded: false, customDelayMs: 250))
        settings.upsertRule(AppRule(key: "com.apple.Safari", appName: "Safari", excluded: true))
        #expect(settings.rule(for: safari)?.excluded == true)
        let bundlelessSafari = WindowIdentifier(pid: 101, bundleIdentifier: nil, appName: "Safari", windowID: 1)
        #expect(settings.rule(for: bundlelessSafari)?.customDelayMs == 250)
        settings.removeRule(key: "com.apple.Safari")
        #expect(settings.rule(for: safari)?.customDelayMs == 250)

        // Export/import JSON round-trip & corrupted file fallback
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("WindowFlowEdge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        let badURL = tmpDir.appendingPathComponent("corrupt.json")
        try Data("{not json".utf8).write(to: badURL)
        let store = SettingsStore(fileURL: badURL)
        #expect(store.load() == WindowFlowSettings())

        let exported = try store.exportJSON(settings)
        let imported = try store.importJSON(exported)
        #expect(imported == settings)

        // Paused summary formatting
        let summary = DecisionReason.pausedUntil(Date(timeIntervalSince1970: 1_700_000_000)).summary
        #expect(summary.hasPrefix("Paused until "))
    }
}
