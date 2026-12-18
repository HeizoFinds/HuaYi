// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

/// The cursor, menu and clicks below are drawn inside the assistant only.
struct DemoFrame {
  static let period = 4.5
  let time: Double

  init(elapsed: TimeInterval) {
    time = max(0, elapsed).truncatingRemainder(dividingBy: Self.period) / Self.period
  }

  func ramp(_ a: Double, _ b: Double) -> Double {
    let x = min(1, max(0, (time - a) / (b - a)))
    return x * x * (3 - 2 * x)
  }
  var menu: Double { ramp(0.25, 0.31) * (1 - ramp(0.86, 0.93)) }
  var highlighted: Bool { (0.53...0.87).contains(time) }
  var press: Double {
    1 - 0.2 * (ramp(0.20, 0.24) - ramp(0.24, 0.28) + ramp(0.65, 0.69) - ramp(0.69, 0.73))
  }
  var cursor: CGPoint {
    let initial = 1 - ramp(0.03, 0.20)
    let toRow = ramp(0.34, 0.56)
    let away = ramp(0.84, 0.98)
    return CGPoint(
      x: 33 + 119 * initial + 88 * toRow + 31 * away,
      y: 104 - 41 * initial - 43 * toRow + 2 * away)
  }
}

private struct PointerShape: Shape {
  func path(in rect: CGRect) -> Path {
    var p = Path()
    p.addLines([
      CGPoint(x: 1, y: 1), CGPoint(x: 1, y: 24), CGPoint(x: 7, y: 18), CGPoint(x: 12, y: 28),
      CGPoint(x: 16, y: 26), CGPoint(x: 11, y: 16), CGPoint(x: 20, y: 16),
    ])
    p.closeSubpath()
    return p
  }
}

struct PermissionDemo: View {
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var start = Date()
  @State private var frozen: TimeInterval?
  @State private var playRequested = false
  enum Scene {
    case add, scope, review, select, word

    var description: String {
      switch self {
      case .add: return "点列表下方的加号，再选择 HuaYi"
      case .scope: return "左下方 Override System Protections 是全局控制，右侧 Choose Apps 是指定应用"
      case .review: return "向下滚动查看 macOS 的权限清单，右侧是 OK，左下角是 Allow System & App Protection Override"
      case .select: return "拖选英文并松手"
      case .word: return "双击一个英文单词"
      }
    }
  }
  var sample: TimeInterval? = nil
  var scene: Scene = .add
  private var still: TimeInterval? {
    sample ?? frozen ?? (reduced && !playRequested ? 2.8 : nil)
  }

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      TimelineView(.animation(minimumInterval: 1 / 30, paused: still != nil)) { tick in
        let frame = DemoFrame(elapsed: still ?? tick.date.timeIntervalSince(start))
        switch scene {
        case .add: film(frame)
        case .scope: illustration { scope(frame) }
        case .review: illustration { review(frame) }
        case .select, .word: illustration { selection(frame) }
        }
      }.accessibilityHidden(true)
      Button {
        if let t = still {
          start = Date().addingTimeInterval(-t)
          playRequested = true
          frozen = nil
        } else {
          frozen = Date().timeIntervalSince(start)
        }
      } label: {
        Image(systemName: still == nil ? "pause.fill" : "play.fill")
          .font(.system(size: 10, weight: .semibold)).frame(width: 26, height: 26)
          .background(Color(nsColor: .windowBackgroundColor), in: Circle())
          .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
      }
      .buttonStyle(.plain).accessibilityLabel(still == nil ? "暂停动画" : "播放动画")
      .help(still == nil ? "暂停动画" : "播放动画").padding(8)
    }.frame(height: 140)
      .clipShape(RoundedRectangle(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(.primary.opacity(0.08)))
      .accessibilityElement(children: .contain)
      .accessibilityLabel("操作示范，" + scene.description)
      .id(scene)
  }

  private func illustration<Content: View>(
    @ViewBuilder content: () -> Content
  ) -> some View {
    let accent = Color.guideAccent(scheme)
    return ZStack(alignment: .topLeading) {
      LinearGradient(
        colors: [Color.blue.opacity(0.09), accent.opacity(0.17)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
      content()
    }.frame(width: 270, height: 140).allowsHitTesting(false)
  }

  private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    content().frame(width: 246, height: 116)
      .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
      .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(0.09)))
      .shadow(color: .black.opacity(0.14), radius: 5, y: 2).offset(x: 12, y: 12)
  }

  @ViewBuilder private func scope(_ frame: DemoFrame) -> some View {
    let accent = Color.guideAccent(scheme)
    let move = frame.ramp(0.06, 0.40) - frame.ramp(0.8, 0.99)
    card {
      VStack(spacing: 5) {
        HuaYiIcon(size: 25)
        Text("HuaYi").font(.system(size: 12, weight: .semibold))
        Divider().padding(.vertical, 1)
        HStack(spacing: 6) {
          Text("Override System Protections").foregroundStyle(accent)
            .font(.system(size: 9, weight: .semibold)).padding(5)
            .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(accent.opacity(0.4 + move * 0.6)))
          Text("Choose Apps").font(.system(size: 9, weight: .medium))
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 10)
      }
    }
    pointer(x: 160 - 74 * move, y: 48 + 50 * move)
  }

  @ViewBuilder private func review(_ frame: DemoFrame) -> some View {
    let accent = Color.guideAccent(scheme)
    let scroll = frame.ramp(0.27, 0.58) - frame.ramp(0.88, 1)
    let point = frame.ramp(0.58, 0.73) - frame.ramp(0.87, 1)
    card {
      VStack(spacing: 5) {
        VStack(spacing: 5) {
          ForEach(["数据与文件", "隐藏的照片", "网站与浏览记录", "控制 Mac", "键盘输入"], id: \.self) { item in
            HStack {
              Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.secondary)
              Text(item).font(.system(size: 10, weight: .medium))
              Spacer()
              Text("OK").font(.system(size: 10, weight: .semibold)).foregroundStyle(.red)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            }.padding(.horizontal, 8).frame(height: 21)
              .background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
          }
        }.fixedSize(horizontal: false, vertical: true)
          .offset(y: -52 * scroll).frame(height: 73, alignment: .top).clipped()
          .overlay(alignment: .trailing) {
            Capsule().fill(.secondary.opacity(0.5)).frame(width: 3, height: 28)
              .offset(x: 5, y: -22 + 44 * scroll)
          }
        Divider()
        Text("Allow System & App Protection Override")
          .font(.system(size: 9, weight: .medium))
          .foregroundStyle(point > 0.5 ? accent : Color.secondary)
          .padding(.horizontal, 5).frame(height: 18)
          .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
          .frame(maxWidth: .infinity, alignment: .leading)
      }.padding(.horizontal, 12)
    }
    pointer(x: 216 - 139 * point, y: 34 + 70 * point)
  }

  @ViewBuilder private func selection(_ frame: DemoFrame) -> some View {
    let word = scene == .word
    let progress = frame.ramp(0.18, 0.57)
    let showing = frame.ramp(0.60, 0.69) - frame.ramp(0.89, 0.99)
    let width: CGFloat = word ? (frame.time > 0.44 ? 50 : 0) : 180 * progress
    card {
      VStack(alignment: .leading, spacing: 13) {
        Text("The library opens at nine.").font(.system(size: 14, weight: .medium))
          .background(alignment: .leading) {
            Rectangle().fill(Color.blue.opacity(frame.time > 0.94 ? 0 : 0.25))
              .frame(width: width, height: 19).offset(x: word ? 28 : 0)
          }
        Text(word ? "图书馆" : "图书馆九点开门。").font(.system(size: 13, weight: .semibold))
          .padding(.horizontal, 10).frame(height: 29)
          .background(
            Color.guideAccent(scheme).opacity(0.12), in: RoundedRectangle(cornerRadius: 7)
          )
          .opacity(showing)
      }.frame(width: 184, alignment: .leading)
    }
    if word {
      ring(frame, at: 0.33, color: .blue).position(x: 97, y: 50)
      ring(frame, at: 0.44, color: .blue).position(x: 97, y: 50)
    }
    pointer(x: word ? 97 : 44 + 174 * progress, y: 51 + 12 * showing)
  }

  private func pointer(x: CGFloat, y: CGFloat, press: Double = 1) -> some View {
    PointerShape().fill(.black)
      .overlay(PointerShape().stroke(.white, style: StrokeStyle(lineWidth: 1.7, lineJoin: .round)))
      .frame(width: 22, height: 30).shadow(color: .black.opacity(0.4), radius: 1, y: 1)
      .scaleEffect(press, anchor: .topLeading).offset(x: x, y: y)
  }

  private func film(_ frame: DemoFrame) -> some View {
    let accent = Color.guideAccent(scheme)
    return ZStack(alignment: .topLeading) {
      LinearGradient(
        colors: scheme == .dark
          ? [Color(red: 0.12, green: 0.15, blue: 0.20), Color(red: 0.11, green: 0.27, blue: 0.25)]
          : [Color(red: 0.88, green: 0.91, blue: 0.95), Color(red: 0.83, green: 0.96, blue: 0.93)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
      VStack(alignment: .leading, spacing: 7) {
        RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .controlBackgroundColor))
          .overlay(RoundedRectangle(cornerRadius: 6).stroke(.primary.opacity(0.09)))
        HStack(spacing: 12) {
          Image(systemName: "plus").font(.system(size: 13, weight: .semibold))
            .foregroundStyle(accent).frame(width: 25, height: 21)
            .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(accent, lineWidth: 1.5))
          Image(systemName: "minus").font(.system(size: 12)).foregroundStyle(.tertiary)
        }.padding(.leading, 15)
      }.padding(9).frame(height: 111)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .shadow(color: .black.opacity(0.1), radius: 5, y: 2)
        .padding(.trailing, 24).offset(x: -4, y: 15)
      VStack(alignment: .leading, spacing: 4) {
        Text("Recently Requested").font(.system(size: 11, weight: .medium))
          .foregroundStyle(.secondary).padding(.horizontal, 5)
        HStack(spacing: 7) {
          HuaYiIcon(size: 20)
          Text("HuaYi").font(.system(size: 13, weight: .medium))
        }.padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
          .background(
            frame.highlighted ? Color(red: 0.02, green: 0.41, blue: 0.86) : Color.clear,
            in: RoundedRectangle(cornerRadius: 6)
          )
          .foregroundStyle(frame.highlighted ? Color.white : Color.primary)
      }.padding(6).frame(width: 157)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(.primary.opacity(0.1)))
        .shadow(color: .black.opacity(0.20), radius: 8, y: 3)
        .scaleEffect(0.84 + frame.menu * 0.16, anchor: .bottomLeading).opacity(frame.menu)
        .offset(x: 29, y: 17)
      ring(frame, at: 0.23, color: accent).position(x: 33, y: 104)
      ring(frame, at: 0.68, color: .white).position(x: 121, y: 61)
      pointer(x: frame.cursor.x, y: frame.cursor.y, press: frame.press)
    }.allowsHitTesting(false)
  }
  private func ring(_ frame: DemoFrame, at time: Double, color: Color) -> some View {
    let progress = frame.ramp(time, time + 0.12)
    return Circle().stroke(color, lineWidth: 2).frame(width: 34, height: 34)
      .scaleEffect(0.12 + progress).opacity(frame.time < time ? 0 : 1 - progress)
  }
}

/// A real file URL with copy-only semantics, even when the drag ends in Finder.
final class ApplicationDragSource: NSView, NSDraggingSource {
  static func item(for url: URL) -> NSPasteboardWriting { url as NSURL }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
  override func mouseDown(with event: NSEvent) {
    let origin = event.locationInWindow
    while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
      if next.type == .leftMouseUp { return }
      let point = next.locationInWindow
      guard hypot(point.x - origin.x, point.y - origin.y) > 3 else { continue }
      let url = Bundle.main.bundleURL
      let item = NSDraggingItem(pasteboardWriter: Self.item(for: url))
      let p = convert(point, from: nil)
      item.setDraggingFrame(
        NSRect(x: p.x - 24, y: p.y - 24, width: 48, height: 48),
        contents: NSWorkspace.shared.icon(forFile: url.path))
      beginDraggingSession(with: [item], event: next, source: self)
      return
    }
  }
  func draggingSession(
    _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
  ) -> NSDragOperation {
    .copy
  }
}

private struct DragSurface: NSViewRepresentable {
  func makeNSView(context: Context) -> NSView {
    let view = ApplicationDragSource()
    view.toolTip = "拖到系统设置的应用列表中"
    return view
  }
  func updateNSView(_ nsView: NSView, context: Context) {}
}

struct DraggableApp: View {
  var body: some View {
    HStack(spacing: 11) {
      HuaYiIcon(size: 37)
      VStack(alignment: .leading, spacing: 3) {
        Text("HuaYi.app").font(.system(size: 13, weight: .semibold))
        Text("也可将图标拖到应用列表").font(.system(size: 11)).foregroundStyle(.secondary)
      }
      Spacer()
      Image(systemName: "circle.grid.2x3.fill").font(.system(size: 12)).foregroundStyle(.tertiary)
    }.padding(.horizontal, 12).frame(height: 59)
      .overlay(
        RoundedRectangle(cornerRadius: 12).stroke(
          .secondary.opacity(0.52),
          style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
      )
      .overlay(DragSurface())
      .accessibilityElement(children: .combine)
      .accessibilityLabel("将 HuaYi.app 拖到系统设置的应用列表，也可通过下方帮助复制路径")
  }
}
