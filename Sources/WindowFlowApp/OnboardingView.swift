import AppKit
import Observation
import SwiftUI
import WindowFlowCore
import WindowFlowMac

@MainActor
@Observable
final class OnboardingUIState {
    var step = 0
    var stepForward = true
    var activePracticeCard = 0
    var pendingPracticeCard: Int?
    var practiceSwitchCount = 0
    var hoveredPreset: DelayPreset?

    @ObservationIgnored
    var pendingPracticeSwitch: DispatchWorkItem?
    @ObservationIgnored
    var pendingPracticeSwitchID: UUID?

    func cancelPendingPracticeSwitch() {
        pendingPracticeSwitch?.cancel()
        pendingPracticeSwitch = nil
        pendingPracticeSwitchID = nil
        pendingPracticeCard = nil
    }
}

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var onFinish: (() -> Void)? = nil
    private let uiState = OnboardingUIState()

    var body: some View {
        ZStack {
            OnboardingBackdrop()

            VStack(spacing: GlassMetrics.spacingL) {
                headerBar
                    .padding(.top, GlassMetrics.spacingXL)

                Group {
                    switch uiState.step {
                    case 0:
                        permissionStep
                    case 1:
                        practiceStep
                    default:
                        presetStep
                    }
                }
                .id(uiState.step)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .transition(stepTransition)
                .clipped()

                bottomBar
            }
            .padding(.horizontal, GlassMetrics.spacingXXL)
            .padding(.bottom, GlassMetrics.spacingXL)
        }
    }

    private var stepTransition: AnyTransition {
        if reduceMotion {
            return .identity
        }
        return .asymmetric(
            insertion: .move(edge: uiState.stepForward ? .trailing : .leading).combined(with: .opacity),
            removal: .move(edge: uiState.stepForward ? .leading : .trailing).combined(with: .opacity)
        )
    }

    // MARK: - Header & Footer

    private var headerBar: some View {
        HStack {
            HStack(spacing: GlassMetrics.spacingS) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                }
                Text("WindowFlow")
                    .font(GlassMetrics.rowLabelFont.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            Spacer()

            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { index in
                    let isCurrent = uiState.step == index
                    let isDone = uiState.step > index
                    Text("0\(index + 1)")
                        .font(.system(size: 10, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(isCurrent ? .white : (isDone ? GlassColors.accent(for: colorScheme) : .secondary))
                        .padding(.horizontal, isCurrent ? 10 : 7)
                        .padding(.vertical, 3)
                        .background {
                            Capsule(style: .continuous)
                                .fill(
                                    isCurrent
                                        ? GlassColors.accentButtonTint
                                        : (isDone
                                            ? GlassColors.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.22 : 0.12)
                                            : (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
                                )
                        }
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(uiState.step + 1) of 3")
            .wfAnimation(GlassMotion.stepFlow, value: uiState.step, reduceMotion: reduceMotion)

            Spacer()

            Text("Step \(uiState.step + 1) of 3")
                .font(GlassMetrics.rowSubtitleFont)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(minWidth: 72, alignment: .trailing)
        }
    }

    private var bottomBar: some View {
        HStack {
            if uiState.step > 0 {
                Button("Back") {
                    uiState.stepForward = false
                    if reduceMotion {
                        uiState.step -= 1
                    } else {
                        withAnimation(GlassMotion.stepFlow) {
                            uiState.step -= 1
                        }
                    }
                }
                .wfGlassButtonStyle(prominent: false)
            }
            Spacer()
            if uiState.step < 2 {
                Button("Continue") {
                    uiState.stepForward = true
                    if reduceMotion {
                        uiState.step += 1
                    } else {
                        withAnimation(GlassMotion.stepFlow) {
                            uiState.step += 1
                        }
                    }
                }
                .wfGlassButtonStyle(prominent: true)
            } else {
                Button("Start Using WindowFlow") {
                    coordinator.updateSettings { $0.hasCompletedOnboarding = true }
                    if let onFinish {
                        onFinish()
                    } else {
                        dismiss()
                    }
                }
                .wfGlassButtonStyle(prominent: true)
            }
        }
    }

    // MARK: - Step 1: Permission

    private var permissionStep: some View {
        SurfaceCard(elevated: true, padding: GlassMetrics.spacingXXL) {
            VStack(spacing: GlassMetrics.spacingL) {
                shieldBadge

                VStack(spacing: 6) {
                    Text("Accessibility Permission")
                        .font(GlassMetrics.heroTitleFont)
                        .foregroundStyle(.primary)

                    Text("WindowFlow needs Accessibility access only to identify the window under your pointer and raise it when you pause over it.")
                        .font(GlassMetrics.rowLabelFont.weight(.regular))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 430)
                }

                HStack(spacing: GlassMetrics.spacingM) {
                    Button("Open System Settings") {
                        coordinator.requestAccessibilityAccess()
                    }
                    .wfGlassButtonStyle(prominent: true)

                    statusChip
                }

                HStack(spacing: 6) {
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(GlassColors.accent(for: colorScheme))
                        .accessibilityHidden(true)
                    Text("100% on-device · Only typing timing is checked, never keystrokes")
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, GlassMetrics.spacingM)
                .padding(.vertical, 6)
                .background {
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, GlassMetrics.spacingS)
        }
    }

    private var shieldBadge: some View {
        let trusted = coordinator.isAccessibilityTrusted
        let tint = trusted ? GlassColors.statusActive(for: colorScheme) : GlassColors.accent(for: colorScheme)

        return ZStack {
            Circle()
                .fill(tint.opacity(colorScheme == .dark ? 0.16 : 0.10))
                .frame(width: 84, height: 84)
            Circle()
                .strokeBorder(tint.opacity(0.32), lineWidth: 1)
                .frame(width: 84, height: 84)
            Image(systemName: trusted ? "checkmark.shield.fill" : "hand.raised.shield.fill")
                .font(.system(size: 38, weight: .medium))
                .foregroundStyle(tint)
        }
        .accessibilityHidden(true)
    }

    private var statusChip: some View {
        let trusted = coordinator.isAccessibilityTrusted
        let color = trusted ? GlassColors.statusActive(for: colorScheme) : .secondary

        return Label(
            trusted ? "Permission granted" : "Waiting for access…",
            systemImage: trusted ? "checkmark.circle.fill" : "clock"
        )
        .font(GlassMetrics.rowSubtitleFont.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, GlassMetrics.spacingM)
        .padding(.vertical, 6)
        .background {
            Capsule(style: .continuous)
                .fill(trusted ? color.opacity(colorScheme == .dark ? 0.18 : 0.10) : (colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.05)))
        }
    }

    // MARK: - Step 2: Practice Preview

    private var practiceStep: some View {
        SurfaceCard(elevated: true, padding: GlassMetrics.spacingXL) {
            VStack(alignment: .leading, spacing: GlassMetrics.spacingL) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Try Hovering")
                            .font(GlassMetrics.heroTitleFont)
                            .foregroundStyle(.primary)
                        Text("Move your pointer between these two mock windows to feel the \(coordinator.settings.hoverDelayMs) ms delay.")
                            .font(GlassMetrics.rowLabelFont.weight(.regular))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("Preview")
                        .font(GlassMetrics.sectionEyebrowFont)
                        .foregroundStyle(GlassColors.accent(for: colorScheme))
                        .padding(.horizontal, GlassMetrics.spacingS)
                        .padding(.vertical, 3)
                        .background {
                            Capsule(style: .continuous)
                                .fill(GlassColors.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.18 : 0.10))
                        }
                }

                ZStack {
                    PracticeWindowCard(
                        title: "Window A",
                        subtitle: "Notes",
                        isActive: uiState.activePracticeCard == 0,
                        isPending: uiState.pendingPracticeCard == 0
                    ) { hovering in
                        handlePracticeHover(card: 0, hovering: hovering)
                    }
                    .offset(x: -96, y: -14)
                    .zIndex(uiState.activePracticeCard == 0 ? 2 : 1)

                    PracticeWindowCard(
                        title: "Window B",
                        subtitle: "Browser",
                        isActive: uiState.activePracticeCard == 1,
                        isPending: uiState.pendingPracticeCard == 1
                    ) { hovering in
                        handlePracticeHover(card: 1, hovering: hovering)
                    }
                    .offset(x: 96, y: 18)
                    .zIndex(uiState.activePracticeCard == 1 ? 2 : 1)
                }
                .frame(maxWidth: .infinity, minHeight: 204)
                .wfAnimation(GlassMotion.stepFlow, value: uiState.activePracticeCard, reduceMotion: reduceMotion)
                .wfAnimation(GlassMotion.stateToggle, value: uiState.pendingPracticeCard, reduceMotion: reduceMotion)

                HStack {
                    Text("Leaving a window cancels the switch before it triggers.")
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Label("Practice switches: \(uiState.practiceSwitchCount)", systemImage: "cursorarrow.motionlines")
                        .font(GlassMetrics.telemetryFont)
                        .foregroundStyle(.primary)
                        .padding(.horizontal, GlassMetrics.spacingM)
                        .padding(.vertical, 5)
                        .background {
                            Capsule(style: .continuous)
                                .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        }
                }
            }
        }
        .onDisappear {
            uiState.cancelPendingPracticeSwitch()
        }
    }

    // MARK: - Step 3: Presets

    private var presetStep: some View {
        SurfaceCard(
            title: "Choose Your Feel",
            elevated: true,
            padding: GlassMetrics.spacingXL,
            trailing: {
                if coordinator.settings.matchingPreset == nil {
                    Text("Custom delay active")
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(GlassColors.accent(for: colorScheme))
                }
            }
        ) {
            VStack(alignment: .leading, spacing: GlassMetrics.spacingM) {
                Text("Pick how responsive WindowFlow should feel. You can fine-tune delays, guards, and per-app rules anytime in Settings.")
                    .font(GlassMetrics.rowLabelFont.weight(.regular))
                    .foregroundStyle(.secondary)

                VStack(spacing: 10) {
                    ForEach(DelayPreset.allCases) { preset in
                        OnboardingPresetCard(
                            preset: preset,
                            isSelected: coordinator.settings.matchingPreset == preset,
                            isHovered: uiState.hoveredPreset == preset,
                            onHoverChanged: { hovering in
                                if hovering {
                                    uiState.hoveredPreset = preset
                                } else if uiState.hoveredPreset == preset {
                                    uiState.hoveredPreset = nil
                                }
                            }
                        ) {
                            coordinator.applyPreset(preset)
                        }
                    }
                }
                .wfAnimation(GlassMotion.stateToggle, value: coordinator.settings.matchingPreset, reduceMotion: reduceMotion)
            }
        }
    }

    // MARK: - Practice Simulation

    private func handlePracticeHover(card: Int, hovering: Bool) {
        if !hovering {
            if uiState.pendingPracticeCard == card {
                uiState.cancelPendingPracticeSwitch()
            }
            return
        }
        guard card != uiState.activePracticeCard else {
            uiState.cancelPendingPracticeSwitch()
            return
        }
        uiState.cancelPendingPracticeSwitch()
        uiState.pendingPracticeCard = card
        let delay = Double(max(0, coordinator.settings.hoverDelayMs)) / 1000.0
        let switchID = UUID()
        let item = DispatchWorkItem {
            MainActor.assumeIsolated {
                guard uiState.pendingPracticeSwitchID == switchID else { return }
                uiState.pendingPracticeSwitch = nil
                uiState.pendingPracticeSwitchID = nil
                uiState.pendingPracticeCard = nil
                uiState.activePracticeCard = card
                uiState.practiceSwitchCount += 1
            }
        }
        uiState.pendingPracticeSwitchID = switchID
        uiState.pendingPracticeSwitch = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

private struct PracticeWindowCard: View {
    let title: String
    let subtitle: String
    let isActive: Bool
    let isPending: Bool
    let onHoverChanged: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
        let accent = GlassColors.accent(for: colorScheme)

        VStack(alignment: .leading, spacing: GlassMetrics.spacingM) {
            HStack(spacing: 6) {
                Circle().fill(isActive ? Color(red: 1.0, green: 0.37, blue: 0.34) : Color.secondary.opacity(0.35)).frame(width: 9, height: 9)
                Circle().fill(isActive ? Color(red: 1.0, green: 0.74, blue: 0.18) : Color.secondary.opacity(0.35)).frame(width: 9, height: 9)
                Circle().fill(isActive ? Color(red: 0.16, green: 0.78, blue: 0.25) : Color.secondary.opacity(0.35)).frame(width: 9, height: 9)
                Spacer()
                Text(isActive ? "Active" : (isPending ? "Switching…" : "Inactive"))
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(isActive ? accent : .secondary)
            }

            VStack(alignment: .leading, spacing: 6) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(isActive ? 0.24 : 0.14))
                    .frame(width: 110, height: 7)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(isActive ? 0.16 : 0.10))
                    .frame(width: 165, height: 6)
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color.secondary.opacity(isActive ? 0.12 : 0.08))
                    .frame(width: 132, height: 6)
            }
            .accessibilityHidden(true)

            Spacer()

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(GlassMetrics.rowLabelFont.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(subtitle)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(width: 256, height: 156, alignment: .leading)
        .background {
            if reduceTransparency {
                shape.fill(Color(nsColor: isActive ? .controlBackgroundColor : .windowBackgroundColor))
            } else {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        shape.fill(
                            isActive
                                ? (colorScheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.84))
                                : (colorScheme == .dark ? Color.white.opacity(0.04) : Color.white.opacity(0.45))
                        )
                    }
            }
        }
        .overlay {
            if isActive {
                shape.strokeBorder(accent, lineWidth: 1.8)
            } else if isPending {
                shape.strokeBorder(accent.opacity(0.65), lineWidth: 1.4)
            } else {
                shape.strokeBorder(
                    GlassColors.fallbackRimGradient(
                        for: colorScheme,
                        increasedContrast: contrast == .increased
                    ),
                    lineWidth: 1.0
                )
            }
        }
        .shadow(
            color: (isActive && !reduceTransparency) ? GlassColors.accentGlow(for: colorScheme) : .black.opacity(isActive ? 0.18 : 0.06),
            radius: isActive ? 14 : 6,
            y: isActive ? 6 : 2
        )
        .scaleEffect(isActive ? 1.02 : 0.98)
        .contentShape(shape)
        .onHover(perform: onHoverChanged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(subtitle), \(isActive ? "Active" : "Inactive")")
    }
}

private struct OnboardingPresetCard: View {
    let preset: DelayPreset
    let isSelected: Bool
    let isHovered: Bool
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
        let accent = GlassColors.accent(for: colorScheme)

        Button(action: action) {
            HStack(spacing: GlassMetrics.spacingM) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(preset.displayName)
                        .font(GlassMetrics.rowLabelFont.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(preset.summary)
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isSelected ? accent : .secondary.opacity(0.55))
                    .accessibilityHidden(true)
            }
            .padding(14)
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                } else {
                    shape.fill(
                        isSelected
                            ? accent.opacity(colorScheme == .dark ? 0.18 : 0.10)
                            : (isHovered
                                ? (colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.04))
                                : (colorScheme == .dark ? Color.white.opacity(0.04) : Color.black.opacity(0.025)))
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? accent
                        : GlassColors.cardBorder(for: colorScheme, increasedContrast: contrast == .increased),
                    lineWidth: isSelected ? 1.5 : 0.75
                )
            }
            .shadow(
                color: (isSelected && !reduceTransparency) ? GlassColors.accentGlow(for: colorScheme) : .clear,
                radius: 8,
                y: 2
            )
            .scaleEffect(isHovered && !reduceMotion ? 1.012 : 1.0)
            .wfAnimation(GlassMotion.cardHover, value: isHovered, reduceMotion: reduceMotion)
            .wfAnimation(GlassMotion.stateToggle, value: isSelected, reduceMotion: reduceMotion)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChanged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.displayName), \(preset.summary)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}
