// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Only placement information. No AX access, titles, controls, input or screen pixels.
/// A sheet is a *hint* for displaying instructions, never evidence of a grant.
struct SetupObservation: Equatable {
  let anchor: CGRect?
  enum Panel { case scope, review }
  let panel: Panel?

  init(frontToBack frames: [CGRect]) {
    let windows = frames.filter { $0.width >= 250 && $0.height >= 140 }
    let front = windows.first
    anchor = front
    // In 27.3 the review sheet can be taller than its parent. AppKit moves it
    // vertically to fit the display. Only the horizontal centers stay aligned.
    guard let front, (390...670).contains(front.width), front.height >= 230,
      windows.dropFirst().contains(where: { parent in
        guard parent.width >= 560, parent.height >= 380, parent.width > front.width + 28,
          abs(parent.midX - front.midX) < 12
        else { return false }
        let overlap = parent.intersection(front)
        return !overlap.isNull && overlap.height >= min(parent.height, front.height) * 0.62
      })
    else {
      panel = nil
      return
    }
    panel = front.height >= front.width * 0.93 ? .review : .scope
  }

  static func appKitFrame(_ quartz: CGRect, primaryTop: CGFloat) -> CGRect {
    CGRect(x: quartz.minX, y: primaryTop - quartz.maxY, width: quartz.width, height: quartz.height)
  }

  @MainActor static func read(_ bundle: String?) -> SetupObservation {
    guard let bundle, ["com.apple.systempreferences", "com.apple.TextEdit"].contains(bundle),
      let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
        .processIdentifier,
      let top = NSScreen.screens.first?.frame.maxY,
      let windows = CGWindowListCopyWindowInfo(
        [.optionOnScreenOnly, .excludeDesktopElements],
        kCGNullWindowID) as? [[String: Any]]
    else { return .init(frontToBack: []) }
    var frames: [CGRect] = []
    for window in windows {
      guard window[kCGWindowOwnerPID as String] as? pid_t == pid,
        window[kCGWindowLayer as String] as? Int == 0,
        let info = window[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: info)
      else { continue }
      frames.append(appKitFrame(rect, primaryTop: top))
    }
    return .init(frontToBack: frames)
  }
}

/// Navigation hints only. A closed review can mean either authentication or
/// cancellation. Never claim that a click, a checkmark or a grant was observed.
struct SheetTracker {
  enum Phase { case add, scope, review, confirm }
  private(set) var phase: Phase = .add
  private var missingSince: TimeInterval?

  mutating func update(
    _ observation: SetupObservation, now: TimeInterval, frontmost: String? = nil
  ) -> Phase {
    let verifying =
      frontmost == "com.apple.LocalAuthentication.UIAgent"
      || frontmost == "com.apple.SecurityAgent"
    if verifying && phase != .add {
      phase = .confirm
      missingSince = nil
    } else if let panel = observation.panel {
      phase = panel == .review ? .review : .scope
      missingSince = nil
    } else if observation.anchor == nil {
      // Space changes and minimizing Settings are not cancellations.
      missingSince = nil
    } else if phase == .scope || phase == .review {
      if missingSince == nil { missingSince = now }
      // macOS may briefly show only the parent while replacing a sheet.
      if let since = missingSince, now - since >= (phase == .review ? 0.55 : 1.5) {
        phase = phase == .review ? .confirm : .add
        missingSince = nil
      }
    }
    return phase
  }
}
