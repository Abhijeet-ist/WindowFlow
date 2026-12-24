import SwiftUI

/// Fluid sliding Liquid Glass segmented control matching Apple's iOS/macOS 26–27 slider.
/// Renders the sliding optical pill strictly behind button labels so text is always
/// razor-sharp with zero glass refraction distortion or ghosting.
struct LiquidGlassSegmentedTabs<Tab: Identifiable & Hashable>: View {
    let tabs: [Tab]
    @Binding var selection: Tab
    let label: (Tab) -> String
    var icon: ((Tab) -> String)? = nil
    var compact: Bool = false

    @Namespace private var thumbNamespace
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let trackShape = Capsule(style: .continuous)

        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let isSelected = selection == tab
                Button {
                    if selection != tab {
                        if reduceMotion {
                            selection = tab
                        } else {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                selection = tab
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if let icon {
                            Image(systemName: icon(tab))
                                .font(.system(size: compact ? 10 : 11, weight: isSelected ? .semibold : .medium))
                        }
                        Text(label(tab))
                            .font(.system(size: compact ? 12 : 12.5, weight: isSelected ? .semibold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(isSelected ? activeForeground : inactiveForeground)
                    .padding(.horizontal, compact ? 11 : 14)
                    .padding(.vertical, compact ? 5 : 6)
                    .frame(minWidth: compact ? 56 : 82)
                    .contentShape(trackShape)
                }
                .buttonStyle(.plain)
                .background {
                    if isSelected {
                        slidingThumb
                            .allowsHitTesting(false)
                    }
                }
                .zIndex(isSelected ? 1 : 0)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(label(tab))
                .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
            }
        }
        .padding(4)
        .background {
            trackBackground(shape: trackShape)
        }
        .overlay {
            trackBorder(shape: trackShape)
        }
        .shadow(
            color: .black.opacity(reduceTransparency ? 0 : (colorScheme == .dark ? 0.30 : 0.09)),
            radius: 10,
            y: 3
        )
    }

    private var activeForeground: Color {
        if reduceTransparency {
            return .primary
        }
        return colorScheme == .dark ? .white : .primary
    }

    private var inactiveForeground: Color {
        colorScheme == .dark ? Color.white.opacity(0.70) : Color.primary.opacity(0.66)
    }

    @ViewBuilder
    private var slidingThumb: some View {
        let shape = Capsule(style: .continuous)
        Group {
            if reduceTransparency {
                shape
                    .fill(Color(nsColor: .selectedControlColor))
                    .overlay(shape.strokeBorder(GlassColors.accent(for: colorScheme), lineWidth: 1))
            } else {
                shape
                    .fill(
                        LinearGradient(
                            colors: colorScheme == .dark
                                ? [Color.white.opacity(0.28), Color.white.opacity(0.16)]
                                : [Color.white.opacity(0.95), Color.white.opacity(0.80)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay {
                        shape.strokeBorder(
                            GlassColors.fallbackRimGradient(
                                for: colorScheme,
                                increasedContrast: contrast == .increased
                            ),
                            lineWidth: contrast == .increased ? 1.1 : 0.9
                        )
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.28 : 0.12),
                        radius: 6,
                        y: 2
                    )
            }
        }
        .matchedGeometryEffect(id: "liquidGlassActiveTab", in: thumbNamespace)
    }

    @ViewBuilder
    private func trackBackground(shape: Capsule) -> some View {
        if reduceTransparency {
            shape.fill(Color(nsColor: .controlBackgroundColor))
        } else {
            shape
                .fill(colorScheme == .dark ? Color.black.opacity(0.30) : Color.black.opacity(0.07))
                .overlay {
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(colorScheme == .dark ? 0.08 : 0.22),
                                Color.clear,
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                }
        }
    }

    @ViewBuilder
    private func trackBorder(shape: Capsule) -> some View {
        if reduceTransparency {
            shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
        } else {
            shape.strokeBorder(
                GlassColors.fallbackRimGradient(
                    for: colorScheme,
                    increasedContrast: contrast == .increased
                ),
                lineWidth: contrast == .increased ? 1.0 : 0.8
            )
        }
    }
}

/// Control-Center-style circular icon badge: crisp white disc with colored symbol when
/// active; soft translucent glass circle with primary/secondary symbol when inactive.
struct GlassIconBadge: View {
    let symbol: String
    let isActive: Bool
    var activeTint: Color? = nil
    var size: CGFloat = GlassMetrics.badgeCircleSize

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let resolvedTint = activeTint ?? GlassColors.accent(for: colorScheme)

        ZStack {
            if isActive {
                Circle()
                    .fill(Color.white)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0.25 : 0.10), radius: 4, y: 1.5)
            } else if reduceTransparency {
                Circle()
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay(Circle().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
            } else {
                Circle()
                    .fill(colorScheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
                    .overlay(
                        Circle()
                            .strokeBorder(
                                GlassColors.fallbackRimGradient(for: colorScheme, increasedContrast: false),
                                lineWidth: 0.6
                            )
                    )
            }

            Image(systemName: symbol)
                .font(.system(size: size * 0.44, weight: .semibold))
                .foregroundStyle(
                    isActive
                        ? resolvedTint
                        : (colorScheme == .dark ? Color.white.opacity(0.85) : Color.primary.opacity(0.75))
                )
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Rounded Control-Center-style Liquid Glass card (`.glassEffect(.clear)` on macOS 26+,
/// optical `.ultraThinMaterial` rim fallback on macOS 14–15, solid fill on Reduce Transparency).
struct SurfaceCard<Content: View, Trailing: View>: View {
    private let title: String?
    private let tint: Color?
    private let elevated: Bool
    private let padding: CGFloat
    private let trailing: Trailing
    private let content: Content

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
        .wfCardGlassSurface(in: shape, tint: tint, elevated: elevated)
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

/// Compact KPI pill tile for the Inspector tab using Control-Center-style Liquid Glass
/// and a circular icon badge so status is never shown by color alone.
struct StatTile: View {
    let title: String
    let value: String
    let symbol: String
    let tint: Color

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)

        HStack(spacing: 10) {
            GlassIconBadge(symbol: symbol, isActive: true, activeTint: tint, size: 30)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(GlassMetrics.sectionEyebrowFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Text(value)
                    .font(GlassMetrics.metricValueFont)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .padding(.horizontal, GlassMetrics.spacingM)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .wfCardGlassSurface(in: shape, elevated: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

/// Native SwiftUI `Slider` paired with a crisp label, optional subtitle, and glass readout pill.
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

            // Omit `step:` on macOS Slider to avoid dozens of vertical tick marks,
            // while snapping identically inside the Binding setter.
            Slider(
                value: Binding(
                    get: { value },
                    set: { newValue in
                        let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                        let snapped = step > 0
                            ? (clamped / step).rounded() * step
                            : clamped
                        value = min(max(snapped, range.lowerBound), range.upperBound)
                    }
                ),
                in: range
            )
            .tint(colorScheme == .dark ? Color.white : GlassColors.accent(for: colorScheme))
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
                                : (colorScheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.06))
                        )
                }
                .overlay {
                    if !reduceTransparency || contrast == .increased {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                reduceTransparency
                                    ? Color(nsColor: .separatorColor)
                                    : GlassColors.cardBorder(for: colorScheme, increasedContrast: contrast == .increased).opacity(0.7),
                                lineWidth: contrast == .increased ? 1 : 0.6
                            )
                    }
                }
                .accessibilityHidden(true)
        }
    }
}

/// Settings row with a Control-Center-style circular icon badge, title, subtitle, and native switch.
struct GuardRow: View {
    let symbol: String
    let title: String
    let subtitle: String
    @Binding var isOn: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: GlassMetrics.spacingM) {
            GlassIconBadge(symbol: symbol, isActive: isOn, size: GlassMetrics.iconSquircleSize)
                .wfAnimation(.easeOut(duration: 0.16), value: isOn, reduceMotion: reduceMotion)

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

/// Translucent behind-window blur + subtle ambient indigo/violet wash reserved for Onboarding.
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
                BehindWindowBlurView(material: colorScheme == .dark ? .hudWindow : .underWindowBackground)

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
