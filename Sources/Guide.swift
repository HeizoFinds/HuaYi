// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

struct AccessInstructions {
  let pane: String
  let usesOverride: Bool
  static let settingsURL = URL(
    string:
      "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
  )!

  init(version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
    usesOverride = (version.majorVersion, version.minorVersion) >= (27, 3)
    if usesOverride {
      pane = "System & App Protection Override"
    } else if version.majorVersion >= 27 {
      pane = "Device Control and Data Access"
    } else {
      pane = "辅助功能（Accessibility）"
    }
  }
}

struct SelectionTriggers: Equatable {
  var drag = true
  var doubleClick = true
  var automatic: Bool { drag || doubleClick }

  func accepts(distance: CGFloat, dragged: Bool, clickCount: Int) -> Bool {
    if dragged && distance >= 2 { return drag }
    return doubleClick && clickCount >= 2
  }
}

@MainActor final class GuideState: ObservableObject {
  enum Trial: Equatable {
    case idle, working
    case translated(String)
    case failed(String)
  }
  enum Page { case preferences, trial }
  enum Issue: String {
    case empty = "没读到选区，请换一段可复制的正文"
    case blocked = "取词受限，已跳过该选区"
    case translation = "已读到选区，本机翻译未完成"
  }

  @Published var trusted: Bool
  @Published var setupPhase: SheetTracker.Phase = .add
  @Published var paused = false
  @Published var trial: Trial = .idle
  @Published var page: Page = .preferences
  @Published var translatedElsewhere = false
  @Published var listenerUnavailable = false
  @Published var lastIssue: Issue?
  @Published var lastGesture: Date?
  @Published var lastWake: Date?
  @Published var triggers: SelectionTriggers {
    didSet {
      guard triggers != oldValue else { return }
      defaults?.set(triggers.drag, forKey: "translateOnDrag")
      defaults?.set(triggers.doubleClick, forKey: "translateOnDoubleClick")
      triggersChanged?()
    }
  }
  var triggersChanged: (() -> Void)?
  var finishDemo: ((String, NSPoint?) -> Void)?
  let instructions: AccessInstructions
  private let defaults: UserDefaults?

  init(trusted: Bool, instructions: AccessInstructions = .init(), defaults: UserDefaults? = nil) {
    self.trusted = trusted
    self.instructions = instructions
    self.defaults = defaults
    self.triggers = SelectionTriggers(
      drag: defaults?.object(forKey: "translateOnDrag") as? Bool ?? true,
      doubleClick: defaults?.object(forKey: "translateOnDoubleClick") as? Bool ?? true)
  }

  // A system-requested restart can interrupt setup. Keep only a short-lived
  // timestamp, never a supposed permission result or the user's selection.
  private let setupResumeKey = "pendingSetupVerification"
  func markSetupPending(at time: Date = Date()) {
    if !trusted { defaults?.set(time, forKey: setupResumeKey) }
  }
  func endSetup() { defaults?.removeObject(forKey: setupResumeKey) }
  func resumeSetupIfAuthorized(at now: Date = Date()) -> Bool {
    guard let started = defaults?.object(forKey: setupResumeKey) as? Date else { return false }
    endSetup()
    return trusted && (0...1800).contains(now.timeIntervalSince(started))
  }

  var permissionLabel: String {
    if !trusted { return "尚未获得取词权限" }
    if paused { return "已授权，划词已暂停" }
    if listenerUnavailable { return "已授权，监听未启动" }
    if !triggers.automatic { return "已授权，仅手动翻译" }
    return "已授权，可在其他应用取词"
  }
  func updateAccess(_ granted: Bool) {
    if granted != trusted { setupPhase = .add }
    if !granted {
      translatedElsewhere = false
      lastIssue = nil
      listenerUnavailable = false
    }
    trusted = granted
  }
  func recordIssue(_ issue: Issue?) {
    if issue != nil { translatedElsewhere = false }
    lastIssue = issue
  }
  func beginSelection() {
    lastGesture = Date()
    lastIssue = nil
    translatedElsewhere = false
  }
  func resetPendingTrial() {
    if trial == .working { trial = .idle }
  }
}

struct HuaYiIcon: View {
  let size: CGFloat
  var body: some View {
    Image(nsImage: NSImage(named: "AppIcon") ?? NSApp.applicationIconImage)
      .resizable().interpolation(.high).frame(width: size * 1.22, height: size * 1.22)
      .frame(width: size, height: size).accessibilityHidden(true)
  }
}

extension Color {
  static func guideAccent(_ scheme: ColorScheme) -> Self {
    scheme == .dark
      ? Color(red: 0.35, green: 0.87, blue: 0.79)
      : Color(red: 0.01, green: 0.41, blue: 0.36)
  }
}

private struct GroupBoxSurface: ViewModifier {
  func body(content: Content) -> some View {
    content.frame(maxWidth: .infinity, alignment: .leading)
      .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(.primary.opacity(0.10), lineWidth: 1))
  }
}

private final class DemoField: NSTextView {
  weak var model: GuideState?
  override func mouseDown(with event: NSEvent) {
    let origin = event.locationInWindow
    super.mouseDown(with: event)
    guard let model, let window else { return }
    let end = window.mouseLocationOutsideOfEventStream
    let distance = hypot(end.x - origin.x, end.y - origin.y)
    guard
      model.triggers.accepts(
        distance: distance, dragged: distance >= 2, clickCount: event.clickCount)
    else { return }
    let range = selectedRange()
    guard range.length > 0, NSMaxRange(range) <= (string as NSString).length,
      let selected = SelectionReader.clean((string as NSString).substring(with: range))
    else { return }
    model.finishDemo?(selected, window.convertPoint(toScreen: end))
  }
}

private struct SampleText: NSViewRepresentable {
  static let sentence = "The library opens at nine."
  let state: GuideState
  func makeNSView(context: Context) -> NSTextView {
    let box = DemoField(frame: NSRect(x: 0, y: 0, width: 390, height: 38))
    box.model = state
    box.string = Self.sentence
    box.isRichText = false
    box.isEditable = false
    box.isSelectable = true
    box.drawsBackground = false
    box.font = NSFont.systemFont(ofSize: 23, weight: .medium)
    box.textColor = .labelColor
    box.textContainer?.lineFragmentPadding = 0
    box.textContainerInset = NSSize(width: 0, height: 2)
    box.textContainer?.widthTracksTextView = true
    box.setAccessibilityLabel("划选示例")
    return box
  }
  func updateNSView(_ nsView: NSTextView, context: Context) {}
}

/// A preferences window, opened on demand. The translation service lives in the menu bar.
struct Guide: View {
  static let size = NSSize(width: 472, height: 394)
  @ObservedObject var state: GuideState
  let request: () -> Void
  let showPage: (GuideState.Page) -> Void
  let resume: () -> Void
  @Environment(\.colorScheme) private var scheme

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if state.page == .trial { trial } else { preferences }
    }
    .padding(.horizontal, 22).padding(.vertical, 18)
    .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    .background(Color(nsColor: .windowBackgroundColor))
  }
  private func section(_ text: String) -> some View {
    Text(text).font(.system(size: 12, weight: .semibold)).padding(.leading, 3)
      .padding(.top, 17).padding(.bottom, 7)
  }
  private func valueRow(_ name: String, _ value: String) -> some View {
    HStack {
      Text(name)
      Spacer()
      Text(value).font(.system(size: 12)).foregroundStyle(.secondary)
    }.frame(height: 42)
  }
  private func switchRow(_ name: String, _ enabled: Binding<Bool>) -> some View {
    HStack {
      Text(name)
      Spacer()
      Toggle(name, isOn: enabled).labelsHidden().accessibilityLabel(name)
    }.frame(height: 42)
  }
  @ViewBuilder private var preferences: some View {
    HStack(spacing: 12) {
      HuaYiIcon(size: 37)
      VStack(alignment: .leading, spacing: 3) {
        Text("跨应用划词").font(.system(size: 14, weight: .semibold))
        Text(state.permissionLabel).font(.system(size: 12)).foregroundStyle(.secondary)
      }
      Spacer()
      Button("打开设置助手…", action: request)
        .buttonStyle(.borderedProminent).controlSize(.large)
    }.padding(.horizontal, 14).frame(height: 70).modifier(GroupBoxSurface())
    section("取词方式")
    VStack(spacing: 0) {
      switchRow("选中文字，松手翻译", $state.triggers.drag)
      Divider()
      switchRow("双击单词翻译", $state.triggers.doubleClick)
    }.toggleStyle(.switch).controlSize(.regular).padding(.horizontal, 14).modifier(
      GroupBoxSurface())
    section("翻译")
    VStack(spacing: 0) {
      valueRow("源语言", "自动识别")
      Divider()
      valueRow("译文语言", "外语译成简体中文，中文译成英文")
    }.padding(.horizontal, 14).modifier(GroupBoxSurface())
    Spacer(minLength: 8)
    HStack {
      Label("本机翻译", systemImage: "checkmark.shield")
        .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.guideAccent(scheme))
      Spacer()
      if state.paused { Button("恢复划词", action: resume) }
      Button("试译一句") { showPage(.trial) }
    }
  }

  private var trialHint: String {
    switch (state.triggers.drag, state.triggers.doubleClick) {
    case (true, true): return "拖选英文或双击单词，译文会出现在鼠标旁。"
    case (true, false): return "拖选下方英文，松开鼠标看译文。"
    case (false, true): return "双击下方任意单词查看译文。"
    case (false, false): return "两种自动取词方式均已关闭，可以手动试译整句。"
    }
  }

  @ViewBuilder private var trial: some View {
    Label("内置试译，无需跨应用权限", systemImage: "checkmark.shield")
      .font(.callout).foregroundStyle(Color.guideAccent(scheme))
    Text(trialHint).padding(.top, 12)
    VStack(alignment: .leading, spacing: 8) {
      Text("英语").font(.callout).foregroundStyle(.secondary)
      SampleText(state: state).frame(height: 38)
      Divider().padding(.vertical, 4)
      Text("简体中文").font(.callout).foregroundStyle(.secondary)
      Group {
        switch state.trial {
        case .idle: Text("译文会显示在这里").foregroundStyle(.secondary)
        case .working: ProgressView().controlSize(.small)
        case .translated(let text): Text(text).fontWeight(.medium).textSelection(.enabled)
        case .failed(let text): Text(text).font(.system(size: 13)).foregroundStyle(.secondary)
        }
      }.font(.system(size: 18)).frame(minHeight: 38, alignment: .leading)
    }.padding(20).modifier(GroupBoxSurface()).padding(.top, 18)
    Spacer()
    HStack {
      Button("返回设置") { showPage(.preferences) }
      Spacer()
      Button("试译整句") { state.finishDemo?(SampleText.sentence, nil) }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    }
  }
}
