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
                            withAnimation(GlassMotion.tabSlide) {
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
                    .wfAnimation(GlassMotion.cardHover, value: isSelected, reduceMotion: reduceMotion)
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

/// Defines mathematically spaced etched grooves and major labels beneath a slider.
struct SliderGrooveSpec: Sendable {
    let minorStep: Double
    let majorStep: Double
    var showsMajorLabels: Bool = true

    func grooves(in range: ClosedRange<Double>) -> [(value: Double, ratio: Double, isMajor: Bool)] {
        let span = range.upperBound - range.lowerBound
        guard span > 0, minorStep > 0 else { return [] }
        let count = Int((span / minorStep).rounded())
        var result: [(Double, Double, Bool)] = []
        result.reserveCapacity(count + 1)

        for idx in 0...count {
            let value = min(range.upperBound, range.lowerBound + Double(idx) * minorStep)
            let ratio = min(1, max(0, (value - range.lowerBound) / span))
            let offset = value - range.lowerBound
            let remainder = abs(offset.remainder(dividingBy: majorStep))
            let isMajor = majorStep > 0 && remainder < minorStep * 0.01
            result.append((value, ratio, isMajor))
        }
        return result
    }
}

/// Shared observable hover/drag state so Liquid Glass slider glows work smoothly
/// without `@State` macros (preserving Command Line Tools 27.2 compatibility).
@MainActor
@Observable
final class SliderInteractionState {
    var hoveredID: String?
    var draggingID: String?
    var pointerRatio: Double?
    /// Continuous 0...1 thumb ratio while actively dragging so the thumb glides
    /// smoothly under the cursor before magnetically settling onto the snapped groove.
    var dragRawRatio: Double?
}

/// Custom optical Liquid Glass slider with cursor-following glow, spring-lifted capsule
/// thumb, mathematically aligned ruler grooves below the track, and full keyboard and
/// VoiceOver accessibility.
struct LabeledSliderRow: View {
    let title: String
    let subtitle: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let formattedValue: String
    let isDisabled: Bool
    let grooveSpec: SliderGrooveSpec?
    let interactionState: SliderInteractionState?

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private let thumbWidth: CGFloat = 24
    private let thumbHeight: CGFloat = 15
    private let trackHeight: CGFloat = 6

    init(
        title: String,
        subtitle: String? = nil,
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double,
        formattedValue: String,
        disabled: Bool = false,
        grooveSpec: SliderGrooveSpec? = nil,
        interactionState: SliderInteractionState? = nil
    ) {
        self.title = title
        self.subtitle = subtitle
        self._value = value
        self.range = range
        self.step = step
        self.formattedValue = formattedValue
        self.isDisabled = disabled
        self.grooveSpec = grooveSpec
        self.interactionState = interactionState
    }

    private var isHovered: Bool {
        !isDisabled && interactionState?.hoveredID == title
    }

    private var isDragging: Bool {
        !isDisabled && interactionState?.draggingID == title
    }

    private var isEngaged: Bool {
        isHovered || isDragging
    }

    private var normalizedValue: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0 else { return 0 }
        return min(1, max(0, (value - range.lowerBound) / span))
    }

    private var displayedRatio: Double {
        if isDragging, let raw = interactionState?.dragRawRatio {
            return min(1, max(0, raw))
        }
        return normalizedValue
    }

    var body: some View {
        let accent = GlassColors.accent(for: colorScheme)

        HStack(alignment: grooveSpec == nil ? .center : .top, spacing: GlassMetrics.spacingM) {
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
            .padding(.top, grooveSpec == nil ? 0 : 1)

            VStack(spacing: 3) {
                liquidGlassTrack
                    .frame(height: 22)

                if let grooveSpec {
                    grooveRuler(spec: grooveSpec)
                        .frame(height: grooveSpec.showsMajorLabels ? 22 : 9)
                }
            }

            Text(formattedValue)
                .font(GlassMetrics.telemetryFont)
                .foregroundStyle(isDisabled ? .secondary : .primary)
                .frame(minWidth: 64, alignment: .trailing)
                .padding(.horizontal, GlassMetrics.spacingS)
                .padding(.vertical, GlassMetrics.spacingXS)
                .background {
                    Capsule(style: .continuous)
                        .fill(
                            reduceTransparency
                                ? Color(nsColor: .windowBackgroundColor)
                                : (isEngaged
                                    ? accent.opacity(colorScheme == .dark ? 0.24 : 0.14)
                                    : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.06)))
                        )
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(
                            reduceTransparency
                                ? Color(nsColor: .separatorColor)
                                : (isEngaged
                                    ? accent.opacity(colorScheme == .dark ? 0.72 : 0.55)
                                    : GlassColors.cardBorder(for: colorScheme, increasedContrast: contrast == .increased).opacity(0.7)),
                            lineWidth: (isEngaged || contrast == .increased) ? 1.0 : 0.6
                        )
                }
                .shadow(
                    color: (isEngaged && !reduceTransparency)
                        ? GlassColors.accentGlow(for: colorScheme)
                        : .clear,
                    radius: 8,
                    y: 1
                )
                .wfAnimation(.easeOut(duration: 0.18), value: isEngaged, reduceMotion: reduceMotion)
                .padding(.top, grooveSpec == nil ? 0 : 1)
                .accessibilityHidden(true)
        }
    }

    private var liquidGlassTrack: some View {
        GeometryReader { proxy in
            let totalWidth = max(thumbWidth, proxy.size.width)
            let halfThumb = thumbWidth / 2
            let travelWidth = max(1, totalWidth - thumbWidth)
            let thumbCenterX = halfThumb + CGFloat(displayedRatio) * travelWidth
            let hoverX = (interactionState?.hoveredID == title || isDragging)
                ? halfThumb + CGFloat(interactionState?.pointerRatio ?? displayedRatio) * travelWidth
                : thumbCenterX
            let accent = GlassColors.accent(for: colorScheme)
            let filledGradient = LinearGradient(
                colors: colorScheme == .dark
                    ? [
                        Color(red: 0x63 / 255, green: 0x66 / 255, blue: 0xF1 / 255),
                        Color(red: 0xA5 / 255, green: 0xB4 / 255, blue: 0xFC / 255),
                    ]
                    : [
                        Color(red: 0x4F / 255, green: 0x46 / 255, blue: 0xE5 / 255),
                        Color(red: 0x7C / 255, green: 0x83 / 255, blue: 0xFF / 255),
                    ],
                startPoint: .leading,
                endPoint: .trailing
            )

            ZStack(alignment: .leading) {
                // Soft cursor-following Liquid Glass ambient glow behind the track.
                if isEngaged && !reduceTransparency {
                    Capsule(style: .continuous)
                        .fill(
                            RadialGradient(
                                colors: [
                                    (colorScheme == .dark ? Color(red: 0xA5 / 255, green: 0xB4 / 255, blue: 0xFC / 255) : accent)
                                        .opacity(isDragging ? 0.52 : 0.36),
                                    GlassColors.accentGlow(for: colorScheme).opacity(0.18),
                                    .clear,
                                ],
                                center: UnitPoint(
                                    x: min(1, max(0, hoverX / totalWidth)),
                                    y: 0.5
                                ),
                                startRadius: 2,
                                endRadius: 68
                            )
                        )
                        .frame(height: 20)
                        .allowsHitTesting(false)
                }

                // Recessed glass groove track.
                Capsule(style: .continuous)
                    .fill(
                        reduceTransparency
                            ? Color(nsColor: .separatorColor).opacity(0.55)
                            : (colorScheme == .dark ? Color.black.opacity(0.38) : Color.black.opacity(0.12))
                    )
                    .frame(height: trackHeight)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                reduceTransparency
                                    ? Color(nsColor: .separatorColor)
                                    : (isEngaged
                                        ? Color.white.opacity(colorScheme == .dark ? 0.28 : 0.72)
                                        : Color.white.opacity(colorScheme == .dark ? 0.14 : 0.45)),
                                lineWidth: 0.65
                            )
                    }

                // Active luminous fill up to the thumb center.
                Capsule(style: .continuous)
                    .fill(isDisabled ? AnyShapeStyle(Color.secondary.opacity(0.45)) : AnyShapeStyle(filledGradient))
                    .frame(width: max(trackHeight, thumbCenterX), height: trackHeight)
                    .shadow(
                        color: (isEngaged && !reduceTransparency) ? accent.opacity(isDragging ? 0.75 : 0.55) : .clear,
                        radius: isDragging ? 9 : 6,
                        y: 0
                    )

                // Optical Liquid Glass capsule thumb.
                Capsule(style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: reduceTransparency
                                ? [Color.white, Color.white]
                                : [Color.white, Color(white: colorScheme == .dark ? 0.91 : 0.94)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: thumbWidth, height: thumbHeight)
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                isEngaged
                                    ? (colorScheme == .dark ? Color.white.opacity(0.92) : accent.opacity(0.65))
                                    : Color.white.opacity(colorScheme == .dark ? 0.65 : 0.90),
                                lineWidth: isEngaged ? 1.1 : 0.8
                            )
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.35 : 0.16),
                        radius: isEngaged ? 6 : 3,
                        y: 1.5
                    )
                    .shadow(
                        color: (isEngaged && !reduceTransparency)
                            ? (colorScheme == .dark ? Color(red: 0xA5 / 255, green: 0xB4 / 255, blue: 0xFC / 255).opacity(0.75) : accent.opacity(0.45))
                            : .clear,
                        radius: isDragging ? 12 : 8,
                        y: 0
                    )
                    .scaleEffect(isDragging ? 1.12 : (isHovered ? 1.07 : 1.0))
                    .position(x: thumbCenterX, y: proxy.size.height / 2)
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard !isDisabled, let interactionState else { return }
                switch phase {
                case .active(let location):
                    let clamped = min(max(location.x - halfThumb, 0), travelWidth)
                    interactionState.hoveredID = title
                    interactionState.pointerRatio = Double(clamped / travelWidth)
                case .ended:
                    if interactionState.hoveredID == title {
                        interactionState.hoveredID = nil
                        if interactionState.draggingID != title {
                            interactionState.pointerRatio = nil
                        }
                    }
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        guard !isDisabled else { return }
                        interactionState?.draggingID = title
                        let clampedX = min(max(gesture.location.x - halfThumb, 0), travelWidth)
                        let ratio = Double(clampedX / travelWidth)
                        interactionState?.pointerRatio = ratio
                        interactionState?.dragRawRatio = ratio
                        updateValue(fromRatio: ratio)
                    }
                    .onEnded { _ in
                        if interactionState?.draggingID == title {
                            if reduceMotion {
                                interactionState?.draggingID = nil
                                interactionState?.dragRawRatio = nil
                            } else {
                                withAnimation(GlassMotion.dragSettle) {
                                    interactionState?.draggingID = nil
                                    interactionState?.dragRawRatio = nil
                                }
                            }
                        }
                    }
            )
            .wfAnimation(GlassMotion.dragLift, value: isHovered, reduceMotion: reduceMotion)
            .wfAnimation(GlassMotion.dragLift, value: isDragging, reduceMotion: reduceMotion)
            .focusable(!isDisabled)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow], phases: [.down, .repeat]) { press in
                guard !isDisabled else { return .ignored }
                let delta = press.key == .rightArrow ? step : -step
                let next = min(max(value + delta, range.lowerBound), range.upperBound)
                value = snap(next)
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityValue(formattedValue)
            .accessibilityAdjustableAction { direction in
                guard !isDisabled else { return }
                switch direction {
                case .increment:
                    value = snap(min(value + step, range.upperBound))
                case .decrement:
                    value = snap(max(value - step, range.lowerBound))
                @unknown default:
                    break
                }
            }
        }
    }

    private func grooveRuler(spec: SliderGrooveSpec) -> some View {
        let grooves = spec.grooves(in: range)
        let accent = GlassColors.accent(for: colorScheme)

        return GeometryReader { proxy in
            let totalWidth = max(thumbWidth, proxy.size.width)
            let halfThumb = thumbWidth / 2
            let travelWidth = max(1, totalWidth - thumbWidth)

            ZStack(alignment: .topLeading) {
                ForEach(Array(grooves.enumerated()), id: \.offset) { _, groove in
                    let x = halfThumb + CGFloat(groove.ratio) * travelWidth
                    let isReached = groove.value <= value + step * 0.01
                    let grooveHeight: CGFloat = groove.isMajor ? 7 : 4
                    let grooveWidth: CGFloat = groove.isMajor ? 1.25 : 1.0
                    let grooveColor: Color = {
                        if isEngaged && isReached && !reduceTransparency {
                            return colorScheme == .dark
                                ? Color(red: 0xC7 / 255, green: 0xD2 / 255, blue: 0xFE / 255).opacity(0.92)
                                : accent.opacity(0.85)
                        }
                        if groove.isMajor {
                            return colorScheme == .dark
                                ? Color.white.opacity(isReached ? 0.45 : 0.28)
                                : Color.black.opacity(isReached ? 0.36 : 0.22)
                        } else {
                            return colorScheme == .dark
                                ? Color.white.opacity(isReached ? 0.24 : 0.14)
                                : Color.black.opacity(isReached ? 0.20 : 0.12)
                        }
                    }()

                    // Precision etched groove aligned dead-center under thumb travel path.
                    Capsule(style: .continuous)
                        .fill(grooveColor)
                        .frame(width: grooveWidth, height: grooveHeight)
                        .position(x: x, y: grooveHeight / 2)

                    if spec.showsMajorLabels && groove.isMajor {
                        Text(formatTickLabel(groove.value))
                            .font(.system(size: 9.5, weight: isReached && isEngaged ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(
                                isReached && isEngaged
                                    ? (colorScheme == .dark ? Color.white.opacity(0.92) : accent)
                                    : .secondary.opacity(0.85)
                            )
                            .fixedSize()
                            .position(x: x, y: 14.5)
                    }
                }
            }
            .wfAnimation(GlassMotion.cardHover, value: isEngaged, reduceMotion: reduceMotion)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func updateValue(fromRatio ratio: Double) {
        let raw = range.lowerBound + ratio * (range.upperBound - range.lowerBound)
        value = snap(raw)
    }

    private func snap(_ raw: Double) -> Double {
        let clamped = min(max(raw, range.lowerBound), range.upperBound)
        guard step > 0 else { return clamped }
        let snapped = range.lowerBound + ((clamped - range.lowerBound) / step).rounded() * step
        return min(max(snapped, range.lowerBound), range.upperBound)
    }

    private func formatTickLabel(_ tick: Double) -> String {
        if abs(tick.rounded() - tick) < 0.001 {
            return String(Int(tick.rounded()))
        }
        return String(format: "%.1f", tick)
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
                .scaleEffect(isOn ? 1.0 : 0.96)
                .wfAnimation(GlassMotion.stateToggle, value: isOn, reduceMotion: reduceMotion)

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
