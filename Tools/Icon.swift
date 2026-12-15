// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import Foundation

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for n in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let size = n * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: 1024, height: 1024)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let canvas = NSRect(x: 100, y: 100, width: 824, height: 824)
    let base = NSBezierPath(roundedRect: canvas, xRadius: 191, yRadius: 191)
    let ink = NSColor(srgbRed: 0.05, green: 0.23, blue: 0.42, alpha: 1)
    NSGradient(
      starting: NSColor(srgbRed: 0.04, green: 0.74, blue: 0.67, alpha: 1),
      ending: NSColor(srgbRed: 0.06, green: 0.29, blue: 0.75, alpha: 1))!.draw(in: base, angle: -60)
    let bubble = NSBezierPath(
      roundedRect: NSRect(x: 226, y: 340, width: 572, height: 392), xRadius: 100, yRadius: 100)
    NSColor.white.setFill()
    bubble.fill()
    let tail = NSBezierPath()
    tail.move(to: NSPoint(x: 348, y: 346))
    tail.line(to: NSPoint(x: 348, y: 240))
    tail.line(to: NSPoint(x: 484, y: 346))
    tail.close()
    tail.fill()
    ("文" as NSString).draw(
      at: NSPoint(x: 282, y: 410),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 220, weight: .semibold), .foregroundColor: ink,
      ])
    ("A" as NSString).draw(
      at: NSPoint(x: 531, y: 400),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: 228, weight: .bold),
        .foregroundColor: NSColor(srgbRed: 0.04, green: 0.55, blue: 0.57, alpha: 1),
      ])
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
