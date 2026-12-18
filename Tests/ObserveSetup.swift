// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

/// Optional diagnostic. Run as a separate, untrusted .app with Launch Services.
/// No permission request or UI. Records only state changes and Settings panel bounds.
@main struct ObserveSetup {
  @MainActor static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let file = Bundle.main.bundleURL.deletingLastPathComponent()
      .appendingPathComponent("setup-observations.txt")
    let start = Date()
    var tracker = SheetTracker()
    var log = ""
    var last = ""
    let tick: @MainActor () -> Void = {
      let sample = SetupObservation.read("com.apple.systempreferences")
      let phase = tracker.update(
        sample, now: ProcessInfo.processInfo.systemUptime,
        frontmost: NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
      let mode =
        "AX=\(AXIsProcessTrusted()) stage=\(phase) rect=\(String(describing: sample.anchor))"
      if mode != last {
        log += "\(Date()) \(mode)\n"
        last = mode
        try? log.write(to: file, atomically: true, encoding: .utf8)
      }
      if Date().timeIntervalSince(start) > 90 { app.terminate(nil) }
    }
    tick()
    _ = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
      MainActor.assumeIsolated { tick() }
    }
    app.run()
  }
}
