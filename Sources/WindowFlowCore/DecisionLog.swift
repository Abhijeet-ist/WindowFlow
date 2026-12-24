import Foundation

/// Bounded in-memory log of recent hover decisions for the Inspector UI and copyable report.
public final class DecisionLog: @unchecked Sendable {
    public let capacity: Int
    private let lock = NSLock()
    private var storage: [DecisionEntry] = []

    public init(capacity: Int = 250) {
        self.capacity = max(10, capacity)
    }

    public func append(_ entry: DecisionEntry) {
        lock.lock()
        defer { lock.unlock() }
        storage.insert(entry, at: 0)
        if storage.count > capacity {
            storage.removeLast(storage.count - capacity)
        }
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }

    public var entries: [DecisionEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    public func entries(outcome: DecisionOutcome?) -> [DecisionEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let outcome else { return storage }
        return storage.filter { $0.outcome == outcome }
    }

    public func stats() -> (switched: Int, skipped: Int, waiting: Int, failed: Int, p95AddedLatencyMs: Double?) {
        lock.lock()
        defer { lock.unlock() }
        var switched = 0
        var skipped = 0
        var waiting = 0
        var failed = 0
        var latencies: [Double] = []

        for entry in storage {
            switch entry.outcome {
            case .switched:
                switched += 1
                if let lat = entry.addedLatencyMs {
                    latencies.append(lat)
                }
            case .skipped:
                skipped += 1
            case .waiting:
                waiting += 1
            case .failed:
                failed += 1
            }
        }

        let p95: Double?
        if latencies.isEmpty {
            p95 = nil
        } else {
            let sorted = latencies.sorted()
            let index = min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)
            p95 = sorted[max(0, index)]
        }

        return (switched, skipped, waiting, failed, p95)
    }

    /// Generates a plain-text report suitable for copying into a bug report or GitHub issue.
    public func formattedReport(settings: WindowFlowSettings? = nil, limit: Int = 50) -> String {
        let snapshot = Array(entries.prefix(limit))
        let summary = stats()
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        var lines: [String] = []
        lines.append("# WindowFlow Inspector Report")
        lines.append("Generated: \(formatter.string(from: Date()))")
        lines.append("Totals: \(summary.switched) switched, \(summary.skipped) skipped, \(summary.waiting) waiting, \(summary.failed) failed")
        if let p95 = summary.p95AddedLatencyMs {
            lines.append(String(format: "P95 added latency: %.1f ms", p95))
        }
        if let settings {
            lines.append("Settings: enabled=\(settings.enabled), delay=\(settings.hoverDelayMs)ms, threshold=\(settings.movementThresholdPoints)pt, typingQuiet=\(settings.typingQuietMs)ms, pauseKey=\(settings.pauseKey.rawValue), fullScreenPause=\(settings.pauseInFullScreen), guards=(typing:\(settings.typingGuardEnabled), menu:\(settings.menuGuardEnabled), drag:\(settings.dragGuardEnabled), cmdTab:\(settings.respectKeyboardSwitching)), rules=\(settings.appRules.count)")
        }
        lines.append("")
        lines.append("Recent decisions (\(snapshot.count)):")
        for entry in snapshot {
            let time = formatter.string(from: entry.timestamp)
            let target = entry.targetApp.map { app in
                if let title = entry.targetWindowTitle, !title.isEmpty {
                    return "\(app) — \(title)"
                }
                return app
            } ?? "—"
            lines.append("[\(time)] \(entry.outcome.rawValue.uppercased()) | \(target) | \(entry.reason.summary)")
        }
        return lines.joined(separator: "\n")
    }
}
