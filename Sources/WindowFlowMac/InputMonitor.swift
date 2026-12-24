import AppKit
import CoreGraphics
import Foundation
import WindowFlowCore

/// Monitors global mouse movement, keystroke timestamps (never content),
/// and app-activation notifications for keyboard switching.
/// Mouse button and pause modifier state are queried live to avoid stuck state
/// when releases occur over WindowFlow's own windows.
public final class InputMonitor: @unchecked Sendable {
    public var onPointerMoved: ((NSPoint, TimeInterval) -> Void)?
    public var onAppActivatedBySystem: ((Int32) -> Void)?
    public var pauseKey: PauseModifierKey = .option

    private var monitors: [Any] = []
    private var workspaceObserver: NSObjectProtocol?
    private let stateLock = NSLock()
    private var _lastKeystrokeTime: TimeInterval?
    private var expectedActivationPID: Int32?
    private var expectedActivationExpiry: TimeInterval = 0

    public init() {}

    deinit {
        stop()
    }

    public var isRunning: Bool {
        !monitors.isEmpty
    }

    public var isMouseButtonDown: Bool {
        NSEvent.pressedMouseButtons != 0
    }

    public var lastKeystrokeTime: TimeInterval? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastKeystrokeTime
    }

    public var isPauseKeyHeld: Bool {
        stateLock.lock()
        let key = pauseKey
        stateLock.unlock()

        let flags = CGEventSource.flagsState(.combinedSessionState)
        switch key {
        case .none: return false
        case .option: return flags.contains(.maskAlternate)
        case .control: return flags.contains(.maskControl)
        case .shift: return flags.contains(.maskShift)
        case .command: return flags.contains(.maskCommand)
        }
    }

    /// Tells InputMonitor that WindowFlow itself is activating `pid` so the resulting
    /// `didActivateApplicationNotification` is not misclassified as Cmd-Tab.
    public func expectWindowFlowActivation(pid: Int32, windowSeconds: TimeInterval = 0.35) {
        stateLock.lock()
        expectedActivationPID = pid
        expectedActivationExpiry = ProcessInfo.processInfo.systemUptime + windowSeconds
        stateLock.unlock()
    }

    public func start() {
        guard monitors.isEmpty else { return }

        if let moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved], handler: { [weak self] _ in
            let point = NSEvent.mouseLocation
            let now = ProcessInfo.processInfo.systemUptime
            self?.onPointerMoved?(point, now)
        }) {
            monitors.append(moveMonitor)
        }

        if let keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { [weak self] _ in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.stateLock.lock()
            self._lastKeystrokeTime = now
            self.stateLock.unlock()
        }) {
            monitors.append(keyMonitor)
        }

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            let pid = app.processIdentifier
            let now = ProcessInfo.processInfo.systemUptime

            self.stateLock.lock()
            let wasExpected = (self.expectedActivationPID == pid && now <= self.expectedActivationExpiry)
            if wasExpected {
                self.expectedActivationPID = nil
            }
            self.stateLock.unlock()

            if !wasExpected {
                self.onAppActivatedBySystem?(pid)
            }
        }
    }

    public func stop() {
        for monitor in monitors {
            NSEvent.removeMonitor(monitor)
        }
        monitors.removeAll()

        if let workspaceObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
            self.workspaceObserver = nil
        }

        stateLock.lock()
        expectedActivationPID = nil
        stateLock.unlock()
    }
}
