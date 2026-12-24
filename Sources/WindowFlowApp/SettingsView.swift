import Observation
import SwiftUI
import WindowFlowCore
import WindowFlowMac

@MainActor
@Observable
final class SettingsUIState {
    var selectedTab: SettingsView.SettingsTab = .general
    var outcomeFilter: DecisionOutcome?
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
    }

    var body: some View {
        @Bindable var ui = uiState
        TabView(selection: $ui.selectedTab) {
            GeneralSettingsTab(coordinator: coordinator)
                .tabItem { Label("General", systemImage: SettingsTab.general.icon) }
                .tag(SettingsTab.general)

            AppsSettingsTab(coordinator: coordinator)
                .tabItem { Label("Apps", systemImage: SettingsTab.apps.icon) }
                .tag(SettingsTab.apps)

            GuardsSettingsTab(coordinator: coordinator)
                .tabItem { Label("Guards", systemImage: SettingsTab.guards.icon) }
                .tag(SettingsTab.guards)

            InspectorTab(coordinator: coordinator, uiState: uiState)
                .tabItem { Label("Inspector", systemImage: SettingsTab.inspector.icon) }
                .tag(SettingsTab.inspector)
        }
        .padding(16)
    }
}

// MARK: - General

private struct GeneralSettingsTab: View {
    @Bindable var coordinator: AppCoordinator

    var body: some View {
        Form {
            if !coordinator.isAccessibilityTrusted {
                Section {
                    HStack {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Accessibility permission is required to read and raise windows.")
                        Spacer()
                        Button("Open Settings") {
                            coordinator.requestAccessibilityAccess()
                        }
                    }
                }
            }

            Section("Status") {
                Toggle("Enable hover-to-focus", isOn: Binding(
                    get: { coordinator.settings.enabled },
                    set: { value in coordinator.updateSettings { $0.enabled = value; if value { $0.pausedUntil = nil } } }
                ))
                HStack {
                    Text("Current state")
                    Spacer()
                    Text(coordinator.statusSummary)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Delay Preset") {
                Picker("Preset", selection: Binding<DelayPreset?>(
                    get: { coordinator.settings.matchingPreset },
                    set: { if let preset = $0 { coordinator.applyPreset(preset) } }
                )) {
                    ForEach(DelayPreset.allCases) { preset in
                        VStack(alignment: .leading) {
                            Text(preset.displayName)
                        }
                        .tag(Optional(preset))
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    Text("Hover delay")
                    Slider(
                        value: Binding(
                            get: { Double(coordinator.settings.hoverDelayMs) },
                            set: { val in coordinator.updateSettings { $0.hoverDelayMs = Int(val.rounded()) } }
                        ),
                        in: 0...600,
                        step: 10
                    )
                    Text("\(coordinator.settings.hoverDelayMs) ms")
                        .monospacedDigit()
                        .frame(width: 60, alignment: .trailing)
                }

                HStack {
                    Text("Movement threshold")
                    Slider(
                        value: Binding(
                            get: { coordinator.settings.movementThresholdPoints },
                            set: { val in coordinator.updateSettings { $0.movementThresholdPoints = (val * 2).rounded() / 2 } }
                        ),
                        in: 0...20,
                        step: 0.5
                    )
                    Text(String(format: "%.1f pt", coordinator.settings.movementThresholdPoints))
                        .monospacedDigit()
                        .frame(width: 60, alignment: .trailing)
                }
            }

            Section("Pause & Startup") {
                Picker("Hold to pause", selection: Binding(
                    get: { coordinator.settings.pauseKey },
                    set: { key in coordinator.updateSettings { $0.pauseKey = key } }
                )) {
                    ForEach(PauseModifierKey.allCases) { key in
                        Text(key.displayName).tag(key)
                    }
                }

                Toggle("Launch at login", isOn: Binding(
                    get: { coordinator.settings.launchAtLogin },
                    set: { coordinator.setLaunchAtLogin($0) }
                ))
            }

            if let message = coordinator.lastStatusMessage {
                Section {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Apps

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

    var body: some View {
        Form {
            Section("Safety Guards") {
                Toggle("Typing guard", isOn: Binding(
                    get: { coordinator.settings.typingGuardEnabled },
                    set: { v in coordinator.updateSettings { $0.typingGuardEnabled = v } }
                ))
                HStack {
                    Text("Quiet time after typing")
                    Slider(
                        value: Binding(
                            get: { Double(coordinator.settings.typingQuietMs) },
                            set: { v in coordinator.updateSettings { $0.typingQuietMs = Int(v.rounded()) } }
                        ),
                        in: 100...1500,
                        step: 50
                    )
                    Text("\(coordinator.settings.typingQuietMs) ms")
                        .monospacedDigit()
                        .frame(width: 64, alignment: .trailing)
                }
                .disabled(!coordinator.settings.typingGuardEnabled)

                Toggle("Menu, dialog, Spotlight, and Mission Control guard", isOn: Binding(
                    get: { coordinator.settings.menuGuardEnabled },
                    set: { v in coordinator.updateSettings { $0.menuGuardEnabled = v } }
                ))

                Toggle("Drag guard (no switch while mouse button is down)", isOn: Binding(
                    get: { coordinator.settings.dragGuardEnabled },
                    set: { v in coordinator.updateSettings { $0.dragGuardEnabled = v } }
                ))
            }

            Section("Focus Etiquette") {
                Toggle("Pause in full-screen apps", isOn: Binding(
                    get: { coordinator.settings.pauseInFullScreen },
                    set: { v in coordinator.updateSettings { $0.pauseInFullScreen = v } }
                ))

                Toggle("Respect keyboard switching (Cmd-Tab)", isOn: Binding(
                    get: { coordinator.settings.respectKeyboardSwitching },
                    set: { v in coordinator.updateSettings { $0.respectKeyboardSwitching = v } }
                ))
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Inspector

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
