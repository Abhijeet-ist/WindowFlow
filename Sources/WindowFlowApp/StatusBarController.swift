import AppKit
import Observation
import SwiftUI
import WindowFlowCore
import WindowFlowMac

/// Manages the macOS menu bar item with:
/// - Custom template icon where the back window fills/darkens when ON and turns hollow when OFF
/// - Single left-click toggles WindowFlow ON/OFF
/// - Double left-click (or right-click / Control-click) opens the dropdown menu
@MainActor
final class StatusBarController: NSObject, NSMenuDelegate, NSWindowDelegate {
    private let coordinator: AppCoordinator
    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private var pendingSingleClickWorkItem: DispatchWorkItem?

    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?

    // Cached template images so we never redraw unnecessarily
    private let activeIcon: NSImage
    private let inactiveIcon: NSImage
    private let warningIcon: NSImage
    private var lastRenderedIconState: AppCoordinator.StatusIconState?

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.activeIcon = Self.makeWindowPairIcon(filled: true)
        self.inactiveIcon = Self.makeWindowPairIcon(filled: false)
        self.warningIcon = Self.makeWarningIcon()
        super.init()

        menu.delegate = self
        configureButton()
        updateIcon()
        observeCoordinator()
    }

    // MARK: - Setup & Click Handling

    private func configureButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.toolTip = "WindowFlow — Click to toggle, double-click or right-click for menu"
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleOrPromptPermission()
            return
        }

        // Right-click or Control-click opens the dropdown immediately
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            cancelPendingSingleClick()
            showMenu()
            return
        }

        // Double left-click cancels the pending toggle and opens the dropdown
        if event.clickCount >= 2 {
            cancelPendingSingleClick()
            showMenu()
            return
        }

        // Single left-click waits briefly for a possible second click, then toggles ON/OFF
        cancelPendingSingleClick()
        let doubleClickWait = min(NSEvent.doubleClickInterval, 0.25)
        let workItem = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingSingleClickWorkItem = nil
                self?.toggleOrPromptPermission()
            }
        }
        pendingSingleClickWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + doubleClickWait, execute: workItem)
    }

    private func cancelPendingSingleClick() {
        pendingSingleClickWorkItem?.cancel()
        pendingSingleClickWorkItem = nil
    }

    private func toggleOrPromptPermission() {
        if !coordinator.isAccessibilityTrusted {
            coordinator.requestAccessibilityAccess()
            return
        }
        coordinator.toggleEnabled()
        updateIcon()
    }

    private func showMenu() {
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        // Detach immediately so future single/double clicks route back to our action handler
        statusItem.menu = nil
    }

    // MARK: - Observation & Icon State

    private func observeCoordinator() {
        withObservationTracking {
            // Only track icon state; menu contents are rebuilt lazily in menuNeedsUpdate(_:).
            _ = coordinator.statusIconState
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.updateIcon()
                self.observeCoordinator()
            }
        }
    }

    private func updateIcon() {
        guard let button = statusItem.button else { return }
        let state = coordinator.statusIconState
        guard state != lastRenderedIconState else { return }
        lastRenderedIconState = state

        switch state {
        case .active:
            button.image = activeIcon
            button.appearsDisabled = false
            button.setAccessibilityLabel("WindowFlow (On)")
        case .inactive:
            button.image = inactiveIcon
            button.appearsDisabled = false
            button.setAccessibilityLabel("WindowFlow (Off)")
        case .needsPermission:
            button.image = warningIcon
            button.appearsDisabled = false
            button.setAccessibilityLabel("WindowFlow (Needs Accessibility Permission)")
        }
    }

    // MARK: - Dynamic Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        coordinator.recheckAccessibility()
        rebuildMenu()
    }

    private func makeMenuSymbol(_ name: String, accessibilityDescription: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
        image?.isTemplate = true
        return image
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        let statusItem = NSMenuItem(title: coordinator.statusSummary, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        if !coordinator.isAccessibilityTrusted {
            let grantItem = NSMenuItem(
                title: "Grant Accessibility Permission…",
                action: #selector(requestAccessibility),
                keyEquivalent: ""
            )
            grantItem.image = makeMenuSymbol("exclamationmark.triangle", accessibilityDescription: "Permission required")
            grantItem.target = self
            menu.addItem(grantItem)
            menu.addItem(.separator())
        }

        let toggleItem = NSMenuItem(
            title: coordinator.settings.enabled ? "Turn Off" : "Turn On",
            action: #selector(toggleEnabled),
            keyEquivalent: "o"
        )
        toggleItem.keyEquivalentModifierMask = [.command]
        toggleItem.image = makeMenuSymbol("power", accessibilityDescription: "Toggle WindowFlow")
        toggleItem.target = self
        menu.addItem(toggleItem)

        if let pausedUntil = coordinator.settings.pausedUntil, pausedUntil > Date() {
            let resumeItem = NSMenuItem(title: "Resume Now", action: #selector(resumeNow), keyEquivalent: "")
            resumeItem.image = makeMenuSymbol("play.circle", accessibilityDescription: "Resume")
            resumeItem.target = self
            menu.addItem(resumeItem)
        } else {
            let pauseItem = NSMenuItem(title: "Pause for 1 Hour", action: #selector(pauseForOneHour), keyEquivalent: "")
            pauseItem.image = makeMenuSymbol("pause.circle", accessibilityDescription: "Pause for 1 hour")
            pauseItem.target = self
            menu.addItem(pauseItem)
        }

        menu.addItem(.separator())

        if coordinator.frontmostAppName != "—" {
            let isExcluded = coordinator.currentAppRule()?.excluded == true
            let ruleItem = NSMenuItem(
                title: isExcluded ? "Allow \(coordinator.frontmostAppName)" : "Exclude \(coordinator.frontmostAppName)",
                action: #selector(toggleCurrentAppRule),
                keyEquivalent: ""
            )
            ruleItem.image = makeMenuSymbol(
                isExcluded ? "eye" : "eye.slash",
                accessibilityDescription: isExcluded ? "Allow app" : "Exclude app"
            )
            ruleItem.target = self
            menu.addItem(ruleItem)
            menu.addItem(.separator())
        }

        let settingsItem = NSMenuItem(
            title: "Settings & Inspector…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.image = makeMenuSymbol("slider.horizontal.3", accessibilityDescription: "Settings")
        settingsItem.target = self
        menu.addItem(settingsItem)

        if !coordinator.settings.hasCompletedOnboarding {
            let onboardingItem = NSMenuItem(
                title: "First-Run Setup…",
                action: #selector(openOnboarding),
                keyEquivalent: ""
            )
            onboardingItem.image = makeMenuSymbol("sparkles", accessibilityDescription: "Setup")
            onboardingItem.target = self
            menu.addItem(onboardingItem)
        }

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit WindowFlow",
            action: #selector(quitApp),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        quitItem.target = self
        menu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func requestAccessibility() {
        coordinator.requestAccessibilityAccess()
    }

    @objc private func toggleEnabled() {
        coordinator.toggleEnabled()
        updateIcon()
    }

    @objc private func pauseForOneHour() {
        coordinator.pauseForOneHour()
        updateIcon()
    }

    @objc private func resumeNow() {
        coordinator.resumeNow()
        updateIcon()
    }

    @objc private func toggleCurrentAppRule() {
        coordinator.toggleRuleForCurrentApp()
    }

    @objc func openSettings() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: SettingsView(coordinator: coordinator))
            let window = NSWindow(contentViewController: hosting)
            GlassWindowChrome.configureSettingsWindow(window)
            window.delegate = self
            settingsWindow = window
        }
        if let settingsWindow {
            GlassWindowChrome.activateAppAndShow(settingsWindow)
        }
    }

    @objc func openOnboarding() {
        if onboardingWindow == nil {
            let hosting = NSHostingController(
                rootView: OnboardingView(coordinator: coordinator) { [weak self] in
                    self?.onboardingWindow?.close()
                }
            )
            let window = NSWindow(contentViewController: hosting)
            GlassWindowChrome.configureOnboardingWindow(window)
            window.delegate = self
            onboardingWindow = window
        }
        if let onboardingWindow {
            GlassWindowChrome.activateAppAndShow(onboardingWindow)
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        if closing === settingsWindow {
            coordinator.setInspectorVisible(false)
            closing.delegate = nil
            closing.contentViewController = nil
            settingsWindow = nil
        } else if closing === onboardingWindow {
            closing.delegate = nil
            closing.contentViewController = nil
            onboardingWindow = nil
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    // MARK: - Custom Template Icons

    /// Draws two overlapping rounded windows as an 18×18pt template NSImage.
    /// - `filled: true`  (ON): Back window is solidly filled/darkened; front window is crisp outline.
    /// - `filled: false` (OFF): Both windows are hollow outlines.
    private static func makeWindowPairIcon(filled: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let strokeWidth: CGFloat = 1.35
            let cornerRadius: CGFloat = 2.6

            // Back window (upper-right)
            let backRect = CGRect(x: 6.2, y: 5.8, width: 9.8, height: 9.2)
            let backPath = NSBezierPath(roundedRect: backRect, xRadius: cornerRadius, yRadius: cornerRadius)

            // Front window (lower-left)
            let frontRect = CGRect(x: 2.0, y: 2.8, width: 9.8, height: 9.2)
            let frontPath = NSBezierPath(roundedRect: frontRect, xRadius: cornerRadius, yRadius: cornerRadius)

            NSColor.black.setStroke()
            NSColor.black.setFill()

            if filled {
                // Solid darkened back window when WindowFlow is ON
                backPath.fill()
                backPath.lineWidth = strokeWidth
                backPath.stroke()
            } else {
                // Hollow outlined back window when WindowFlow is OFF
                backPath.lineWidth = strokeWidth
                backPath.stroke()
                // Subtle title-bar line on back window so it clearly reads as a window
                let backTitle = NSBezierPath()
                backTitle.move(to: NSPoint(x: backRect.minX + 1.0, y: backRect.maxY - 2.6))
                backTitle.line(to: NSPoint(x: backRect.maxX - 1.0, y: backRect.maxY - 2.6))
                backTitle.lineWidth = 1.0
                backTitle.stroke()
            }

            // Clear the front window interior (plus a hairline halo) so it cleanly overlaps the back window
            context.saveGState()
            context.setBlendMode(.clear)
            let cutoutPath = NSBezierPath(
                roundedRect: frontRect.insetBy(dx: filled ? -0.9 : 0.0, dy: filled ? -0.9 : 0.0),
                xRadius: cornerRadius + (filled ? 0.6 : 0.0),
                yRadius: cornerRadius + (filled ? 0.6 : 0.0)
            )
            cutoutPath.fill()
            context.restoreGState()

            // Stroke the front window
            frontPath.lineWidth = strokeWidth
            frontPath.stroke()

            // Tiny header dots on front window
            let dotY = frontRect.maxY - 2.6
            for i in 0..<3 {
                let dotRect = CGRect(x: frontRect.minX + 1.9 + CGFloat(i) * 1.9, y: dotY - 0.5, width: 1.0, height: 1.0)
                NSBezierPath(ovalIn: dotRect).fill()
            }

            return true
        }
        image.isTemplate = true
        return image
    }

    private static func makeWarningIcon() -> NSImage {
        let img = NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "Accessibility permission needed")
            ?? makeWindowPairIcon(filled: false)
        img.isTemplate = true
        return img
    }
}
