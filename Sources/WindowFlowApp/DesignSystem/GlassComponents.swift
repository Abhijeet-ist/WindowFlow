import SwiftUI

/// Rounded content card using standard materials or solid fills (never `.glassEffect`).
/// Specular rim styling is applied only on the macOS 14–15 fallback.
struct SurfaceCard<Content: View, Trailing: View>: View {
    private let title: String?
    private let tint: Color?
    private let elevated: Bool
    private let padding: CGFloat
    private let trailing: Trailing
    private let content: Content

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    init(
        title: String? = nil,
        tint: Color? = nil,
        elevated: Bool = false,
        padding: CGFloat = GlassMetrics.spacingL,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.tint = tint
        self.elevated = elevated
        self.padding = padding
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusCard, style: .continuous)
        let increasedContrast = contrast == .increased

        VStack(alignment: .leading, spacing: GlassMetrics.spacingM) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(GlassMetrics.sectionEyebrowFont)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: GlassMetrics.spacingS)
                    trailing
                }
            }
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            cardBackground(shape: shape)
        }
        .overlay {
            cardBorder(shape: shape, increasedContrast: increasedContrast)
        }
    }

    @ViewBuilder
    private func cardBackground(shape: RoundedRectangle) -> some View {
        if reduceTransparency {
            shape
                .fill(Color(nsColor: .controlBackgroundColor))
                .overlay {
                    if let tint {
                        shape.fill(tint.opacity(0.10))
                    }
                }
        } else {
            shape
                .fill(.regularMaterial)
                .overlay {
                    shape.fill(GlassColors.cardFill(for: colorScheme, elevated: elevated))
                }
                .overlay {
                    if let tint {
                        shape.fill(tint.opacity(colorScheme == .dark ? 0.14 : 0.08))
                    }
                }
        }
    }

    @ViewBuilder
    private func cardBorder(shape: RoundedRectangle, increasedContrast: Bool) -> some View {
        if #available(macOS 26.0, *) {
            shape.strokeBorder(
                GlassColors.cardBorder(for: colorScheme, increasedContrast: increasedContrast),
                lineWidth: increasedContrast ? 1.0 : 0.75
            )
        } else if reduceTransparency {
            shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1.0)
        } else {
            shape.strokeBorder(
                GlassColors.fallbackRimGradient(for: colorScheme, increasedContrast: increasedContrast),
                lineWidth: increasedContrast ? 1.0 : 0.75
            )
        }
    }
}

extension SurfaceCard where Trailing == EmptyView {
    init(
        title: String? = nil,
        tint: Color? = nil,
        elevated: Bool = false,
        padding: CGFloat = GlassMetrics.spacingL,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            title: title,
            tint: tint,
            elevated: elevated,
            padding: padding,
            trailing: { EmptyView() },
            content: content
        )
    }
}

/// Compact KPI tile for the Inspector tab. Always pairs a distinct SF Symbol with its label.
struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
        let increasedContrast = contrast == .increased

        VStack(alignment: .leading, spacing: GlassMetrics.spacingXS) {
            HStack(spacing: GlassMetrics.spacingXS) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(GlassMetrics.sectionEyebrowFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(GlassMetrics.metricValueFont)
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, GlassMetrics.spacingM)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if reduceTransparency {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        shape.fill(GlassColors.cardFill(for: colorScheme, elevated: true))
                    }
            }
        }
        .overlay {
            if #available(macOS 26.0, *) {
                shape.strokeBorder(
                    GlassColors.cardBorder(for: colorScheme, increasedContrast: increasedContrast),
                    lineWidth: increasedContrast ? 1.0 : 0.75
                )
            } else if reduceTransparency {
                shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1.0)
            } else {
                shape.strokeBorder(
                    GlassColors.fallbackRimGradient(for: colorScheme, increasedContrast: increasedContrast),
                    lineWidth: 0.75
                )
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// Native SwiftUI `Slider` paired with a crisp label, optional subtitle, and monospaced readout pill.
struct LabeledSliderRow: View {
    let title: String
    let subtitle: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let formattedValue: String
    let isDisabled: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    init(
        title: String,
        subtitle: String? = nil,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double,
        formattedValue: String,
        disabled: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self._value = value
        self.range = range
        self.step = step
        self.formattedValue = formattedValue
        self.isDisabled = disabled
    }

    var body: some View {
        HStack(spacing: GlassMetrics.spacingM) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GlassMetrics.rowLabelFont)
                    .foregroundStyle(isDisabled ? .secondary : .primary)
                if let subtitle {
                    Text(subtitle)
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minWidth: 136, alignment: .leading)

            Slider(value: $value, in: range, step: step)
                .tint(GlassColors.accent(for: colorScheme))
                .disabled(isDisabled)
                .accessibilityLabel(title)
                .accessibilityValue(formattedValue)

            Text(formattedValue)
                .font(GlassMetrics.telemetryFont)
                .foregroundStyle(isDisabled ? .secondary : .primary)
                .frame(minWidth: 62, alignment: .trailing)
                .padding(.horizontal, GlassMetrics.spacingS)
                .padding(.vertical, GlassMetrics.spacingXS)
                .background {
                    Capsule(style: .continuous)
                        .fill(
                            reduceTransparency
                                ? Color(nsColor: .windowBackgroundColor)
                                : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        )
                }
                .overlay {
                    if contrast == .increased {
                        Capsule(style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                    }
                }
                .accessibilityHidden(true)
        }
    }
}

/// Settings row with an SF Symbol squircle, title, explanatory subtitle, and native switch `Toggle`.
struct GuardRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(spacing: GlassMetrics.spacingM) {
            ZStack {
                RoundedRectangle(cornerRadius: GlassMetrics.radiusSquircle, style: .continuous)
                    .fill(
                        reduceTransparency
                            ? Color(nsColor: .windowBackgroundColor)
                            : GlassColors.accent(for: colorScheme).opacity(isOn ? (colorScheme == .dark ? 0.18 : 0.12) : 0.06)
                    )
                    .frame(width: GlassMetrics.iconSquircleSize, height: GlassMetrics.iconSquircleSize)
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isOn ? GlassColors.accent(for: colorScheme) : .secondary)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GlassMetrics.rowLabelFont)
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: GlassMetrics.spacingS)

            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(GlassColors.accent(for: colorScheme))
                .accessibilityLabel(title)
                .accessibilityHint(subtitle)
        }
    }
}

/// Static ambient wash reserved strictly for Onboarding.
/// Falls back to solid `windowBackgroundColor` when Reduce Transparency is enabled.
struct OnboardingBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        if reduceTransparency {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()
        } else {
            ZStack {
                Color(nsColor: .windowBackgroundColor)

                LinearGradient(
                    colors: [
                        GlassColors.onboardingCanvasTop(for: colorScheme),
                        GlassColors.onboardingCanvasBottom(for: colorScheme),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [GlassColors.onboardingOrbPrimary(for: colorScheme), .clear],
                    center: .topTrailing,
                    startRadius: 20,
                    endRadius: 340
                )

                RadialGradient(
                    colors: [GlassColors.onboardingOrbSecondary(for: colorScheme), .clear],
                    center: .bottomLeading,
                    startRadius: 20,
                    endRadius: 300
                )
            }
            .ignoresSafeArea()
        }
    }
}
