// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

private let teal = Color(red: 0.00, green: 0.60, blue: 0.53)

private struct TranslationCard: View {
  let title: String
  let text: String
  let loading: Bool
  let failed: Bool
  let height: CGFloat
  let onClose: () -> Void
  @State private var copied = false
  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 7) {
        Image(systemName: failed ? "info.circle.fill" : "character.bubble.fill").foregroundStyle(
          failed ? Color.orange : teal)
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        if !failed && !loading {
          Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
          } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc").frame(width: 21, height: 18)
          }.buttonStyle(.plain).help("复制译文").accessibilityLabel("复制译文")
        }
        Button(action: onClose) { Image(systemName: "xmark").frame(width: 20, height: 18) }
          .buttonStyle(.plain).help("收起").accessibilityLabel("收起")
      }.font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
      if loading {
        HStack {
          ProgressView().controlSize(.small)
          Text("正在本机翻译…").font(.callout).foregroundStyle(.secondary)
        }
      } else if height > 226 {
        ScrollView { message.padding(.trailing, 6) }.frame(height: 226)
      } else {
        message
      }
    }.padding(.horizontal, 16).padding(.vertical, 14)
      .frame(width: 350, alignment: .leading)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(
          .primary.opacity(0.12), lineWidth: 0.6))
  }
  private var message: some View {
    Text(text).font(.system(size: failed ? 14 : 17)).lineSpacing(4)
      .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
  }
}

@MainActor final class Popup {
  private let window = NSPanel(
    contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless],
    backing: .buffered, defer: false)
  init() {
    window.hidesOnDeactivate = false
    window.isReleasedWhenClosed = false
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = true
    window.isMovable = false
    window.level = .popUpMenu
    window.becomesKeyOnlyIfNeeded = true
    window.collectionBehavior = [
      .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient,
    ]
    window.title = "划译 · 译文"
  }
  func hide() {
    window.orderOut(nil)
    window.contentView = nil
  }
  func show(
    title: String, text: String, at point: NSPoint, loading: Bool = false, failed: Bool = false,
    close: @escaping () -> Void
  ) {
    let measure =
      (text as NSString).boundingRect(
        with: NSSize(width: 310, height: 10000),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        attributes: [.font: NSFont.systemFont(ofSize: 17)]
      ).height * 1.23
    let content = NSHostingView(
      rootView: TranslationCard(
        title: title, text: text, loading: loading,
        failed: failed, height: measure, onClose: close))
    let size = content.fittingSize
    guard let display = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
    else { return }
    let r = display.visibleFrame.insetBy(dx: 10, dy: 10)
    let x = min(max(r.minX, point.x - 20), r.maxX - size.width)
    var y = point.y - 21 - size.height
    if y < r.minY { y = min(point.y + 24, r.maxY - size.height) }
    window.contentView = content
    window.setFrame(
      NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size), display: true)
    window.orderFrontRegardless()
    window.invalidateShadow()
  }
}
