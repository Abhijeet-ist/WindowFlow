import AppKit
import SwiftUI

/// Layout, typography, and spacing tokens on a consistent 4 pt grid.
enum GlassMetrics {
    static let grid: CGFloat = 4
    static let spacingXS: CGFloat = 4
    static let spacingS: CGFloat = 8
    static let spacingM: CGFloat = 12
    static let spacingCardGap: CGFloat = 14
    static let spacingL: CGFloat = 16
    static let spacingXL: CGFloat = 20
    static let spacingXXL: CGFloat = 24

    static let radiusWindow: CGFloat = 24
    static let radiusCard: CGFloat = 20
    static let radiusNested: CGFloat = 16
    static let radiusSquircle: CGFloat = 10

    static let compactCircleSize: CGFloat = 30
    static let badgeCircleSize: CGFloat = 34
    static let heroCircleSize: CGFloat = 42
    static let iconSquircleSize: CGFloat = 32

    static let settingsDefaultSize = NSSize(width: 780, height: 560)
    static let settingsMinSize = NSSize(width: 700, height: 500)
    static let onboardingDefaultSize = NSSize(width: 620, height: 520)

    static let heroTitleFont = Font.system(size: 18, weight: .semibold)
    static let metricValueFont = Font.system(size: 20, weight: .semibold, design: .rounded).monospacedDigit()
    static let sectionEyebrowFont = Font.system(size: 11, weight: .semibold)
    static let rowLabelFont = Font.system(size: 13, weight: .medium)
    static let rowSubtitleFont = Font.system(size: 11, weight: .regular)
    static let telemetryFont = Font.system(size: 11, weight: .regular).monospacedDigit()
}

/// Shared spring and easing curves for cohesive, fluid transitions across the entire app.
/// Always paired with `accessibilityReduceMotion` checks.
enum GlassMotion {
    static let tabSlide = Animation.interactiveSpring(response: 0.36, dampingFraction: 0.84, blendDuration: 0.12)
    static let tabContent = Animation.spring(response: 0.34, dampingFraction: 0.88)
    static let stateToggle = Animation.spring(response: 0.30, dampingFraction: 0.82)
    static let cardHover = Animation.easeOut(duration: 0.18)
    static let dragLift = Animation.interactiveSpring(response: 0.22, dampingFraction: 0.78)
    static let dragSettle = Animation.spring(response: 0.26, dampingFraction: 0.80)
    static let stepFlow = Animation.spring(response: 0.38, dampingFraction: 0.86)
}

/// Adaptive Light ("Ice Mist") and Dark ("Obsidian Slate") color tokens.
/// Light-mode accent and status colors are darkened for >= 4.5:1 contrast.
enum GlassColors {
    /// Accent for rings, icons, and text.
    static func accent(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x81 / 255, green: 0x8C / 255, blue: 0xF8 / 255) // #818CF8
            : Color(red: 0x4F / 255, green: 0x46 / 255, blue: 0xE5 / 255) // #4F46E5
    }

    /// Background tint for white-text primary buttons in both Light and Dark modes.
    static let accentButtonTint = Color(red: 0x4F / 255, green: 0x46 / 255, blue: 0xE5 / 255) // #4F46E5

    /// Soft indigo/violet glow reserved for active preset rings and Onboarding Practice preview.
    static func accentGlow(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0xA7 / 255, green: 0x8B / 255, blue: 0xFA / 255, opacity: 0.34) // #A78BFA
            : Color(red: 0x7C / 255, green: 0x6A / 255, blue: 0xF6 / 255, opacity: 0.28) // #7C6AF6
    }

    static func statusActive(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x34 / 255, green: 0xD3 / 255, blue: 0x99 / 255) // #34D399
            : Color(red: 0x16 / 255, green: 0x65 / 255, blue: 0x34 / 255) // #166534
    }

    static func statusWarning(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0xFB / 255, green: 0xBF / 255, blue: 0x24 / 255) // #FBBF24
            : Color(red: 0x92 / 255, green: 0x40 / 255, blue: 0x0E / 255) // #92400E
    }

    static func statusDanger(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0xF8 / 255, green: 0x71 / 255, blue: 0x71 / 255) // #F87171
            : Color(red: 0xB9 / 255, green: 0x1C / 255, blue: 0x1C / 255) // #B91C1C
    }

    static func statusInfo(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x60 / 255, green: 0xA5 / 255, blue: 0xFA / 255) // #60A5FA
            : Color(red: 0x1D / 255, green: 0x4E / 255, blue: 0xD8 / 255) // #1D4ED8
    }

    // MARK: - Surface & Optical Specular Rim Tokens

    static func cardFill(for scheme: ColorScheme, elevated: Bool = false) -> Color {
        if scheme == .dark {
            return Color.white.opacity(elevated ? 0.08 : 0.045)
        } else {
            return Color.white.opacity(elevated ? 0.48 : 0.34)
        }
    }

    static func cardBorder(for scheme: ColorScheme, increasedContrast: Bool) -> Color {
        if increasedContrast {
            return Color(nsColor: .separatorColor)
        }
        return scheme == .dark
            ? Color.white.opacity(0.18)
            : Color.white.opacity(0.65)
    }

    /// Directional Control-Center-style optical rim gradient (bright top-left & bottom-right arcs).
    static func fallbackRimGradient(for scheme: ColorScheme, increasedContrast: Bool) -> LinearGradient {
        let boost = increasedContrast ? 0.22 : 0.0
        if scheme == .dark {
            return LinearGradient(
                colors: [
                    Color.white.opacity(min(1, 0.38 + boost)),
                    Color.white.opacity(min(1, 0.07 + boost * 0.4)),
                    Color.white.opacity(min(1, 0.22 + boost)),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            return LinearGradient(
                colors: [
                    Color.white.opacity(0.92),
                    Color.white.opacity(0.26),
                    Color.white.opacity(0.68),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    // MARK: - Onboarding-Only Ambient Canvas Tokens

    static func onboardingCanvasTop(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x0D / 255, green: 0x11 / 255, blue: 0x1A / 255, opacity: 0.35)
            : Color(red: 0xEE / 255, green: 0xF1 / 255, blue: 0xF8 / 255, opacity: 0.32)
    }

    static func onboardingCanvasBottom(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x15 / 255, green: 0x18 / 255, blue: 0x29 / 255, opacity: 0.32)
            : Color(red: 0xE3 / 255, green: 0xE6 / 255, blue: 0xF4 / 255, opacity: 0.28)
    }

    static func onboardingOrbPrimary(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x63 / 255, green: 0x66 / 255, blue: 0xF1 / 255, opacity: 0.16)
            : Color(red: 0x7C / 255, green: 0x83 / 255, blue: 0xFF / 255, opacity: 0.14)
    }

    static func onboardingOrbSecondary(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0x8B / 255, green: 0x5C / 255, blue: 0xF6 / 255, opacity: 0.11)
            : Color(red: 0xB0 / 255, green: 0x84 / 255, blue: 0xF5 / 255, opacity: 0.10)
    }
}

// MARK: - Availability-Gated Control & Glass Surface Styles

private struct WFGlassButtonStyleModifier: ViewModifier {
    let prominent: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content
                    .buttonStyle(.glassProminent)
                    .tint(GlassColors.accentButtonTint)
            } else {
                content
                    .buttonStyle(.glass)
            }
        } else {
            if prominent {
                content
                    .buttonStyle(.borderedProminent)
                    .tint(GlassColors.accentButtonTint)
            } else {
                content
                    .buttonStyle(.bordered)
            }
        }
    }
}

/// Applies genuine native macOS 26+ Liquid Glass (`Glass.regular` / `.clear`) with an
/// optical specular rim fallback on macOS 14–15 and a solid surface when Reduce Transparency is on.
private struct WFControlGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let interactive: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
        } else if #available(macOS 26.0, *) {
            let base = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            content
                .background {
                    shape
                        .fill(Color.clear)
                        .glassEffect(base.interactive(interactive), in: shape)
                }
                .overlay(
                    shape.strokeBorder(
                        GlassColors.fallbackRimGradient(
                            for: colorScheme,
                            increasedContrast: contrast == .increased
                        ),
                        lineWidth: contrast == .increased ? 1.0 : 0.75
                    )
                )
        } else {
            content
                .background(.thinMaterial, in: shape)
                .overlay(
                    shape.strokeBorder(
                        GlassColors.fallbackRimGradient(
                            for: colorScheme,
                            increasedContrast: contrast == .increased
                        ),
                        lineWidth: 0.75
                    )
                )
        }
    }
}

/// Renders Control-Center-style translucent glass with crisp specular rim lighting
/// without `.glassEffect(.clear)` sibling/header refraction artifacts during scrolling.
/// Falls back to solid `controlBackgroundColor` when Reduce Transparency is enabled.
private struct WFCardGlassSurfaceModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let elevated: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let increasedContrast = contrast == .increased
        if reduceTransparency {
            content
                .background {
                    shape
                        .fill(Color(nsColor: .controlBackgroundColor))
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(0.10))
                            }
                        }
                }
                .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
        } else {
            content
                .background {
                    shape
                        .fill(
                            colorScheme == .dark
                                ? Color.white.opacity(elevated ? 0.085 : 0.06)
                                : Color.white.opacity(elevated ? 0.62 : 0.48)
                        )
                        .overlay {
                            // Subtle top-left optical sheen like Control Center glass panels.
                            shape.fill(
                                LinearGradient(
                                    colors: [
                                        Color.white.opacity(colorScheme == .dark ? 0.09 : 0.35),
                                        Color.clear,
                                        Color.black.opacity(colorScheme == .dark ? 0.08 : 0.02),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        }
                        .overlay {
                            if let tint {
                                shape.fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
                            }
                        }
                }
                .overlay(
                    shape.strokeBorder(
                        GlassColors.fallbackRimGradient(
                            for: colorScheme,
                            increasedContrast: increasedContrast
                        ),
                        lineWidth: increasedContrast ? 1.1 : 0.85
                    )
                )
                .shadow(
                    color: .black.opacity(colorScheme == .dark ? 0.26 : 0.07),
                    radius: elevated ? 12 : 8,
                    y: elevated ? 4 : 2
                )
        }
    }
}

extension View {
    /// Native Liquid Glass button on macOS 26+, standard bordered button on macOS 14–15.
    func wfGlassButtonStyle(prominent: Bool = false) -> some View {
        modifier(WFGlassButtonStyleModifier(prominent: prominent))
    }

    /// Native Liquid Glass effect for interactive controls, pills, and floating chrome.
    func wfControlGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = true
    ) -> some View {
        modifier(WFControlGlassSurfaceModifier(shape: shape, tint: tint, interactive: interactive))
    }

    /// Control-Center-style translucent glass surface for WindowFlow cards and tiles.
    func wfCardGlassSurface<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        elevated: Bool = false
    ) -> some View {
        modifier(WFCardGlassSurfaceModifier(shape: shape, tint: tint, elevated: elevated))
    }

    /// Runs an animation only when Reduce Motion is disabled.
    func wfAnimation<V: Equatable>(_ animation: Animation, value: V, reduceMotion: Bool) -> some View {
        self.animation(reduceMotion ? nil : animation, value: value)
    }
}
