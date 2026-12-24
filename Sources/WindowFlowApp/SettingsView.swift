import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers
import WindowFlowCore
import WindowFlowMac

@MainActor
@Observable
final class SettingsUIState {
    var selectedTab: SettingsView.SettingsTab = .general
    var tabTransitionForward: Bool = true
    var outcomeFilter: DecisionOutcome?
    var hoveredPreset: DelayPreset?
    var appSearchQuery: String = ""
    let sliderInteraction = SliderInteractionState()

    /// Lazily caches resolved app icons while the Settings window is open.
    /// Released automatically when the window closes and its hosting controller is freed.
    @ObservationIgnored
    private var iconCache: [String: NSImage] = [:]
    @ObservationIgnored
    private lazy var fallbackAppIcon: NSImage = {
        let icon = NSWorkspace.shared.icon(for: .applicationBundle)
        icon.size = NSSize(width: 32, height: 32)
        return icon
    }()

    func appIcon(forRuleKey key: String) -> NSImage {
        if let cached = iconCache[key] {
            return cached
        }
        let resolved: NSImage
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: key) {
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 32, height: 32)
            resolved = icon
        } else {
            resolved = fallbackAppIcon
        }
        iconCache[key] = resolved
        return resolved
    }
}

struct SettingsView: View {
    @Bindable var coordinator: AppCoordinator
    private let uiState = SettingsUIState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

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

        var sortIndex: Int {
            switch self {
            case .general: return 0
            case .apps: return 1
            case .guards: return 2
            case .inspector: return 3
            }
        }
    }

    var body: some View {
        ZStack {
            GlassWindowBackground()

            VStack(spacing: 0) {
                headerBar(
                    selection: Binding(
                        get: { uiState.selectedTab },
                        set: { selectTab($0) }
                    )
                )
                .padding(.top, 14)
                .padding(.bottom, 10)
                .zIndex(2)

                tabContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                    .id(uiState.selectedTab)
                    .transition(tabTransition)
                    .zIndex(1)
            }
        }
        .background {
            // Invisible tab shortcuts (Cmd-1…Cmd-4) hidden from VoiceOver and Tab focus order.
            HStack(spacing: 0) {
                ForEach(SettingsTab.allCases) { tab in
                    Button(tab.rawValue) {
                        selectTab(tab)
                    }
                    .keyboardShortcut(tab.shortcutKey, modifiers: .command)
                }
            }
            .frame(width: 0, height: 0)
            .opacity(0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private var tabTransition: AnyTransition {
        if reduceMotion {
            return .identity
        }
        let insertionEdge: Edge = uiState.tabTransitionForward ? .trailing : .leading
        let removalEdge: Edge = uiState.tabTransitionForward ? .leading : .trailing
        return .asymmetric(
            insertion: .move(edge: insertionEdge).combined(with: .opacity),
            removal: .move(edge: removalEdge).combined(with: .opacity)
        )
    }

    private func selectTab(_ tab: SettingsTab) {
        guard uiState.selectedTab != tab else { return }
        let movingForward = tab.sortIndex > uiState.selectedTab.sortIndex
        uiState.tabTransitionForward = movingForward
        if reduceMotion {
            uiState.selectedTab = tab
        } else {
            withAnimation(GlassMotion.tabSlide) {
                uiState.selectedTab = tab
            }
        }
    }

    private func headerBar(selection: Binding<SettingsTab>) -> some View {
        HStack {
            Spacer(minLength: 76)
            LiquidGlassSegmentedTabs(
                tabs: SettingsTab.allCases,
                selection: selection,
                label: { $0.rawValue },
                icon: { $0.icon }
            )
            Spacer(minLength: 76)
        }
        .padding(.horizontal, GlassMetrics.spacingL)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch uiState.selectedTab {
        case .general:
            GeneralSettingsTab(coordinator: coordinator, uiState: uiState)
        case .apps:
            AppsSettingsTab(coordinator: coordinator, uiState: uiState)
                .padding(.horizontal, GlassMetrics.spacingXL)
                .padding(.top, GlassMetrics.spacingS)
                .padding(.bottom, GlassMetrics.spacingXL)
        case .guards:
            GuardsSettingsTab(coordinator: coordinator, uiState: uiState)
        case .inspector:
            InspectorTab(coordinator: coordinator, uiState: uiState)
                .padding(.horizontal, GlassMetrics.spacingXL)
                .padding(.top, GlassMetrics.spacingS)
                .padding(.bottom, GlassMetrics.spacingXL)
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
        .wfAnimation(GlassMotion.stateToggle, value: coordinator.isAccessibilityTrusted, reduceMotion: reduceMotion)
        .wfAnimation(GlassMotion.stateToggle, value: coordinator.settings.enabled, reduceMotion: reduceMotion)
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
                        .foregroundStyle(colorScheme == .dark ? Color(red: 0xC7 / 255, green: 0xD2 / 255, blue: 0xFE / 255) : GlassColors.accent(for: colorScheme))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background {
                            Capsule(style: .continuous)
                                .fill(
                                    reduceTransparency
                                        ? Color(nsColor: .windowBackgroundColor)
                                        : GlassColors.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.28 : 0.14)
                                )
                        }
                        .overlay {
                            Capsule(style: .continuous)
                                .strokeBorder(
                                    GlassColors.accent(for: colorScheme).opacity(colorScheme == .dark ? 0.45 : 0.28),
                                    lineWidth: 0.7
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
                        if reduceMotion {
                            coordinator.applyPreset(preset)
                        } else {
                            withAnimation(GlassMotion.stateToggle) {
                                coordinator.applyPreset(preset)
                            }
                        }
                    }
                }
            }
            .wfAnimation(GlassMotion.stateToggle, value: coordinator.settings.matchingPreset, reduceMotion: reduceMotion)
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
                    formattedValue: "\(coordinator.settings.hoverDelayMs) ms",
                    grooveSpec: SliderGrooveSpec(minorStep: 50, majorStep: 100),
                    interactionState: uiState.sliderInteraction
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
                    formattedValue: String(format: "%.1f pt", coordinator.settings.movementThresholdPoints),
                    grooveSpec: SliderGrooveSpec(minorStep: 1, majorStep: 5),
                    interactionState: uiState.sliderInteraction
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var shortSubtitle: String {
        switch preset {
        case .instant: return "Snappy switching"
        case .balanced: return "Recommended"
        case .calm: return "Extra protection"
        }
    }

    private var symbol: String {
        switch preset {
        case .instant: return "bolt.fill"
        case .balanced: return "gauge.medium"
        case .calm: return "leaf.fill"
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: GlassMetrics.radiusNested, style: .continuous)
        let accent = GlassColors.accent(for: colorScheme)

        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    GlassIconBadge(symbol: symbol, isActive: isSelected, activeTint: accent, size: 32)
                    Spacer(minLength: GlassMetrics.spacingXS)
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(isSelected ? accent : .secondary.opacity(0.6))
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.displayName)
                        .font(GlassMetrics.rowLabelFont.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(preset.delayMs) ms")
                        .font(GlassMetrics.metricValueFont)
                        .foregroundStyle(isSelected ? accent : .primary)
                    Text(shortSubtitle)
                        .font(GlassMetrics.rowSubtitleFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(GlassMetrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if reduceTransparency {
                    shape.fill(Color(nsColor: isSelected ? .selectedContentBackgroundColor : .windowBackgroundColor).opacity(isSelected ? 0.14 : 1.0))
                } else {
                    shape.fill(
                        isSelected
                            ? accent.opacity(colorScheme == .dark ? 0.22 : 0.12)
                            : (isHovered
                                ? (colorScheme == .dark ? Color.white.opacity(0.11) : Color.white.opacity(0.45))
                                : (colorScheme == .dark ? Color.white.opacity(0.05) : Color.white.opacity(0.24)))
                    )
                }
            }
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? AnyShapeStyle(accent)
                        : AnyShapeStyle(
                            GlassColors.fallbackRimGradient(
                                for: colorScheme,
                                increasedContrast: contrast == .increased
                            )
                        ),
                    lineWidth: isSelected ? 1.5 : (contrast == .increased ? 1.0 : 0.7)
                )
            }
            .shadow(
                color: (isSelected && !reduceTransparency) ? GlassColors.accentGlow(for: colorScheme) : .clear,
                radius: 10,
                y: 3
            )
            .scaleEffect(isHovered && !reduceMotion ? 1.014 : 1.0)
            .wfAnimation(GlassMotion.cardHover, value: isHovered, reduceMotion: reduceMotion)
            .wfAnimation(GlassMotion.stateToggle, value: isSelected, reduceMotion: reduceMotion)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover(perform: onHoverChanged)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(preset.displayName), \(preset.delayMs) milliseconds, \(shortSubtitle)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : [.isButton])
    }
}

// MARK: - Apps

private struct AppsSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var uiState: SettingsUIState
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    private var filteredRules: [AppRule] {
        let query = uiState.appSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return coordinator.settings.appRules }
        return coordinator.settings.appRules.filter { rule in
            rule.appName.localizedCaseInsensitiveContains(query)
                || rule.key.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: GlassMetrics.spacingM) {
            headerBar

            if coordinator.settings.appRules.isEmpty {
                SurfaceCard {
                    ContentUnavailableView {
                        Label("No Per-App Rules", systemImage: "app.badge")
                    } description: {
                        Text("Exclude an app from hover-to-focus or give it a custom hover delay.")
                    } actions: {
                        pointingControl
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if filteredRules.isEmpty {
                SurfaceCard {
                    ContentUnavailableView {
                        Label("No Matching Rules", systemImage: "magnifyingglass")
                    } description: {
                        Text("No app rules match \"\(uiState.appSearchQuery)\".")
                    } actions: {
                        Button("Clear Search") {
                            uiState.appSearchQuery = ""
                        }
                        .wfGlassButtonStyle(prominent: false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                SurfaceCard(padding: GlassMetrics.spacingXS) {
                    List {
                        ForEach(Array(filteredRules.enumerated()), id: \.element.id) { index, rule in
                            VStack(spacing: 0) {
                                AppRuleRow(
                                    rule: rule,
                                    icon: uiState.appIcon(forRuleKey: rule.key),
                                    onUpdate: { updated in
                                        coordinator.updateSettings { $0.upsertRule(updated) }
                                    },
                                    onDelete: {
                                        coordinator.updateSettings { $0.removeRule(key: rule.key) }
                                    }
                                )
                                .padding(.vertical, 6)
                                .padding(.horizontal, 10)

                                if index < filteredRules.count - 1 {
                                    Divider()
                                        .opacity(0.28)
                                        .padding(.horizontal, 10)
                                }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets())
                            .contextMenu {
                                Button("Delete Rule", systemImage: "trash", role: .destructive) {
                                    coordinator.updateSettings { $0.removeRule(key: rule.key) }
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }

            if let msg = coordinator.lastStatusMessage, !msg.isEmpty {
                Text(msg)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, GlassMetrics.spacingXS)
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: GlassMetrics.spacingM) {
            searchField
                .frame(maxWidth: 280)

            Spacer(minLength: GlassMetrics.spacingS)

            pointingControl
        }
    }

    private var searchField: some View {
        let shape = Capsule(style: .continuous)
        return HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField("Filter apps or bundle IDs", text: $uiState.appSearchQuery)
                .textFieldStyle(.plain)
                .font(GlassMetrics.rowLabelFont.weight(.regular))
                .accessibilityLabel("Filter app rules")

            if !uiState.appSearchQuery.isEmpty {
                Button {
                    uiState.appSearchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            if reduceTransparency {
                shape.fill(Color(nsColor: .controlBackgroundColor))
            } else {
                shape
                    .fill(.regularMaterial)
                    .overlay {
                        shape.fill(GlassColors.cardFill(for: colorScheme))
                    }
            }
        }
        .overlay {
            shape.strokeBorder(
                GlassColors.cardBorder(for: colorScheme, increasedContrast: contrast == .increased),
                lineWidth: contrast == .increased ? 1.0 : 0.75
            )
        }
    }

    @ViewBuilder
    private var pointingControl: some View {
        if let countdown = coordinator.pickerCountdown {
            HStack(spacing: 6) {
                Image(systemName: "scope")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(GlassColors.accent(for: colorScheme))
                Text("Point at an app (\(countdown)s)…")
                    .font(GlassMetrics.rowLabelFont)
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, GlassMetrics.spacingM)
            .padding(.vertical, 6)
            .wfControlGlassSurface(
                in: Capsule(style: .continuous),
                tint: GlassColors.accent(for: colorScheme).opacity(0.18),
                interactive: false
            )
            .wfAnimation(.easeOut(duration: 0.16), value: countdown, reduceMotion: reduceMotion)
            .accessibilityLabel("Point at an app, \(countdown) seconds remaining")
        } else {
            Button {
                coordinator.startPointToAddAppRule(seconds: 3)
            } label: {
                Label("Pick App by Pointing", systemImage: "scope")
            }
            .wfGlassButtonStyle(prominent: true)
            .help("Start a 3-second countdown to add the app under your pointer")
        }
    }
}

private struct AppRuleRow: View {
    let rule: AppRule
    let icon: NSImage
    let onUpdate: (AppRule) -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var statusColor: Color {
        rule.excluded ? GlassColors.statusWarning(for: colorScheme) : GlassColors.statusActive(for: colorScheme)
    }

    private var statusSymbol: String {
        rule.excluded ? "nosign" : "checkmark.circle.fill"
    }

    var body: some View {
        HStack(spacing: GlassMetrics.spacingM) {
            Image(nsImage: icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(rule.appName)
                    .font(GlassMetrics.rowLabelFont)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(rule.key)
                    .font(GlassMetrics.telemetryFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(minWidth: 140, alignment: .leading)

            Spacer(minLength: GlassMetrics.spacingS)

            if !rule.excluded {
                HStack(spacing: 6) {
                    Text("\(rule.customDelayMs ?? 100) ms")
                        .font(GlassMetrics.telemetryFont)
                        .foregroundStyle(.primary)
                        .frame(minWidth: 46, alignment: .trailing)

                    Stepper(
                        "Custom hover delay for \(rule.appName)",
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
                    )
                    .labelsHidden()
                    .accessibilityLabel("Custom hover delay for \(rule.appName)")
                    .accessibilityValue("\(rule.customDelayMs ?? 100) milliseconds")
                }
                .padding(.leading, 8)
                .padding(.trailing, 4)
                .padding(.vertical, 2)
                .background {
                    Capsule(style: .continuous)
                        .fill(colorScheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                }
            }

            HStack(spacing: 6) {
                Toggle("Exclude \(rule.appName)", isOn: Binding(
                    get: { rule.excluded },
                    set: { excluded in
                        var copy = rule
                        copy.excluded = excluded
                        if reduceMotion {
                            onUpdate(copy)
                        } else {
                            withAnimation(GlassMotion.stateToggle) {
                                onUpdate(copy)
                            }
                        }
                    }
                ))
                .toggleStyle(.switch)
                .labelsHidden()
                .tint(GlassColors.statusWarning(for: colorScheme))
                .accessibilityLabel("Exclude \(rule.appName)")

                Label(rule.excluded ? "Excluded" : "Allowed", systemImage: statusSymbol)
                    .font(GlassMetrics.rowSubtitleFont.weight(.medium))
                    .foregroundStyle(statusColor)
                    .frame(width: 78, alignment: .leading)
                    .accessibilityHidden(true)
            }

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(GlassColors.statusDanger(for: colorScheme))
            }
            .buttonStyle(.borderless)
            .frame(width: 26, height: 26)
            .help("Delete rule for \(rule.appName)")
            .accessibilityLabel("Delete rule for \(rule.appName)")
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Guards

private struct GuardsSettingsTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var uiState: SettingsUIState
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
                            disabled: !coordinator.settings.typingGuardEnabled,
                            grooveSpec: SliderGrooveSpec(minorStep: 100, majorStep: 200),
                            interactionState: uiState.sliderInteraction
                        )
                        .padding(.leading, GlassMetrics.iconSquircleSize + GlassMetrics.spacingM)
                        .opacity(coordinator.settings.typingGuardEnabled ? 1.0 : 0.50)
                        .wfAnimation(GlassMotion.stateToggle, value: coordinator.settings.typingGuardEnabled, reduceMotion: reduceMotion)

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
        .wfAnimation(GlassMotion.stateToggle, value: coordinator.isAccessibilityTrusted, reduceMotion: reduceMotion)
        .wfAnimation(GlassMotion.stateToggle, value: coordinator.settings.enabled, reduceMotion: reduceMotion)
    }
}

// MARK: - Inspector

private struct InspectorTab: View {
    @Bindable var coordinator: AppCoordinator
    @Bindable var uiState: SettingsUIState
    @Environment(\.colorScheme) private var colorScheme

    private var filteredEntries: [DecisionEntry] {
        guard let outcomeFilter = uiState.outcomeFilter else { return coordinator.recentEntries }
        return coordinator.recentEntries.filter { $0.outcome == outcomeFilter }
    }

    private var filterDisplayName: String {
        guard let filter = uiState.outcomeFilter else { return "All" }
        return label(for: filter)
    }

    var body: some View {
        let stats = coordinator.logStats()
        let p95Text = stats.p95AddedLatencyMs.map { String(format: "%.1f ms", $0) } ?? "—"

        VStack(alignment: .leading, spacing: GlassMetrics.spacingM) {
            HStack(spacing: GlassMetrics.spacingM) {
                StatTile(
                    title: "Switched",
                    value: "\(stats.switched)",
                    symbol: "checkmark.circle.fill",
                    tint: GlassColors.statusActive(for: colorScheme)
                )
                StatTile(
                    title: "Skipped",
                    value: "\(stats.skipped)",
                    symbol: "minus.circle.fill",
                    tint: .secondary
                )
                StatTile(
                    title: "Failed",
                    value: "\(stats.failed)",
                    symbol: "exclamationmark.octagon.fill",
                    tint: GlassColors.statusDanger(for: colorScheme)
                )
                StatTile(
                    title: "P95 added",
                    value: p95Text,
                    symbol: "speedometer",
                    tint: GlassColors.statusInfo(for: colorScheme)
                )
            }

            HStack(spacing: GlassMetrics.spacingM) {
                LiquidGlassSegmentedTabs(
                    tabs: InspectorFilterOption.allCases,
                    selection: Binding(
                        get: { InspectorFilterOption(outcome: uiState.outcomeFilter) },
                        set: { uiState.outcomeFilter = $0.outcome }
                    ),
                    label: { $0.title },
                    compact: true
                )
                .accessibilityLabel("Filter decisions by outcome")

                Spacer(minLength: GlassMetrics.spacingS)

                Button {
                    coordinator.copyInspectorReport()
                } label: {
                    Image(systemName: "doc.on.doc")
                        .frame(width: 16, height: 16)
                }
                .wfGlassButtonStyle(prominent: false)
                .buttonBorderShape(.circle)
                .help("Copy Report")
                .accessibilityLabel("Copy Inspector report")

                Button(role: .destructive) {
                    coordinator.clearLog()
                } label: {
                    Image(systemName: "trash")
                        .frame(width: 16, height: 16)
                }
                .wfGlassButtonStyle(prominent: false)
                .buttonBorderShape(.circle)
                .disabled(coordinator.recentEntries.isEmpty)
                .help("Clear log")
                .accessibilityLabel("Clear Inspector log")
            }

            if coordinator.recentEntries.isEmpty {
                SurfaceCard {
                    ContentUnavailableView(
                        "No Decisions Logged Yet",
                        systemImage: "waveform.path.ecg",
                        description: Text("Move the pointer across windows to see every switch, skip, and failure reason here.")
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if filteredEntries.isEmpty {
                SurfaceCard {
                    ContentUnavailableView {
                        Label("No \(filterDisplayName) Decisions", systemImage: "line.3.horizontal.decrease.circle")
                    } description: {
                        Text("Change the outcome filter to view other logged decisions.")
                    } actions: {
                        Button("Show All") {
                            uiState.outcomeFilter = nil
                        }
                        .wfGlassButtonStyle(prominent: false)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                SurfaceCard(padding: GlassMetrics.spacingXS) {
                    List(Array(filteredEntries.enumerated()), id: \.element.id) { index, entry in
                        VStack(spacing: 0) {
                            InspectorEntryRow(
                                entry: entry,
                                symbol: symbol(for: entry.outcome),
                                label: label(for: entry.outcome),
                                tint: color(for: entry.outcome)
                            )
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)

                            if index < filteredEntries.count - 1 {
                                Divider()
                                    .opacity(0.24)
                                    .padding(.horizontal, 10)
                            }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets())
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }

            if let msg = coordinator.lastStatusMessage, !msg.isEmpty {
                Text(msg)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, GlassMetrics.spacingXS)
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
        case .switched: return GlassColors.statusActive(for: colorScheme)
        case .skipped: return .secondary
        case .waiting: return GlassColors.statusInfo(for: colorScheme)
        case .failed: return GlassColors.statusDanger(for: colorScheme)
        }
    }

    private func symbol(for outcome: DecisionOutcome) -> String {
        switch outcome {
        case .switched: return "checkmark.circle.fill"
        case .skipped: return "minus.circle.fill"
        case .waiting: return "clock.fill"
        case .failed: return "exclamationmark.octagon.fill"
        }
    }

    private func label(for outcome: DecisionOutcome) -> String {
        switch outcome {
        case .switched: return "Switched"
        case .skipped: return "Skipped"
        case .waiting: return "Waiting"
        case .failed: return "Failed"
        }
    }
}

private enum InspectorFilterOption: String, CaseIterable, Identifiable {
    case all = "All"
    case switched = "Switched"
    case skipped = "Skipped"
    case waiting = "Waiting"
    case failed = "Failed"

    var id: String { rawValue }
    var title: String { rawValue }

    var outcome: DecisionOutcome? {
        switch self {
        case .all: return nil
        case .switched: return .switched
        case .skipped: return .skipped
        case .waiting: return .waiting
        case .failed: return .failed
        }
    }

    init(outcome: DecisionOutcome?) {
        switch outcome {
        case .none: self = .all
        case .switched: self = .switched
        case .skipped: self = .skipped
        case .waiting: self = .waiting
        case .failed: self = .failed
        }
    }
}

private struct InspectorEntryRow: View {
    let entry: DecisionEntry
    let symbol: String
    let label: String
    let tint: Color

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
                .padding(.top, 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(entry.targetApp ?? "—")
                        .font(GlassMetrics.rowLabelFont)
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let title = entry.targetWindowTitle, !title.isEmpty {
                        Text("· \(title)")
                            .font(GlassMetrics.rowLabelFont.weight(.regular))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: GlassMetrics.spacingS)

                    if let added = entry.addedLatencyMs {
                        Text(String(format: "+%.1f ms", added))
                            .font(GlassMetrics.telemetryFont)
                            .foregroundStyle(GlassColors.statusInfo(for: colorScheme))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background {
                                Capsule(style: .continuous)
                                    .fill(
                                        reduceTransparency
                                            ? Color(nsColor: .windowBackgroundColor)
                                            : GlassColors.statusInfo(for: colorScheme).opacity(colorScheme == .dark ? 0.16 : 0.09)
                                    )
                            }
                    }

                    Text(label)
                        .font(GlassMetrics.rowSubtitleFont.weight(.medium))
                        .foregroundStyle(tint)

                    Text(entry.timestamp, style: .time)
                        .font(GlassMetrics.telemetryFont)
                        .foregroundStyle(.secondary)
                }

                Text(entry.reason.summary)
                    .font(GlassMetrics.rowSubtitleFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label), \(entry.targetApp ?? "unknown app"), \(entry.reason.summary)")
    }
}
