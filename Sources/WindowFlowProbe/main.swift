import AppKit
import Foundation
import WindowFlowCore
import WindowFlowMac

// Stage 0 ("Prove it") CLI probe from the WindowFlow build plan:
// Runs repeated raise-and-activate trials across open regular apps and reports
// success rate and P95 activation latency.

let args = CommandLine.arguments
var trials = 20
var settleMs = 120
var listOnly = false

var i = 1
while i < args.count {
    switch args[i] {
    case "--trials":
        if i + 1 < args.count, let v = Int(args[i + 1]) {
            trials = max(1, v)
            i += 1
        }
    case "--settle-ms":
        if i + 1 < args.count, let v = Int(args[i + 1]) {
            settleMs = max(20, v)
            i += 1
        }
    case "--list":
        listOnly = true
    case "--help", "-h":
        print("""
        Usage: windowflow-probe [options]
          --list          List candidate standard windows and exit
          --trials N      Number of switch trials to run (default: 20)
          --settle-ms N   Delay between switches in ms (default: 120)
        """)
        exit(0)
    default:
        break
    }
    i += 1
}

let service = WindowService()
let trusted = WindowService.isAccessibilityTrusted()
let windowTargets = service.listStandardWindowTargets()

print("WindowFlow Stage 0 Probe")
print("Accessibility trusted: \(trusted ? "YES" : "NO")")
print("Candidate apps (\(windowTargets.count)):")
for target in windowTargets {
    let win = target.identifier
    let title = win.windowTitle.map { " — \($0)" } ?? ""
    print("  • \(win.appName) (pid \(win.pid), \(win.bundleIdentifier ?? "no-bundle-id"))\(title)")
}

if listOnly {
    exit(0)
}

guard trusted else {
    print("\nError: Accessibility permission is not granted for this terminal.")
    print("Enable it in System Settings → Privacy & Security → Accessibility, then rerun.")
    exit(1)
}

guard windowTargets.count >= 2 else {
    print("\nNeed at least 2 open regular apps with visible windows to run switch trials.")
    exit(1)
}

let targetApps = Array(windowTargets.prefix(4))
print("\nRunning \(trials) raise-and-activate trials across \(targetApps.count) apps...")

var successes = 0
var failures = 0
var latenciesMs: [Double] = []
var failureReasons: [String] = []
let originalFront = NSWorkspace.shared.frontmostApplication

for trial in 0..<trials {
    let entry = targetApps[trial % targetApps.count]
    let target = entry.identifier
    let start = ProcessInfo.processInfo.systemUptime
    let result = service.raiseAndActivate(target: target, targetBounds: entry.bounds)
    let elapsedMs = (ProcessInfo.processInfo.systemUptime - start) * 1000.0

    switch result {
    case .confirmed:
        successes += 1
        latenciesMs.append(elapsedMs)
        print(String(format: "  [%02d/%02d] OK   %-20s (%.1f ms)", trial + 1, trials, (target.appName as NSString).utf8String ?? "", elapsedMs))
    case .notConfirmed(let actual):
        failures += 1
        let msg = "trial \(trial + 1): expected \(target.appName), got \(actual ?? "unknown")"
        failureReasons.append(msg)
        print(String(format: "  [%02d/%02d] FAIL %-20s (got %@)", trial + 1, trials, (target.appName as NSString).utf8String ?? "", actual ?? "unknown"))
    case .raiseFailed(let detail):
        failures += 1
        let msg = "trial \(trial + 1): \(target.appName) raise failed: \(detail)"
        failureReasons.append(msg)
        print("  [\(trial + 1)/\(trials)] FAIL \(target.appName): \(detail)")
    case .targetGone:
        failures += 1
        let msg = "trial \(trial + 1): \(target.appName) disappeared"
        failureReasons.append(msg)
        print("  [\(trial + 1)/\(trials)] FAIL \(target.appName): disappeared")
    }

    Thread.sleep(forTimeInterval: Double(settleMs) / 1000.0)
}

originalFront?.activate(options: [])

let sorted = latenciesMs.sorted()
let p50 = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
let p95 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(ceil(Double(sorted.count) * 0.95)) - 1)]
let rate = Double(successes) / Double(trials) * 100.0

print("\nSummary")
print(String(format: "  Success rate: %d/%d (%.1f%%)", successes, trials, rate))
print(String(format: "  Latency: p50 = %.1f ms, p95 = %.1f ms", p50, p95))
if !failureReasons.isEmpty {
    print("  Failures:")
    for reason in failureReasons {
        print("    - \(reason)")
    }
}
print(rate >= 95.0 ? "\nStage 0 gate: PASS (>= 95%)" : "\nStage 0 gate: FAIL (< 95%)")
