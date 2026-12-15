// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

// Render the app's guide in isolation. No system settings or other app windows are read.
@main
@MainActor
struct Preview {
  static func main() throws {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let latest = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
    for dark in [false, true] {
      for name in ["start", "trial", "access", "ready", "paused", "missing"] {
        let model = GuideState(
          trusted: name == "ready", instructions: AccessInstructions(version: latest))
        if name == "trial" { model.trial = .translated("会议在九点开始。") }
        if name == "missing" { model.trial = .failed(LocalFailure.notInstalled.explanation) }
        if name == "access" || name == "ready" { model.page = .access }
        model.paused = name == "paused"
        let guide = Guide(state: model, request: {}, closeWindow: {}, resume: {})
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        NSApp.appearance = appearance
        let host = NSHostingController(
          rootView: guide.environment(\.colorScheme, dark ? .dark : .light))
        let window = NSWindow(contentViewController: host)
        window.appearance = appearance
        window.titleVisibility = .hidden
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.setContentSize(NSSize(width: 536, height: 492))
        window.isReleasedWhenClosed = false
        let view = host.view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.045))
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        let rep = NSBitmapImageRep(
          bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2),
          pixelsHigh: Int(bounds.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
          isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = bounds.size
        appearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: bounds, to: rep) }
        let dest = directory.appendingPathComponent(name + (dark ? "-dark" : "") + ".png")
        try rep.representation(using: .png, properties: [:])!.write(to: dest)
        window.close()
      }
    }
  }
}
