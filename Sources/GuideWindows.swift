// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// All calculations are in screen points. Displays can have negative origins.
enum WindowPlacement {
  enum Side { case left, right }

  static func display(for target: CGRect?, pointer: CGPoint, screens: [CGRect]) -> Int? {
    if let target,
      let best = screens.indices.max(by: {
        area(screens[$0].intersection(target)) < area(screens[$1].intersection(target))
      }),
      area(screens[best].intersection(target)) > 0
    {
      return best
    }
    return screens.firstIndex { $0.contains(pointer) } ?? screens.indices.first
  }

  private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }

  static func frame(
    size: CGSize, in display: CGRect, beside target: CGRect? = nil,
    preferred: Side? = nil
  ) -> CGRect {
    let safe = display.insetBy(dx: 10, dy: 10)
    let width = min(safe.width, size.width)
    let height = min(safe.height, size.height)
    var x = safe.midX - width / 2
    var y = safe.midY - height / 2
    if let target, target.intersects(safe) {
      let right = safe.maxX - target.maxX
      let left = target.minX - safe.minX
      let automatic: Side =
        right >= width + 12 || (left < width + 12 && right >= left) ? .right : .left
      x = (preferred ?? automatic) == .right ? target.maxX + 12 : target.minX - width - 12
      y = target.midY - height / 2
    } else if let preferred {
      x = preferred == .right ? safe.maxX - width : safe.minX
    }
    return CGRect(
      x: max(safe.minX, min(x.rounded(), safe.maxX - width)),
      y: max(safe.minY, min(y.rounded(), safe.maxY - height)), width: width, height: height)
  }
}

/// A regular, key-capable window with its own close button. Unlike a utility
/// panel it stays visible when the user switches to System Settings.
private final class AssistantWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor
final class GuideWindows {
  private(set) var settings: NSWindow?
  private(set) var helper: NSWindow?
  private var tracking: Task<Void, Never>?
  private var retry: Task<Void, Never>?
  private var preferred: WindowPlacement.Side?
  private var lastOrigin: NSPoint?
  private var followTarget: String?
  private var follows = false
  private var lastTarget: NSRect?
  private weak var guide: GuideState?
  private static let settingsID = "com.apple.systempreferences"
  private static let editorID = "com.apple.TextEdit"
  private static let behavior: NSWindow.CollectionBehavior = [
    .canJoinAllSpaces, .fullScreenAuxiliary, .canJoinAllApplications,
  ]

  private static func screen(near target: CGRect? = nil) -> NSScreen? {
    let screens = NSScreen.screens
    guard
      let index = WindowPlacement.display(
        for: target, pointer: NSEvent.mouseLocation,
        screens: screens.map(\.frame))
    else { return NSScreen.main }
    return screens[index]
  }

  private func present(_ window: NSWindow) {
    if NSApp.isHidden { NSApp.unhide(nil) }
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    window.displayIfNeeded()
    // A menu closing or a Space transition can supersede the initial order.
    retry?.cancel()
    retry = Task { [weak window] in
      for delay in [180, 550] {
        do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
        guard let window, window.isVisible, !window.isMiniaturized, !NSApp.isHidden else { return }
        if !window.isOnActiveSpace || !window.occlusionState.contains(.visible) {
          window.orderFrontRegardless()
        }
      }
    }
  }

  func showSettings(root: Guide, page: GuideState.Page) {
    closeHelper()
    if settings == nil {
      let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: Guide.size),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      window.collectionBehavior = Self.behavior
      window.contentView = NSHostingView(rootView: root)
      window.setContentSize(Guide.size)
      settings = window
    }
    guard let window = settings else { return }
    window.title = page == .preferences ? "划译设置" : "试译一句"
    if let screen = Self.screen() {
      window.setFrame(
        WindowPlacement.frame(size: window.frame.size, in: screen.visibleFrame), display: true)
    }
    present(window)
  }

  func showHelper(root: SetupAssistant, needsAccess: Bool) {
    settings?.orderOut(nil)
    closeHelper()
    let panel = AssistantWindow(
      contentRect: NSRect(origin: .zero, size: SetupAssistant.size),
      styleMask: .borderless, backing: .buffered, defer: false)
    panel.title = "划译设置助手"
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isMovableByWindowBackground = true
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = Self.behavior
    panel.contentView = NSHostingView(rootView: root)
    panel.setContentSize(SetupAssistant.size)
    helper = panel
    guide = root.state
    if needsAccess {
      var tracker = SheetTracker()
      root.state.setupPhase = tracker.update(
        SetupObservation.read(Self.settingsID),
        now: ProcessInfo.processInfo.systemUptime)
    }
    preferred = nil
    followTarget = needsAccess ? Self.settingsID : nil
    lastTarget = nil
    follows = true
    placeHelper()
    present(panel)
    panel.invalidateShadow()
  }

  func raiseHelperIfVisible() -> Bool {
    guard let helper, helper.isVisible else { return false }
    present(helper)
    return true
  }

  func closeHelper() {
    tracking?.cancel()
    tracking = nil
    followTarget = nil
    guide = nil
    helper?.close()
    helper = nil
  }

  func windowClosed(_ window: NSWindow) {
    if window === helper {
      tracking?.cancel()
      tracking = nil
      helper = nil
    }
  }

  func moveHelper() {
    guard let helper, let screen = helper.screen ?? Self.screen() else { return }
    preferred = helper.frame.midX < screen.visibleFrame.midX ? .right : .left
    follows = true
    placeHelper()
  }

  func screenChanged() {
    if let settings, settings.isVisible, !settings.isMiniaturized,
      let screen = Self.screen(near: settings.frame),
      !screen.visibleFrame.contains(settings.frame)
    {
      settings.setFrame(
        WindowPlacement.frame(size: settings.frame.size, in: screen.visibleFrame), display: true)
    }
    if let helper, helper.isVisible {
      follows = true
      placeHelper()
      helper.orderFrontRegardless()
    }
  }

  private func placeHelper(observed: CGRect? = nil) {
    guard let helper else { return }
    let target = observed ?? SetupObservation.read(followTarget).anchor
    guard let screen = Self.screen(near: target) else { return }
    lastTarget = target
    let side: WindowPlacement.Side? = target == nil && preferred == nil ? .right : preferred
    let frame = WindowPlacement.frame(
      size: SetupAssistant.size, in: screen.visibleFrame,
      beside: target, preferred: side)
    helper.setFrame(frame, display: true)
    lastOrigin = helper.frame.origin
  }

  func followSettings() {
    if guide?.setupPhase == .confirm { guide?.setupPhase = .add }
    follow(Self.settingsID)
  }
  func followExample() { follow(Self.editorID) }

  private func follow(_ bundle: String) {
    tracking?.cancel()
    follows = true
    followTarget = bundle
    lastTarget = nil
    tracking = Task { [weak self] in
      var tracker = SheetTracker()
      var sequence = 0
      while !Task.isCancelled {
        guard let self, let panel = self.helper, panel.isVisible, let guide = self.guide else {
          return
        }
        if let origin = self.lastOrigin,
          hypot(panel.frame.minX - origin.x, panel.frame.minY - origin.y) > 2
        {
          // Moving the helper stops repositioning but not the permission guide.
          self.follows = false
        }
        let settingUp = bundle == Self.settingsID && !guide.trusted
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let active = front == bundle || front == Bundle.main.bundleIdentifier
        if settingUp || (self.follows && (active || sequence < 6)) {
          let observation = SetupObservation.read(bundle)
          if settingUp {
            let phase = tracker.update(
              observation, now: ProcessInfo.processInfo.systemUptime, frontmost: front)
            if guide.setupPhase != phase { guide.setupPhase = phase }
          }
          if self.follows, let target = observation.anchor, target != self.lastTarget {
            self.placeHelper(observed: target)
            panel.orderFrontRegardless()
          } else if sequence < 6 && !panel.occlusionState.contains(.visible) {
            panel.orderFrontRegardless()
          }
        }
        sequence += 1
        do {
          try await Task.sleep(
            for: .milliseconds((active && settingUp) || sequence < 6 ? 240 : 850))
        } catch { return }
      }
    }
  }
}
