import AppKit
import Foundation
import Observation
import ServiceManagement
import WindowFlowCore

/// Bridges the pure `DecisionEngine`, macOS `InputMonitor` and `WindowService`,
/// `DecisionLog`, and `SettingsStore` for the SwiftUI menu bar app.
@MainActor
@Observable
public final class AppCoordinator {
    public var settings: WindowFlowSettings
    public private(set) var isAccessibilityTrusted: Bool
    public private(set) var recentEntries: [DecisionEntry] = []
    public private(set) var frontmostAppName: String = "—"
    public private(set) var frontmostBundleID: String?
    public private(set) var isMonitoring: Bool = false
    public private(set) var pickerCountdown: Int?
    public private(set) var lastStatusMessage: String?
    @ObservationIgnored
    public private(set) var isInspectorVisible: Bool = false

    public let decisionLog = DecisionLog(capacity: 250)
    public let settingsStore: SettingsStore
    public let engine = DecisionEngine()
    public let windowService = WindowService()
    public let inputMonitor = InputMonitor()

    private var dwellTimer: DispatchSourceTimer?
    private var dwellTimerGate = DwellTimerGate()
    private var permissionTimer: Timer?
    private var pickerTimer: Timer?
    private var pauseExpiryTimer: DispatchSourceTimer?
    private var wakeObserver: NSObjectProtocol?
    private var activationObserver: NSObjectProtocol?
    private var terminationObserver: NSObjectProtocol?
    private var accessibilityNotificationObserver: NSObjectProtocol?
    private var screenParametersObserver: NSObjectProtocol?
    private let settingsIOQueue = DispatchQueue(label: "com.windowflow.settings-io", qos: .utility)
    private var pendingSaveWorkItem: DispatchWorkItem?
    private var pendingSettingsSnapshot: WindowFlowSettings?

    public init(settingsStore: SettingsStore = SettingsStore()) {
        self.settingsStore = settingsStore
        self.settings = settingsStore.load()
        self.isAccessibilityTrusted = WindowService.isAccessibilityTrusted()
        self.inputMonitor.pauseKey = settings.pauseKey
        self.inputMonitor.typingGuardEnabled = settings.typingGuardEnabled

        refreshFrontmostApp()
        configureCallbacks()
        observeWorkspaceAndAccessibility()
        syncPermissionWatcher()
        syncMonitoringState()
    }

    isolated deinit {
        pendingSaveWorkItem?.cancel()
        dwellTimer?.cancel()
        permissionTimer?.invalidate()
        pauseExpiryTimer?.cancel()
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        if let activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(activationObserver)
        }
        if let terminationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(terminationObserver)
        }
        if let accessibilityNotificationObserver {
            DistributedNotificationCenter.default().removeObserver(accessibilityNotificationObserver)
        }
        if let screenParametersObserver {
            NotificationCenter.default.removeObserver(screenParametersObserver)
        }
    }

    public enum StatusIconState: Equatable, Sendable {
        case active
        case inactive
        case needsPermission
    }

    public var isCurrentlyPaused: Bool {
        settings.isPaused(at: Date())
    }

    public var statusIconState: StatusIconState {
        if !isAccessibilityTrusted {
            return .needsPermission
        }
        if !settings.enabled || isCurrentlyPaused {
            return .inactive
        }
        return .active
    }

    public var menuBarSymbolName: String {
        switch statusIconState {
        case .needsPermission:
            return "exclamationmark.triangle.fill"
        case .inactive:
            return "pause.circle"
        case .active:
            return "macwindow.on.rectangle"
        }
    }

    public var statusSummary: String {
        if !isAccessibilityTrusted {
            return "Needs Accessibility permission"
        }
        if !settings.enabled {
            return "Turned off"
        }
        if let pausedUntil = settings.pausedUntil, pausedUntil > Date() {
            return "Paused until \(pausedUntil.formatted(date: .omitted, time: .shortened))"
        }
        return "Active · \(settings.hoverDelayMs) ms delay"
    }

    // MARK: - Settings Mutations

    public func updateSettings(_ mutate: (inout WindowFlowSettings) -> Void) {
        mutate(&settings)
        inputMonitor.pauseKey = settings.pauseKey
        inputMonitor.typingGuardEnabled = settings.typingGuardEnabled
        scheduleSettingsSave(settings)
        syncMonitoringState()
    }

    private func scheduleSettingsSave(_ snapshot: WindowFlowSettings) {
        pendingSettingsSnapshot = snapshot
        pendingSaveWorkItem?.cancel()

        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pendingSaveWorkItem = nil
                guard let toSave = self.pendingSettingsSnapshot else { return }
                self.pendingSettingsSnapshot = nil
                let store = self.settingsStore
                self.settingsIOQueue.async { [weak self] in
                    do {
                        try store.save(toSave)
                    } catch {
                        let message = "Could not save settings: \(error.localizedDescription)"
                        DispatchQueue.main.async { [weak self] in
                            self?.lastStatusMessage = message
                        }
                    }
                }
            }
        }
        pendingSaveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(300), execute: item)
    }

    /// Synchronously flushes any debounced settings save onto the serial I/O queue.
    /// Call from `applicationWillTerminate` so pending changes are persisted without reordering.
    public func flushPendingSettingsSave() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        let toSave = pendingSettingsSnapshot
        pendingSettingsSnapshot = nil
        let store = settingsStore
        settingsIOQueue.sync {
            if let toSave {
                try? store.save(toSave)
            }
        }
    }

    public func applyPreset(_ preset: DelayPreset) {
        updateSettings { $0.apply(preset: preset) }
    }

    public func toggleEnabled() {
        updateSettings {
            $0.enabled.toggle()
            if $0.enabled {
                $0.pausedUntil = nil
            }
        }
    }

    public func pauseForOneHour() {
        updateSettings {
            $0.enabled = true
            $0.pausedUntil = Date().addingTimeInterval(3600)
        }
    }

    public func resumeNow() {
        updateSettings {
            $0.enabled = true
            $0.pausedUntil = nil
        }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            updateSettings { $0.launchAtLogin = enabled }
            lastStatusMessage = nil
        } catch {
            lastStatusMessage = "Launch at login requires a packaged app bundle: \(error.localizedDescription)"
        }
    }

    public func toggleRuleForCurrentApp() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let name = app.localizedName else { return }
        let key = app.bundleIdentifier ?? name
        updateSettings { s in
            if let existing = s.appRules.first(where: { $0.key == key }) {
                s.upsertRule(AppRule(
                    key: key,
                    appName: name,
                    excluded: !existing.excluded,
                    customDelayMs: existing.customDelayMs
                ))
            } else {
                s.upsertRule(AppRule(key: key, appName: name, excluded: true))
            }
        }
    }

    public func currentAppRule() -> AppRule? {
        if let bundleID = frontmostBundleID,
           let match = settings.appRules.first(where: { $0.key == bundleID }) {
            return match
        }
        return settings.appRules.first(where: { $0.key == frontmostAppName })
    }

    public func startPointToAddAppRule(seconds: Int = 3) {
        pickerTimer?.invalidate()
        pickerCountdown = seconds
        lastStatusMessage = "Hover over the app you want to add..."

        pickerTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let remaining = self.pickerCountdown else {
                    self.pickerTimer?.invalidate()
                    self.pickerTimer = nil
                    return
                }
                if remaining <= 1 {
                    self.pickerTimer?.invalidate()
                    self.pickerTimer = nil
                    self.pickerCountdown = nil
                    let point = NSEvent.mouseLocation
                    self.windowService.queue.async { [weak self] in
                        let window = self?.windowService.findWindowUnderPointer(appKitPoint: point)
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            guard let window, !window.isSystemSurface else {
                                self.lastStatusMessage = "No app window found under the pointer."
                                return
                            }
                            let key = window.ruleKey
                            if !self.settings.appRules.contains(where: { $0.key == key }) {
                                self.updateSettings {
                                    $0.upsertRule(AppRule(key: key, appName: window.appName, excluded: true))
                                }
                            }
                            self.lastStatusMessage = "Added rule for \(window.appName)."
                        }
                    }
                } else {
                    self.pickerCountdown = remaining - 1
                }
            }
        }
    }

    // MARK: - Permissions

    public func requestAccessibilityAccess() {
        WindowService.promptAccessibilityPermission()
        WindowService.openAccessibilitySettings()
    }

    public func recheckAccessibility() {
        applyAccessibilityTrust(WindowService.isAccessibilityTrusted())
    }

    private func applyAccessibilityTrust(_ trusted: Bool) {
        if trusted != isAccessibilityTrusted {
            isAccessibilityTrusted = trusted
            if !trusted {
                recordEntry(DecisionEntry(outcome: .skipped, reason: .accessibilityMissing))
            }
            syncPermissionWatcher()
            syncMonitoringState()
        } else {
            syncPermissionWatcher()
        }
    }

    // MARK: - Inspector Actions

    public func setInspectorVisible(_ visible: Bool) {
        isInspectorVisible = visible
        if visible {
            recentEntries = decisionLog.entries
        } else if !recentEntries.isEmpty {
            recentEntries = []
        }
    }

    public func clearLog() {
        decisionLog.clear()
        recentEntries = []
    }

    public func copyInspectorReport() {
        let report = decisionLog.formattedReport(settings: settings)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(report, forType: .string)
        lastStatusMessage = "Copied Inspector report to clipboard."
    }

    public func logStats() -> (switched: Int, skipped: Int, waiting: Int, failed: Int, p95AddedLatencyMs: Double?) {
        decisionLog.stats()
    }

    // MARK: - Internal Wiring

    private func configureCallbacks() {
        // NSEvent global monitor callbacks registered on the main run loop execute on the main thread.
        inputMonitor.onPointerMoved = { [weak self] point, timestamp in
            if Thread.isMainThread {
                MainActor.assumeIsolated {
                    self?.handlePointerMoved(appKitPoint: point, timestamp: timestamp)
                }
            } else {
                DispatchQueue.main.async { [weak self] in
                    self?.handlePointerMoved(appKitPoint: point, timestamp: timestamp)
                }
            }
        }

        inputMonitor.onAppActivatedBySystem = { [weak self] newPID in
            guard let self else { return }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.refreshFrontmostApp()
                guard self.settings.respectKeyboardSwitching else { return }
                let mouse = NSEvent.mouseLocation
                self.windowService.queue.async { [weak self] in
                    let pointerWindow = self?.windowService.findWindowUnderPointer(appKitPoint: mouse)
                    Task { @MainActor [weak self] in
                        self?.engine.handleKeyboardSwitch(pointerWindow: pointerWindow, newFrontmostPID: newPID)
                    }
                }
            }
        }
    }

    private func handlePointerMoved(appKitPoint: NSPoint, timestamp: TimeInterval) {
        let cg = WindowService.cgPoint(fromAppKitScreenPoint: appKitPoint)
        let now = settings.pausedUntil != nil ? Date() : .distantPast
        let action = engine.handlePointerMoved(
            to: PointerPoint(x: Double(cg.x), y: Double(cg.y)),
            timestamp: timestamp,
            settings: settings,
            now: now
        )
        handleEngineAction(action)
    }

    private func syncPermissionWatcher() {
        if isAccessibilityTrusted {
            permissionTimer?.invalidate()
            permissionTimer = nil
            return
        }
        guard permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recheckAccessibility()
            }
        }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    private func observeWorkspaceAndAccessibility() {
        let workspaceCenter = NSWorkspace.shared.notificationCenter

        wakeObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recheckAccessibility()
                self?.syncMonitoringState()
            }
        }

        // Always-on activation observer replaces 1.5s frontmost-app polling and
        // immediately catches Accessibility changes when returning from System Settings.
        activationObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self else { return }
                if let app {
                    self.frontmostAppName = app.localizedName ?? "—"
                    self.frontmostBundleID = app.bundleIdentifier
                } else {
                    self.refreshFrontmostApp()
                }
                self.recheckAccessibility()
            }
        }

        // Always-on termination observer evicts PID -> bundleID cache entries (PIDs are reused).
        terminationObserver = workspaceCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let pid = app.processIdentifier
            self?.windowService.evictCachedPID(pid)
        }

        // Supplementary hint only; never relied on alone.
        accessibilityNotificationObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.recheckAccessibility()
            }
        }

        screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { _ in
            WindowService.refreshPrimaryDisplayHeight()
        }
        WindowService.refreshPrimaryDisplayHeight()
    }

    private func refreshFrontmostApp() {
        let front = NSWorkspace.shared.frontmostApplication
        frontmostAppName = front?.localizedName ?? "—"
        frontmostBundleID = front?.bundleIdentifier
    }

    private func syncMonitoringState(now: Date = Date()) {
        if settings.enabled, let pausedUntil = settings.pausedUntil, pausedUntil <= now {
            settings.pausedUntil = nil
            scheduleSettingsSave(settings)
        }

        syncPauseExpiryTimer(now: now)

        let shouldMonitor = isAccessibilityTrusted && settings.enabled && !settings.isPaused(at: now)
        if shouldMonitor && !isMonitoring {
            inputMonitor.start()
            isMonitoring = true
        } else if !shouldMonitor && isMonitoring {
            cancelDwellTimer()
            inputMonitor.stop()
            isMonitoring = false
        }
    }

    private func syncPauseExpiryTimer(now: Date) {
        pauseExpiryTimer?.cancel()
        pauseExpiryTimer = nil

        guard let remaining = settings.remainingPauseInterval(at: now) else { return }
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(wallDeadline: .now() + remaining, leeway: .seconds(1))
        timer.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.pauseExpiryTimer = nil
                self?.syncMonitoringState()
            }
        }
        pauseExpiryTimer = timer
        timer.resume()
    }

    private func handleEngineAction(
        _ action: EngineAction,
        targetBounds: WindowBounds? = nil,
        targetToken: UInt64? = nil
    ) {
        switch action {
        case .none:
            releaseTargetToken(targetToken)
        case .cancelTimer:
            releaseTargetToken(targetToken)
            cancelDwellTimer()
        case .scheduleTimer(let afterMs):
            releaseTargetToken(targetToken)
            scheduleDwellTimer(afterMs: afterMs)
        case .performSwitch(let target, let configuredDelayMs, let timerFiredAt):
            executeSwitch(
                target: target,
                configuredDelayMs: configuredDelayMs,
                timerFiredAt: timerFiredAt,
                targetBounds: targetBounds,
                targetToken: targetToken
            )
        }
    }

    private func releaseTargetToken(_ token: UInt64?) {
        guard let token else { return }
        windowService.queue.async { [weak self] in
            self?.windowService.releaseCapturedTarget(token: token)
        }
    }

    private func scheduleDwellTimer(afterMs: Int) {
        let timer: DispatchSourceTimer
        if let existing = dwellTimer {
            timer = existing
        } else {
            let created = DispatchSource.makeTimerSource(queue: .main)
            created.setEventHandler { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    guard self.dwellTimerGate.consumeIfDue(nowNanoseconds: DispatchTime.now().uptimeNanoseconds) else {
                        return
                    }
                    self.evaluateNow()
                }
            }
            created.resume()
            dwellTimer = created
            timer = created
        }

        let deadline = DispatchTime.now() + .milliseconds(max(1, afterMs))
        dwellTimerGate.arm(fireAtNanoseconds: deadline.uptimeNanoseconds)
        timer.schedule(deadline: deadline, repeating: .never, leeway: .milliseconds(5))
    }

    private func cancelDwellTimer() {
        dwellTimerGate.cancel()
        dwellTimer?.schedule(deadline: .distantFuture, repeating: .never)
    }

    private func evaluateNow() {
        let now = Date()
        let timestamp = ProcessInfo.processInfo.systemUptime
        let trusted = WindowService.isAccessibilityTrusted()
        applyAccessibilityTrust(trusted)

        let pauseHeld = inputMonitor.isPauseKeyHeld
        let buttonDown = inputMonitor.isMouseButtonDown
        let lastKey = inputMonitor.lastKeystrokeTime
        let settingsCopy = settings

        // Stage A (Main thread, 0 CG / 0 AX IPC)
        if let localEntry = engine.evaluateLocalStage(
            accessibilityTrusted: trusted,
            isPauseKeyHeld: pauseHeld,
            isMouseButtonDown: buttonDown,
            lastKeystrokeTime: lastKey,
            timestamp: timestamp,
            settings: settingsCopy,
            now: now,
            frontmostAppName: frontmostAppName
        ) {
            recordEntry(localEntry)
            return
        }

        let fetchTitle = isInspectorVisible
        let mouse = NSEvent.mouseLocation

        // Stage B (Background serial queue, CG only, 0 AX IPC)
        windowService.queue.async { [weak self] in
            guard let self else { return }
            let cg = self.windowService.inspectCoreGraphics(
                appKitPoint: mouse,
                checkMenuGuard: settingsCopy.menuGuardEnabled
            )
            let cgTimestamp = ProcessInfo.processInfo.systemUptime

            Task { @MainActor [weak self] in
                guard let self else { return }
                let cgResult = self.engine.evaluateCoreGraphicsStage(
                    CoreGraphicsStageInput(
                        windowUnderPointer: cg.window,
                        frontmostPID: cg.frontmostPID,
                        frontmostAppName: cg.frontmostAppName,
                        isMenuOpen: cg.isMenuOpen,
                        isSpotlightOpen: cg.isSpotlightOpen,
                        isMissionControlActive: cg.isMissionControlActive
                    ),
                    timestamp: cgTimestamp,
                    settings: settingsCopy,
                    now: now
                )

                switch cgResult {
                case .blocked(let entry):
                    if let entry { self.recordEntry(entry) }
                case .wait(let afterMs, let entry):
                    if let entry { self.recordEntry(entry) }
                    self.scheduleDwellTimer(afterMs: afterMs)
                case .continueToAccessibility(let target, let effectiveDelayMs, let rule):
                    // Stage C (Background serial queue, AX only for enabled guards)
                    self.windowService.queue.async { [weak self] in
                        guard let self else { return }
                        let ax = self.windowService.inspectAccessibility(
                            target: target,
                            targetBounds: cg.bounds,
                            cgPoint: cg.cgPoint,
                            frontmostPID: cg.frontmostPID,
                            menuGuardEnabled: settingsCopy.menuGuardEnabled,
                            pauseInFullScreen: settingsCopy.pauseInFullScreen,
                            fetchTitle: fetchTitle
                        )
                        let axTimestamp = ProcessInfo.processInfo.systemUptime

                        var enrichedTarget = target
                        if let title = ax.resolvedTitle {
                            enrichedTarget.windowTitle = title
                        }

                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let final = self.engine.evaluateAccessibilityStage(
                                ax.stageInput,
                                target: enrichedTarget,
                                effectiveDelayMs: effectiveDelayMs,
                                rule: rule,
                                frontmostPID: cg.frontmostPID,
                                frontmostAppName: cg.frontmostAppName,
                                timestamp: axTimestamp,
                                settings: settingsCopy,
                                now: now
                            )
                            if let entry = final.entry {
                                self.recordEntry(entry)
                            }
                            self.handleEngineAction(
                                final.action,
                                targetBounds: cg.bounds,
                                targetToken: ax.targetToken
                            )
                        }
                    }
                }
            }
        }
    }

    private func executeSwitch(
        target: WindowIdentifier,
        configuredDelayMs: Int,
        timerFiredAt: TimeInterval,
        targetBounds: WindowBounds? = nil,
        targetToken: UInt64? = nil
    ) {
        let frontBefore = frontmostAppName
        inputMonitor.expectWindowFlowActivation(pid: target.pid)

        windowService.queue.async { [weak self] in
            guard let self else { return }
            let result = self.windowService.raiseAndActivate(
                target: target,
                targetBounds: targetBounds,
                targetToken: targetToken
            )
            let completedAt = ProcessInfo.processInfo.systemUptime

            Task { @MainActor [weak self] in
                guard let self else { return }
                let entry = self.engine.recordSwitchResult(
                    target: target,
                    configuredDelayMs: configuredDelayMs,
                    timerFiredAt: timerFiredAt,
                    completedAt: completedAt,
                    frontmostAppBefore: frontBefore,
                    result: result
                )
                self.recordEntry(entry)
                self.refreshFrontmostApp()
            }
        }
    }

    private func recordEntry(_ entry: DecisionEntry) {
        decisionLog.append(entry)
        if isInspectorVisible {
            recentEntries = decisionLog.entries
        }
    }
}
