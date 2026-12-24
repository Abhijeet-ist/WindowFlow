import AppKit
import Foundation
import WindowFlowCore

/// Monitors global mouse movement, mouse button state, keystroke timestamps (never content),
/// modifier flags for the pause key, and app-activation notifications for keyboard switching.
public final class InputMonitor: @unchecked Sendable {
    public var onPointerMoved: ((NSPoint, TimeInterval) -> Void)?
    public var onAppActivatedBySystem: ((Int32) -> Void)?
    public var pauseKey: PauseModifierKey = .option

    private var monitors: [Any] = []
    private var workspaceObserver: NSObjectProtocol?
    private let stateLock = NSLock()
    private var _isMouseButtonDown = false
    private var _lastKeystrokeTime: TimeInterval?
    private var _currentModifiers: NSEvent.ModifierFlags = []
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
        stateLock.lock()
        defer { stateLock.unlock() }
        return _isMouseButtonDown
    }

    public var lastKeystrokeTime: TimeInterval? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastKeystrokeTime
    }

    public var isPauseKeyHeld: Bool {
        stateLock.lock()
        let flags = _currentModifiers
        let key = pauseKey
        stateLock.unlock()

        switch key {
        case .none: return false
        case .option: return flags.contains(.option)
        case .control: return flags.contains(.control)
        case .shift: return flags.contains(.shift)
        case .command: return flags.contains(.command)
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

        if let dragMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDragged, .rightMouseDragged, .otherMouseDragged],
            handler: { [weak self] _ in
                guard let self else { return }
                self.stateLock.lock()
                self._isMouseButtonDown = true
                self.stateLock.unlock()
            }
        ) {
            monitors.append(dragMonitor)
        }

        if let downMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] _ in
                guard let self else { return }
                self.stateLock.lock()
                self._isMouseButtonDown = true
                self.stateLock.unlock()
            }
        ) {
            monitors.append(downMonitor)
        }

        if let upMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseUp, .rightMouseUp, .otherMouseUp],
            handler: { [weak self] _ in
                guard let self else { return }
                self.stateLock.lock()
                self._isMouseButtonDown = false
                self.stateLock.unlock()
            }
        ) {
            monitors.append(upMonitor)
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

        if let flagsMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged], handler: { [weak self] event in
            guard let self else { return }
            self.stateLock.lock()
            self._currentModifiers = event.modifierFlags
            self.stateLock.unlock()
        }) {
            monitors.append(flagsMonitor)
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
        _isMouseButtonDown = false
        expectedActivationPID = nil
        stateLock.unlock()
    }
}
