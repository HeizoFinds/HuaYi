// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices

// Inspect only the selection in the foreground app, never the clipboard or a field's full value.
enum SelectionReader {
  static func clean(_ text: String?) -> String? {
    guard let text else { return nil }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.rangeOfCharacter(from: .letters) != nil else { return nil }
    return trimmed
  }
  static func screenPoint(_ point: CGPoint) -> CGPoint {
    CGPoint(x: point.x, y: CGDisplayBounds(CGMainDisplayID()).height - point.y)
  }
  private static func attribute(_ name: String, on element: AXUIElement) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else {
      return nil
    }
    return value
  }
  private static func element(_ name: String, on node: AXUIElement) -> AXUIElement? {
    guard let value = attribute(name, on: node), CFGetTypeID(value) == AXUIElementGetTypeID() else {
      return nil
    }
    return (value as! AXUIElement)
  }
  private static func secure(_ node: AXUIElement) -> Bool {
    (attribute(kAXSubroleAttribute, on: node) as? String) == kAXSecureTextFieldSubrole
      || (attribute("AXProtectedContent", on: node) as? Bool) == true
  }
  private static func selection(in node: AXUIElement) -> String? {
    if let text = clean(attribute(kAXSelectedTextAttribute, on: node) as? String) { return text }
    for (rangeName, converter) in [
      (kAXSelectedTextRangeAttribute, kAXStringForRangeParameterizedAttribute),
      ("AXSelectedTextMarkerRange", "AXStringForTextMarkerRange"),
    ] {
      guard let range = attribute(rangeName, on: node) else { continue }
      var value: CFTypeRef?
      if AXUIElementCopyParameterizedAttributeValue(node, converter as CFString, range, &value)
        == .success,
        let text = clean(value as? String)
      {
        return text
      }
    }
    return nil
  }
  // Chromium-based renderers may publish their accessibility tree only when requested.
  static func prepare(_ pid: pid_t, bundle: String) {
    guard AXIsProcessTrusted() else { return }
    let known = [
      "com.openai.codex", "com.openai.chat", "com.google.Chrome", "com.microsoft.VSCode",
      "com.microsoft.edgemac", "company.thebrowser.Browser", "com.brave.Browser",
      "org.chromium.Chromium",
    ]
    guard known.contains(bundle) else { return }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.16)
    if attribute("AXManualAccessibility", on: app) as? Bool != true {
      AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
  }

  static func read(_ pid: pid_t, at points: [CGPoint]) -> String? {
    guard AXIsProcessTrusted() else { return nil }
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.18)
    let focus = element(kAXFocusedUIElementAttribute, on: app)
    if let focus {
      AXUIElementSetMessagingTimeout(focus, 0.18)
      if secure(focus) { return nil }
      if let text = selection(in: focus) { return text }
    }
    var visited = Set<AXUIElement>()
    for point in points {
      var hit: AXUIElement?
      guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success
      else { continue }
      for _ in 0..<14 {
        guard let node = hit, visited.insert(node).inserted else { break }
        AXUIElementSetMessagingTimeout(node, 0.12)
        if secure(node) { return nil }
        if let text = selection(in: node) { return text }
        hit = element(kAXParentAttribute, on: node)
      }
    }
    return nil
  }
}
