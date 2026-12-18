// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

// Inspect only the selection in the foreground app, never the clipboard or a field's full value.
actor SelectionReader {
  // A slow AX call must not block either the main thread or a replacement reader.
  private let queue = DispatchSerialQueue(label: "local.huayi.selection.read", qos: .userInitiated)
  nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

  enum Result: Equatable {
    case text(String)
    case empty, blocked
  }

  static func clean(_ text: String?) -> String? {
    guard let text else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.rangeOfCharacter(from: .letters) != nil else { return nil }
    return trimmed
  }
  static func screenPoint(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
  }
  private func attribute(_ name: String, on element: AXUIElement) -> CFTypeRef? {
    guard !Task.isCancelled else { return nil }
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  private func element(_ name: String, on node: AXUIElement) -> AXUIElement? {
    guard let value = attribute(name, on: node), CFGetTypeID(value) == AXUIElementGetTypeID() else {
      return nil
    }
    return (value as! AXUIElement)
  }
  private func secure(_ node: AXUIElement) -> Bool {
    (attribute(kAXSubroleAttribute, on: node) as? String) == kAXSecureTextFieldSubrole
      || (attribute("AXProtectedContent", on: node) as? Bool) == true
  }
  private func selection(in node: AXUIElement) -> String? {
    if let text = Self.clean(attribute(kAXSelectedTextAttribute, on: node) as? String) {
      return text
    }
    for (rangeName, converters) in [
      (
        kAXSelectedTextRangeAttribute,
        [kAXStringForRangeParameterizedAttribute, "AXAttributedStringForRange"]
      ),
      (
        "AXSelectedTextMarkerRange",
        ["AXStringForTextMarkerRange", "AXAttributedStringForTextMarkerRange"]
      ),
    ] {
      guard !Task.isCancelled else { return nil }
      guard let range = attribute(rangeName, on: node) else { continue }
      for converter in converters {
        guard !Task.isCancelled else { return nil }
        var value: CFTypeRef?
        guard
          AXUIElementCopyParameterizedAttributeValue(node, converter as CFString, range, &value)
            == .success
        else { continue }
        let string = value as? String ?? (value as? NSAttributedString)?.string
        if let text = Self.clean(string) { return text }
      }
    }
    return nil
  }
  // Chromium-based renderers may publish their accessibility tree only when requested.
  func prepare(_ pid: pid_t, bundle: String, refresh: Bool) {
    guard !Task.isCancelled, AXIsProcessTrusted() else { return }
    let known = [
      "com.openai.codex", "com.openai.chat", "com.google.Chrome", "com.microsoft.VSCode",
      "com.microsoft.edgemac", "company.thebrowser.Browser", "com.brave.Browser",
      "org.chromium.Chromium",
    ]
    guard known.contains(bundle) else { return }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.16)
    if refresh || attribute("AXManualAccessibility", on: app) as? Bool != true {
      guard !Task.isCancelled else { return }
      AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
  }

  func read(_ pid: pid_t, at points: [CGPoint]) -> Result {
    guard !Task.isCancelled, AXIsProcessTrusted() else { return .blocked }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.18)
    let focus = element(kAXFocusedUIElementAttribute, on: app)
    if let focus {
      AXUIElementSetMessagingTimeout(focus, 0.18)
      if Task.isCancelled || secure(focus) { return .blocked }
      if let text = selection(in: focus) { return .text(text) }
    }
    // A web view can expose the selection only at the document level. The chat
    // action bar may already cover the end of the drag by the time we get here.
    var roots = [AXUIElement]()
    for point in points {
      guard !Task.isCancelled else { return .blocked }
      var hit: AXUIElement?
      guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success
      else { continue }
      if let hit { roots.append(hit) }
    }
    if let focus { roots.append(focus) }
    var visited = Set<AXUIElement>()
    for root in roots {
      var hit: AXUIElement? = root
      for _ in 0..<24 {
        guard let node = hit, visited.insert(node).inserted else { break }
        AXUIElementSetMessagingTimeout(node, 0.12)
        if Task.isCancelled || secure(node) { return .blocked }
        if node != focus, let text = selection(in: node) { return .text(text) }
        if node == app { break }
        hit = element(kAXParentAttribute, on: node)
      }
    }
    return .empty
  }
}
