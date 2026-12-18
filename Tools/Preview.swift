// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

// Render only HuaYi's native views with fixed example data, without capturing the screen.
@main
@MainActor
struct Preview {
  static func main() throws {
    _ = NSApplication.shared
    let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let latest = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
    let icon = NSImage(contentsOfFile: "build/HuaYi.app/Contents/Resources/AppIcon.icns")
    icon?.setName("AppIcon")
    for dark in [false, true] {
      let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
      NSApp.appearance = appearance
      for name in [
        "start", "trial", "access", "ready", "paused", "missing", "assistant", "scope",
        "review", "confirm", "overview", "verify", "repair", "test", "done", "manual",
        "unavailable", "click",
      ] {
        let model = GuideState(
          trusted: ["ready", "paused", "verify", "test", "done", "manual", "unavailable"].contains(
            name),
          instructions: AccessInstructions(version: latest))
        if name == "scope" { model.setupPhase = .scope }
        if name == "review" { model.setupPhase = .review }
        if name == "confirm" { model.setupPhase = .confirm }
        model.translatedElsewhere = name == "done"
        if name == "trial" { model.trial = .translated("图书馆九点开门。") }
        if name == "missing" { model.trial = .failed(LocalFailure.notInstalled.explanation) }
        if ["start", "trial", "missing"].contains(name) { model.page = .trial }
        model.paused = name == "paused"
        model.listenerUnavailable = name == "unavailable"
        if name == "manual" { model.triggers = .init(drag: false, doubleClick: false) }
        let guide = Guide(state: model, request: {}, showPage: { model.page = $0 }, resume: {})
        let assistant = SetupAssistant(
          state: model, openSettings: {}, refresh: {}, test: {}, move: {}, finish: {},
          preferences: {}, resume: {},
          instructions: name == "repair" ? .help : name == "overview" ? .overview : .add,
          sampleTime: name == "click" ? 1.12 : 2.96)
        let compact = !["start", "access", "ready", "missing", "trial"].contains(name)
        let root = compact ? AnyView(assistant) : AnyView(guide)
        let view = NSHostingView(rootView: root.environment(\.colorScheme, dark ? .dark : .light))
        let size = compact ? SetupAssistant.size : Guide.size
        let window = NSWindow(
          contentRect: NSRect(origin: .zero, size: size),
          styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        window.contentView = view
        window.setContentSize(size)
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        precondition(bounds.size == size, "Unexpected layout in " + name)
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
