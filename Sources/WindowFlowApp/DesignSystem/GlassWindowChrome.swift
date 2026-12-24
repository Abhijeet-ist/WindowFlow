import AppKit
import SwiftUI

/// Configures WindowFlow's `NSWindow` chrome for real translucent behind-window blur
/// while keeping window titles intact for VoiceOver and Mission Control and keeping
/// background dragging disabled so it never interferes with slider interactions.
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
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.hasShadow = true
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
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = false
        window.isReleasedWhenClosed = false
        window.hasShadow = true
        window.center()
    }

    /// Brings `window` forward and activates the accessory app using the non-deprecated API.
    static func activateAppAndShow(_ window: NSWindow) {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}

/// Real AppKit behind-window blur backing so desktop apps and wallpapers softly
/// refract through WindowFlow's Liquid Glass surfaces.
struct BehindWindowBlurView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.blendingMode = blendingMode
        view.state = .followsWindowActiveState
        view.material = material
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

/// Window background that shows behind-window blur normally and falls back to solid
/// `windowBackgroundColor` when Reduce Transparency is enabled.
struct GlassWindowBackground: View {
    var subtleTint: Color? = nil

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        } else {
            ZStack {
                BehindWindowBlurView(material: colorScheme == .dark ? .hudWindow : .underWindowBackground)
                if let subtleTint {
                    subtleTint
                } else {
                    (colorScheme == .dark ? Color.black.opacity(0.18) : Color.white.opacity(0.12))
                }
            }
            .ignoresSafeArea()
        }
    }
}
