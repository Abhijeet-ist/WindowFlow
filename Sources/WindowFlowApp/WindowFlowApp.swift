import AppKit
import SwiftUI
import WindowFlowCore
import WindowFlowMac

@main
struct WindowFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Keep a silent Settings scene placeholder; all windows and the menu bar
        // item are managed by StatusBarController for exact single/double-click control.
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()
    private var statusBarController: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusBarController = StatusBarController(coordinator: coordinator)
        if !coordinator.settings.hasCompletedOnboarding {
            statusBarController?.openOnboarding()
        }
    }
}
