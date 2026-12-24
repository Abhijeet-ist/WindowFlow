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
}
