import AppKit
import Observation
import SwiftUI
import WindowFlowCore
import WindowFlowMac

@MainActor
@Observable
final class SettingsUIState {
    var selectedTab: SettingsView.SettingsTab = .general
    var outcomeFilter: DecisionOutcome?
    var hoveredPreset: DelayPreset?
}

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let uiState = SettingsUIState()

    enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case apps = "Apps"
        case guards = "Guards"
        case inspector = "Inspector"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .general: return "slider.horizontal.3"
            case .apps: return "app.badge.checkmark"
            case .guards: return "shield.checkered"
            case .inspector: return "waveform.path.ecg.text"
            }
        }

        var shortcutKey: KeyEquivalent {
            switch self {
            case .general: return "1"
            case .apps: return "2"
            case .guards: return "3"
            case .inspector: return "4"
            }
        }
    }

    var body: some View {
        @Bindable var ui = uiState

        Group {
            switch uiState.selectedTab {
            case .general:
                GeneralSettingsTab(coordinator: coordinator, uiState: uiState)
            case .apps:
                AppsSettingsTab(coordinator: coordinator)
                    .padding(GlassMetrics.spacingXL)
            case .guards:
                GuardsSettingsTab(coordinator: coordinator)
            case .inspector:
                InspectorTab(coordinator: coordinator, uiState: uiState)
                    .padding(GlassMetrics.spacingXL)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: .windowBackgroundColor))
        .background {
            // Invisible tab shortcuts (Cmd-1…Cmd-4) hidden from VoiceOver and Tab focus order.
            HStack(spacing: 0) {
                ForEach(SettingsTab.allCases) { tab in
                    Button(tab.rawValue) {
                        uiState.selectedTab = tab
                    }
                    .keyboardShortcut(tab.shortcutKey, modifiers: .command)
                }
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Section", selection: $ui.selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 340)
                .accessibilityLabel("Settings section")
            }
        }
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var uiState: SettingsUIState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var isTimedPauseActive: Bool {
        guard coordinator.settings.enabled,
              let pausedUntil = coordinator.settings.pausedUntil else {
            return false
        }
        return pausedUntil > Date()
    }

    private var statusColor: Color {
        switch coordinator.statusIconState {
        case .active: return GlassColors.statusActive(for: colorScheme)
        case .inactive: return .secondary
        case .needsPermission: return GlassColors.statusWarning(for: colorScheme)
        }
    }

    private var statusSymbol: String {
        switch coordinator.statusIconState {
        case .active: return "checkmark.circle.fill"
        case .inactive: return "pause.circle.fill"
        case .needsPermission: return "exclamationmark.triangle.fill"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GlassMetrics.spacingCardGap) {
                if !coordinator.isAccessibilityTrusted {
                    permissionBanner
                }

                heroStatusCard
                presetCard
                fineTuningCard
                pauseAndStartupCard

                if let message = coordinator.lastStatusMessage, !message.isEmpty {
                    Text(message)
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, GlassMetrics.spacingXS)
                }
            }
            .padding(GlassMetrics.spacingXL)
        }
    }

    private var permissionBanner: some View {
        SurfaceCard(tint: GlassColors.statusWarning(for: colorScheme), padding: GlassMetrics.spacingM) {
            HStack(spacing: GlassMetrics.spacingM) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(GlassColors.statusWarning(for: colorScheme))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Accessibility permission required")
                        .font(GlassMetrics.rowLabelFont)
                        .foregroundStyle(.primary)
                    Text("Needed only to identify the window under your pointer and raise it when you pause over it.")
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: GlassMetrics.spacingS)

                Button("Open Settings") {
                    coordinator.requestAccessibilityAccess()
                }
                .wfGlassButtonStyle(prominent: true)
            }
        }
    }

    private var heroStatusCard: some View {
        SurfaceCard(elevated: true) {
            HStack(spacing: GlassMetrics.spacingL) {
                appIconView
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: GlassMetrics.spacingXS) {
                    Text("WindowFlow")
                        .font(GlassMetrics.heroTitleFont)
                        .foregroundStyle(.primary)

                    HStack(spacing: 6) {
                        Image(systemName: statusSymbol)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(statusColor)
                            .accessibilityHidden(true)
                        Text(coordinator.statusSummary)
                            .font(GlassMetrics.rowLabelFont.weight(.regular))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }

                Spacer(minLength: GlassMetrics.spacingS)

                if coordinator.settings.enabled {
                    if isTimedPauseActive {
                        Button {
                            coordinator.resumeNow()
                        } label: {
                            Label("Resume", systemImage: "play.fill")
                        }
                        .wfGlassButtonStyle(prominent: false)
                        .accessibilityLabel("Resume hover-to-focus now")
                    } else {
                        Button {
                            coordinator.pauseForOneHour()
                        } label: {
                            Label("Pause 1 hr", systemImage: "pause.fill")
                        }
                        .wfGlassButtonStyle(prominent: false)
                        .accessibilityLabel("Pause hover-to-focus for 1 hour")
                    }
                }

                HStack(spacing: GlassMetrics.spacingS) {
                    Text(coordinator.settings.enabled ? "On" : "Off")
                        .font(GlassMetrics.rowLabelFont)
                        .foregroundStyle(coordinator.settings.enabled ? .primary : .secondary)
                        .frame(minWidth: 24, alignment: .trailing)

                    Toggle("Enable hover-to-focus", isOn: Binding(
                        get: { coordinator.settings.enabled },
                        set: { value in
                            coordinator.updateSettings {
                                $0.enabled = value
                                if value { $0.pausedUntil = nil }
                            }
                        }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(GlassColors.accent(for: colorScheme))
                    .accessibilityLabel("Enable hover-to-focus")
                }
            }
        }
    }

    @ViewBuilder
    private var appIconView: some View {
        if let icon = NSApp.applicationIconImage {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 44, height: 44)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
                    .fill(GlassColors.accent(for: colorScheme).opacity(0.14))
                    .frame(width: 44, height: 44)
                Image(systemName: "macwindow.on.rectangle")
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(GlassColors.accent(for: colorScheme))
            }
        }
    }

    private var presetCard: some View {
        SurfaceCard(
            title: "Delay Preset",
            trailing: {
                if coordinator.settings.matchingPreset == nil {
                    Label("Custom", systemImage: "slider.horizontal.3")
                        .font(GlassMetrics.sectionEyebrowFont)
                        .foregroundStyle(GlassColors.accent(for: colorScheme))
                        .padding(.horizontal, GlassMetrics.spacingS)
                        .padding(.vertical, 3)
                        .background {
                            Capsule(style: .continuous)
                                .fill(
                                    reduceTransparency
                                        ? Color(nsColor: .windowBackgroundColor)
                                        : GlassColors.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.18 : 0.10)
                                )
                        }
                }
            }
        ) {
            HStack(spacing: GlassMetrics.spacingM) {
                ForEach(DelayPreset.allCases) { preset in
                    PresetOptionCard(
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
            .wfAnimation(.spring(response: 0.28, dampingFraction: 0.82), value: coordinator.settings.matchingPreset, reduceMotion: reduceMotion)
        }
    }

    private var fineTuningCard: some View {
        SurfaceCard(title: "Fine-Tuning") {
            VStack(spacing: GlassMetrics.spacingL) {
                LabeledSliderRow(
                    title: "Hover delay",
                    subtitle: "Wait before raising a window",
                    value: Binding(
                        get: { Double(coordinator.settings.hoverDelayMs) },
                        set: { val in coordinator.updateSettings { $0.hoverDelayMs = Int(val.rounded()) } }
                    ),
                    in: 0...600,
                    step: 10,
                    formattedValue: "\(coordinator.settings.hoverDelayMs) ms"
                )

                Divider()
                    .opacity(0.6)

                LabeledSliderRow(
                    title: "Movement threshold",
                    subtitle: "Ignore small pointer jitter",
                    value: Binding(
                        get: { coordinator.settings.movementThresholdPoints },
                        set: { val in coordinator.updateSettings { $0.movementThresholdPoints = (val * 2).rounded() / 2 } }
                    ),
                    in: 0...20,
                    step: 0.5,
                    formattedValue: String(format: "%.1f pt", coordinator.settings.movementThresholdPoints)
                )
            }
        }
    }

    private var pauseAndStartupCard: some View {
        SurfaceCard(title: "Pause & Startup") {
            VStack(spacing: GlassMetrics.spacingM) {
                HStack(spacing: GlassMetrics.spacingM) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hold to pause")
                            .font(GlassMetrics.rowLabelFont)
                            .foregroundStyle(.primary)
                        Text("Temporarily suspend switching while held")
                            .font(GlassMetrics.rowSubtitleFont)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: GlassMetrics.spacingS)
                    Picker("Hold to pause", selection: Binding(
                        get: { coordinator.settings.pauseKey },
                        set: { key in coordinator.updateSettings { $0.pauseKey = key } }
                    )) {
                        ForEach(PauseModifierKey.allCases) { key in
                            Text(key.displayName).tag(key)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    .accessibilityLabel("Hold to pause")
                }

                Divider()
                    .opacity(0.6)

                HStack(spacing: GlassMetrics.spacingM) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Launch at login")
                            .font(GlassMetrics.rowLabelFont)
                            .foregroundStyle(.primary)
                        Text("Start quietly in the menu bar when you sign in")
                            .font(GlassMetrics.rowSubtitleFont)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: GlassMetrics.spacingS)
                    Toggle("Launch at login", isOn: Binding(
                        get: { coordinator.settings.launchAtLogin },
                        set: { coordinator.setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .tint(GlassColors.accent(for: colorScheme))
                    .accessibilityLabel("Launch at login")
                }
            }
        }
    }
}

private struct PresetOptionCard: View {
    let preset: DelayPreset
    let isSelected: Bool
    let isHovered: Bool
    let onHoverChanged: (Bool) -> Void
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var shortSubtitle: String {
        switch preset {
        case .instant: return "Snappy switching"
        case .balanced: return "Recommended"
        case .calm: return "Extra protection"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
        let accent = GlassColors.accent(for: colorScheme)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center) {
                    Text(preset.displayName)
                        .font(GlassMetrics.rowLabelFont.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: GlassMetrics.spacingXS)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : .secondary.opacity(0.6))
                        .accessibilityHidden(true)
                }

                Text("\(preset.delayMs) ms")
                    .font(GlassMetrics.metricValueFont)
                    .foregroundStyle(isSelected ? accent : .primary)

                Text(shortSubtitle)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(GlassMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: isSelected ? .selectedContentBackgroundColor : .windowBackgroundColor).opacity(isSelected ? 0.14 : 1.0))
                } else {
                    shape.fill(
                        isSelected
                            ? accent.opacity(colorScheme == .dark ? 0.16 : 0.09)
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
                    lineWidth: isSelected ? 1.5 : (contrast == .increased ? 1.0 : 0.75)
                )
            }
            .shadow(
                color: (isSelected && !reduceTransparency) ? GlassColors.accentGlow(for: colorScheme) : .clear,
                radius: 8,
                y: 2
            )
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChanged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.displayName), \(preset.delayMs) milliseconds, \(shortSubtitle)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

// MARK: - Apps (refactored fully in Phase 3)

private struct AppsSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Per-app exclusions and custom hover delays.")
                    .foregroundStyle(.secondary)
                Spacer()
                if let countdown = coordinator.pickerCountdown {
                    Label("Point at an app (\(countdown)s)…", systemImage: "scope")
                        .foregroundStyle(Color.accentColor)
                } else {
                    Button {
                        coordinator.startPointToAddAppRule(seconds: 3)
                    } label: {
                        Label("Pick App by Pointing", systemImage: "scope")
                    }
                }
            }

            if coordinator.settings.appRules.isEmpty {
                ContentUnavailableView(
                    "No Per-App Rules",
                    systemImage: "app.badge",
                    description: Text("Use \"Pick App by Pointing\" or the menu bar to exclude an app or set a custom delay.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(coordinator.settings.appRules) { rule in
                        AppRuleRow(rule: rule) { updated in
                            coordinator.updateSettings { $0.upsertRule(updated) }
                        } onDelete: {
                            coordinator.updateSettings { $0.removeRule(key: rule.key) }
                        }
                    }
                }
                .listStyle(.inset)
            }

            if let msg = coordinator.lastStatusMessage {
                Text(msg)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct AppRuleRow: View {
    let rule: AppRule
    let onUpdate: (AppRule) -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(rule.appName)
                    .fontWeight(.medium)
                Text(rule.key)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()

            Toggle("Exclude", isOn: Binding(
                get: { rule.excluded },
                set: { excluded in
                    var copy = rule
                    copy.excluded = excluded
                    onUpdate(copy)
                }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            Text(rule.excluded ? "Excluded" : "Allowed")
                .font(.caption)
                .foregroundStyle(rule.excluded ? .orange : .secondary)
                .frame(width: 58, alignment: .leading)

            if !rule.excluded {
                Stepper(
                    value: Binding(
                        get: { rule.customDelayMs ?? 100 },
                        set: { value in
                            var copy = rule
                            copy.customDelayMs = value
                            onUpdate(copy)
                        }
                    ),
                    in: 0...1000,
                    step: 20
                ) {
                    Text("\(rule.customDelayMs ?? 100) ms")
                        .monospacedDigit()
                        .font(.caption)
                }
                .frame(width: 115)
            }

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Guards

private struct GuardsSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GlassMetrics.spacingCardGap) {
                SurfaceCard(title: "Safety Guards") {
                    VStack(spacing: GlassMetrics.spacingM) {
                        GuardRow(
                            symbol: "keyboard",
                            title: "Typing guard",
                            subtitle: "Pause switching while you are actively typing (only timing is checked, never keystrokes).",
                            isOn: Binding(
                                get: { coordinator.settings.typingGuardEnabled },
                                set: { v in coordinator.updateSettings { $0.typingGuardEnabled = v } }
                            )
                        )

                        LabeledSliderRow(
                            title: "Quiet time after typing",
                            subtitle: "Delay before switching resumes",
                            value: Binding(
                                get: { Double(coordinator.settings.typingQuietMs) },
                                set: { v in coordinator.updateSettings { $0.typingQuietMs = Int(v.rounded()) } }
                            ),
                            in: 100...1500,
                            step: 50,
                            formattedValue: "\(coordinator.settings.typingQuietMs) ms",
                            disabled: !coordinator.settings.typingGuardEnabled
                        )
                        .padding(.leading, GlassMetrics.iconSquircleSize + GlassMetrics.spacingM)
                        .opacity(coordinator.settings.typingGuardEnabled ? 1.0 : 0.55)
                        .wfAnimation(.easeOut(duration: 0.16), value: coordinator.settings.typingGuardEnabled, reduceMotion: reduceMotion)

                        Divider()
                            .opacity(0.6)

                        GuardRow(
                            symbol: "menubar.rectangle",
                            title: "Menus, dialogs, Spotlight, and Mission Control guard",
                            subtitle: "Never switch while a menu, sheet, Spotlight, or Mission Control is open.",
                            isOn: Binding(
                                get: { coordinator.settings.menuGuardEnabled },
                                set: { v in coordinator.updateSettings { $0.menuGuardEnabled = v } }
                            )
                        )

                        Divider()
                            .opacity(0.6)

                        GuardRow(
                            symbol: "hand.draw",
                            title: "Drag guard",
                            subtitle: "Never switch while a mouse button is held down.",
                            isOn: Binding(
                                get: { coordinator.settings.dragGuardEnabled },
                                set: { v in coordinator.updateSettings { $0.dragGuardEnabled = v } }
                            )
                        )
                    }
                }

                SurfaceCard(title: "Focus Etiquette") {
                    VStack(spacing: GlassMetrics.spacingM) {
                        GuardRow(
                            symbol: "arrow.up.left.and.arrow.down.right",
                            title: "Pause in full-screen apps",
                            subtitle: "Stay out of the way when the frontmost app fills the display.",
                            isOn: Binding(
                                get: { coordinator.settings.pauseInFullScreen },
                                set: { v in coordinator.updateSettings { $0.pauseInFullScreen = v } }
                            )
                        )

                        Divider()
                            .opacity(0.6)

                        GuardRow(
                            symbol: "command",
                            title: "Respect keyboard switching (⌘-Tab)",
                            subtitle: "Keep your keyboard-selected window frontmost until the pointer enters another window.",
                            isOn: Binding(
                                get: { coordinator.settings.respectKeyboardSwitching },
                                set: { v in coordinator.updateSettings { $0.respectKeyboardSwitching = v } }
                            )
                        )
                    }
                }
            }
            .padding(GlassMetrics.spacingXL)
        }
    }
}

// MARK: - Inspector (refactored fully in Phase 3)

private struct InspectorTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var uiState: SettingsUIState

    private var filteredEntries: [DecisionEntry] {
        guard let outcomeFilter = uiState.outcomeFilter else { return coordinator.recentEntries }
        return coordinator.recentEntries.filter { $0.outcome == outcomeFilter }
    }

    var body: some View {
        let stats = coordinator.logStats()

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                StatPill(title: "Switched", value: "\(stats.switched)", tint: .green)
                StatPill(title: "Skipped", value: "\(stats.skipped)", tint: .secondary)
                StatPill(title: "Failed", value: "\(stats.failed)", tint: .red)
                if let p95 = stats.p95AddedLatencyMs {
                    StatPill(title: "P95 added", value: String(format: "%.1f ms", p95), tint: .blue)
                }
                Spacer()
                Picker("Filter", selection: $uiState.outcomeFilter) {
                    Text("All").tag(DecisionOutcome?.none)
                    Text("Switched").tag(Optional(DecisionOutcome.switched))
                    Text("Skipped").tag(Optional(DecisionOutcome.skipped))
                    Text("Waiting").tag(Optional(DecisionOutcome.waiting))
                    Text("Failed").tag(Optional(DecisionOutcome.failed))
                }
                .labelsHidden()
                .frame(width: 110)

                Button("Copy Report") {
                    coordinator.copyInspectorReport()
                }
                Button("Clear") {
                    coordinator.clearLog()
                }
            }

            if filteredEntries.isEmpty {
                ContentUnavailableView(
                    "No Decisions Logged Yet",
                    systemImage: "waveform.path.ecg",
                    description: Text("Move the pointer across windows to see every switch, skip, and failure reason here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filteredEntries) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        Circle()
                            .fill(color(for: entry.outcome))
                            .frame(width: 8, height: 8)
                            .padding(.top, 5)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(entry.targetApp ?? "—")
                                    .fontWeight(.medium)
                                if let title = entry.targetWindowTitle, !title.isEmpty {
                                    Text("· \(title)")
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(entry.timestamp, style: .time)
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Text(entry.reason.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.inset)
            }
        }
        .onAppear {
            coordinator.setInspectorVisible(true)
        }
        .onDisappear {
            coordinator.setInspectorVisible(false)
        }
    }

    private func color(for outcome: DecisionOutcome) -> Color {
        switch outcome {
        case .switched: return .green
        case .skipped: return .secondary
        case .waiting: return .blue
        case .failed: return .red
        }
    }
}

private struct StatPill: View {
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}
