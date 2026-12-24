import Observation
import SwiftUI
import WindowFlowCore
import WindowFlowMac

@MainActor
@Observable
final class OnboardingUIState {
    var step = 0
    var activePracticeCard = 0
    var practiceSwitchCount = 0
    @ObservationIgnored
    var pendingPracticeSwitch: DispatchWorkItem?
    @ObservationIgnored
    var pendingPracticeSwitchID: UUID?

    func cancelPendingPracticeSwitch() {
        pendingPracticeSwitch?.cancel()
        pendingPracticeSwitch = nil
        pendingPracticeSwitchID = nil
    }
}

struct OnboardingView: View {
    @Bindable var coordinator: AppCoordinator
    @Environment(\.dismiss) private var dismiss
    var onFinish: (() -> Void)? = nil
    private let uiState = OnboardingUIState()

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("WindowFlow Setup")
                    .font(.title2.bold())
                Spacer()
                Text("Step \(uiState.step + 1) of 3")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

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
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                if uiState.step > 0 {
                    Button("Back") { uiState.step -= 1 }
                }
                Spacer()
                if uiState.step < 2 {
                    Button("Continue") { uiState.step += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Start Using WindowFlow") {
                        coordinator.updateSettings { $0.hasCompletedOnboarding = true }
                        if let onFinish {
                            onFinish()
                        } else {
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(24)
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Accessibility Permission", systemImage: "hand.raised.shield.fill")
                .font(.headline)

            Text("WindowFlow needs Accessibility access only to identify the window under your pointer and raise it when you pause over it.")
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Button("Open System Settings") {
                    coordinator.requestAccessibilityAccess()
                }
                .buttonStyle(.borderedProminent)

                if coordinator.isAccessibilityTrusted {
                    Label("Permission granted", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Label("Waiting for access…", systemImage: "clock")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)

            Text("No keystrokes are ever recorded or sent anywhere. The Inspector log stays strictly on your Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var practiceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Try Hovering", systemImage: "cursorarrow.motionlines")
                .font(.headline)

            Text("Move your pointer back and forth between these two practice windows to feel the \(coordinator.settings.hoverDelayMs) ms delay.")
                .foregroundStyle(.secondary)

            HStack(spacing: 16) {
                PracticeCard(
                    title: "Window A",
                    subtitle: "Notes",
                    isActive: uiState.activePracticeCard == 0
                ) {
                    schedulePracticeSwitch(to: 0)
                }
                PracticeCard(
                    title: "Window B",
                    subtitle: "Browser",
                    isActive: uiState.activePracticeCard == 1
                ) {
                    schedulePracticeSwitch(to: 1)
                }
            }
            .padding(.vertical, 8)

            Text("Practice switches: \(uiState.practiceSwitchCount)")
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .onDisappear {
            uiState.cancelPendingPracticeSwitch()
        }
    }

    private var presetStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Choose Your Feel", systemImage: "slider.horizontal.3")
                .font(.headline)

            Text("You can fine-tune delays, guards, and per-app rules anytime in Settings.")
                .foregroundStyle(.secondary)

            VStack(spacing: 10) {
                ForEach(DelayPreset.allCases) { preset in
                    let isSelected = coordinator.settings.matchingPreset == preset
                    Button {
                        coordinator.applyPreset(preset)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.displayName)
                                    .fontWeight(.semibold)
                                Text(preset.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 10)
                                .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.secondary.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func schedulePracticeSwitch(to card: Int) {
        uiState.cancelPendingPracticeSwitch()
        guard card != uiState.activePracticeCard else { return }
        let delay = Double(max(0, coordinator.settings.hoverDelayMs)) / 1000.0
        let switchID = UUID()
        let item = DispatchWorkItem {
            MainActor.assumeIsolated {
                guard uiState.pendingPracticeSwitchID == switchID else { return }
                uiState.pendingPracticeSwitch = nil
                uiState.pendingPracticeSwitchID = nil
                uiState.activePracticeCard = card
                uiState.practiceSwitchCount += 1
            }
        }
        uiState.pendingPracticeSwitchID = switchID
        uiState.pendingPracticeSwitch = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }
}

private struct PracticeCard: View {
    let title: String
    let subtitle: String
    let isActive: Bool
    let onHoverEnter: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle().fill(isActive ? Color.red : Color.secondary.opacity(0.4)).frame(width: 9, height: 9)
                Circle().fill(isActive ? Color.yellow : Color.secondary.opacity(0.4)).frame(width: 9, height: 9)
                Circle().fill(isActive ? Color.green : Color.secondary.opacity(0.4)).frame(width: 9, height: 9)
                Spacer()
                Text(isActive ? "Active" : "Inactive")
                    .font(.caption2)
                    .foregroundStyle(isActive ? .primary : .secondary)
            }
            Spacer()
            Text(title)
                .font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isActive ? Color(nsColor: .windowBackgroundColor) : Color.secondary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isActive ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: isActive ? 2 : 1)
        )
        .shadow(color: isActive ? .black.opacity(0.14) : .clear, radius: 10, y: 4)
        .onHover { hovering in
            if hovering {
                onHoverEnter()
            }
        }
    }
}
