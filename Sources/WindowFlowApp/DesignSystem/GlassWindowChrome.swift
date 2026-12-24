import AppKit

/// Configures WindowFlow's `NSWindow` chrome while keeping window titles intact for
/// VoiceOver and Mission Control and keeping background dragging disabled so it never
/// interferes with slider interactions.
@MainActor
enum GlassWindowChrome {
    static func configureSettingsWindow(
        _ window: NSWindow,
        size: NSSize = GlassMetrics.settingsDefaultSize,
        minSize: NSSize = GlassMetrics.settingsMinSize
    ) {
        window.title = "WindowFlow Settings"
        window.setContentSize(size)
        window.minSize = minSize
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.toolbarStyle = .unified
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.center()
    }

    static func configureOnboardingWindow(
        _ window: NSWindow,
        size: NSSize = GlassMetrics.onboardingDefaultSize
    ) {
        window.title = "Welcome to WindowFlow"
        window.setContentSize(size)
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.center()
    }

    /// Brings `window` forward and activates the accessory app using the non-deprecated API.
    static func activateAppAndShow(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
