// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

enum SetupStep {
  case add, scope, review, confirm, help, overview, test, done, paused, disabled, unavailable
}

extension GuideState {
  /// Only system trust and an actual cross-app result can advance past the instructions.
  func assistantStep(instructions: SetupStep) -> SetupStep {
    if !trusted {
      if instructions == .help || instructions == .overview { return instructions }
      switch setupPhase {
      case .add: return .add
      case .scope: return .scope
      case .review: return self.instructions.usesOverride ? .review : .scope
      case .confirm: return .confirm
      }
    }
    if paused { return .paused }
    if !triggers.automatic { return .disabled }
    if listenerUnavailable { return .unavailable }
    return translatedElsewhere ? .done : .test
  }
}

struct SetupAssistant: View {
  static let size = NSSize(width: 304, height: 406)
  @ObservedObject var state: GuideState
  let openSettings: () -> Void
  let refresh: () -> Void
  let test: () -> Void
  let move: () -> Void
  let finish: () -> Void
  let preferences: () -> Void
  let resume: () -> Void
  @State var instructions: SetupStep = .add
  var sampleTime: TimeInterval? = nil
  @State private var copied = false
  @State private var checked = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  private var accent: Color { Color.guideAccent(scheme) }
  private var step: SetupStep { state.assistantStep(instructions: instructions) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        HuaYiIcon(size: 22)
        Text("划译设置助手").font(.system(size: 13, weight: .semibold))
        Spacer()
        Text(position).font(.system(size: 12)).monospacedDigit().foregroundStyle(.secondary)
        Button(action: move) {
          Image(systemName: "arrow.left.and.right").font(.system(size: 11, weight: .medium))
            .frame(width: 20, height: 22)
        }.buttonStyle(.plain).help("移到另一侧").accessibilityLabel("移到另一侧")
        Button(action: finish) {
          Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
            .frame(width: 22, height: 22).background(.secondary.opacity(0.14), in: Circle())
        }.buttonStyle(.plain).help("关闭助手").accessibilityLabel("关闭助手")
          .keyboardShortcut(.cancelAction)
      }
      if let index = stepIndex {
        HStack(spacing: 4) {
          ForEach(1...stepCount, id: \.self) { item in
            Capsule().fill(item <= index ? accent : Color.secondary.opacity(0.20))
              .frame(height: 3)
          }
        }.padding(.top, 12).accessibilityHidden(true)
      }
      Group {
        switch step {
        case .add: addApplication
        case .scope: permission
        case .review: review
        case .confirm: confirm
        case .overview: overview
        case .help: troubleshooting
        case .test, .done, .paused, .disabled, .unavailable: verification
        }
      }.transition(.opacity)
    }
    .padding(17)
    .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 19))
    .overlay(RoundedRectangle(cornerRadius: 19).stroke(.primary.opacity(0.16), lineWidth: 1))
    .onChange(of: state.trusted) { _, _ in
      instructions = .add
      checked = false
      copied = false
    }
    .onChange(of: state.setupPhase) { _, phase in
      if phase != .add {
        instructions = .add
        checked = false
      }
    }
    .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: step)
  }

  private var stepCount: Int { state.instructions.usesOverride ? 5 : 4 }
  private var stepIndex: Int? {
    switch step {
    case .add: return 1
    case .scope: return 2
    case .review: return 3
    case .confirm: return stepCount - 1
    case .help, .overview: return nil
    default: return stepCount
    }
  }
  private var position: String {
    guard let index = stepIndex else { return step == .help ? "帮助" : "全部步骤" }
    return "\(index) / \(stepCount)"
  }
  private func title(_ value: String) -> some View {
    Text(value).font(.system(size: 19, weight: .semibold)).padding(.top, 17).padding(.bottom, 12)
  }
  private func note(_ value: String) -> some View {
    Text(value).font(.system(size: 13)).lineSpacing(3).foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }
  private func waiting(_ label: String, ready: Bool = false) -> some View {
    HStack(spacing: 6) {
      Circle().fill(ready ? accent : Color.orange).frame(width: 7, height: 7)
      Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
    }
  }

  @ViewBuilder private var addApplication: some View {
    title("点「＋」，选 HuaYi")
    PermissionDemo(sample: sampleTime)
    DraggableApp().padding(.top, 13)
    Spacer()
    HStack {
      Button("找不到？") { instructions = .help }.buttonStyle(.link)
      Spacer()
      waiting("等待添加")
      Spacer()
      Button("全部步骤") { instructions = .overview }.buttonStyle(.link)
    }.font(.system(size: 12)).frame(height: 22)
  }
  private func permissionFooter(_ status: String) -> some View {
    HStack {
      Button("全部步骤") { instructions = .overview }.buttonStyle(.link)
      Spacer()
      waiting(checked ? "尚未授权" : status)
      Spacer()
      Button("重新检测") {
        checked = true
        refresh()
      }.buttonStyle(.link)
    }.font(.system(size: 12)).frame(height: 22)
  }

  @ViewBuilder private var permission: some View {
    title("开启全局划词翻译")
    if state.instructions.usesOverride {
      note("要在不同应用里选中文字、松手看译文，划译需要全局控制权限。").padding(.bottom, 10)
      PermissionDemo(sample: sampleTime, scene: .scope)
      Text("点左下角的 Override System Protections。")
        .font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        .padding(.top, 10)
      note("这会允许划译控制整台 Mac。「Choose Apps」只授权指定应用。").padding(.top, 5)
    } else {
      note("在列表里打开 HuaYi 旁边的开关。划译用这项权限读取你在其他应用中选中的文字。")
      Divider().padding(.vertical, 12)
      note("这项权限允许控制 Mac，随时可以在这里关闭。划译在本机翻译，所选文字不会上传。")
    }
    Spacer()
    permissionFooter("等待系统确认")
  }

  @ViewBuilder private var review: some View {
    title("为什么会提到照片和消息？")
    note("macOS 列出了全局权限允许的操作。划译不会扫描相册或聊天记录，也不记录按键。")
    Text("你选中的文字只在本机翻译，不会上传。")
      .font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
      .fixedSize(horizontal: false, vertical: true).padding(.top, 5).padding(.bottom, 10)
    PermissionDemo(sample: sampleTime, scene: .review)
    note("向下滚动，逐项阅读并点右侧的 OK。等左下角的 Allow 亮起，再点它继续。").padding(.top, 10)
    Spacer()
    permissionFooter("等待系统确认")
  }

  @ViewBuilder private var confirm: some View {
    title("等待 macOS 确认")
    HStack(spacing: 12) {
      Image(systemName: "touchid").font(.system(size: 36, weight: .medium))
        .foregroundStyle(accent)
      Text("如有系统验证提示，请使用 Touch ID 或登录密码。")
        .font(.system(size: 13, weight: .medium)).lineSpacing(2)
    }.padding(13).frame(maxWidth: .infinity, alignment: .leading)
      .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
    note("只在 macOS 的验证窗口输入密码。若系统要求重开，请重开 HuaYi，再从菜单栏打开助手。").padding(.top, 13)
    Divider().padding(.vertical, 11)
    note("已经回到应用列表？如果刚才取消了设置，或只选了部分应用，可以重新选择 HuaYi，开启全局划词。")
    Spacer()
    HStack {
      Button("返回权限列表", action: openSettings).buttonStyle(.link)
      Spacer()
      waiting(checked ? "尚未授权" : "自动检测中")
      Spacer()
      Button("重新检测") {
        checked = true
        refresh()
      }.buttonStyle(.link)
    }.font(.system(size: 12)).frame(height: 22)
  }

  private func row(_ index: Int, _ text: String) -> some View {
    HStack(alignment: .top, spacing: 9) {
      Text(String(index)).font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
        .frame(width: 18, height: 18).background(accent.opacity(0.12), in: Circle())
      Text(text).font(.system(size: 12)).lineSpacing(1).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var overview: some View {
    title("在系统设置里完成授权")
    VStack(alignment: .leading, spacing: 10) {
      row(1, "点「＋」选 HuaYi，或打开已有的开关。")
      if state.instructions.usesOverride {
        row(2, "全局划词需要整台 Mac 的控制权限。点左下角的 Override System Protections。")
        row(3, "macOS 列出权限范围。划译在本机翻译所选文字，不上传。向下滚动，逐项阅读并点 OK，再点 Allow。")
      } else {
        row(2, "打开 HuaYi 的控制权限，方便跨应用取词。划译在本机翻译所选文字，不上传。")
      }
      row(stepCount - 1, "只在系统窗口使用 Touch ID 或密码验证。系统如要求重开，请重开 HuaYi。")
      row(stepCount, "授权生效后，打开测试文本，选一句英文看译文。助手会自动显示结果。")
    }
    Spacer()
    HStack {
      Button("返回当前步骤") { instructions = .add }.buttonStyle(.link)
      Spacer()
      Button("找不到 HuaYi？") { instructions = .help }.buttonStyle(.link)
    }
  }

  @ViewBuilder private var troubleshooting: some View {
    title("找不到 HuaYi？")
    Text(state.instructions.pane).font(.system(size: 13, weight: .semibold))
      .foregroundStyle(accent).fixedSize(horizontal: false, vertical: true)
    note("在权限页点「＋」并选择「Choose App…」。按 ⇧⌘G，粘贴应用路径，再按回车。").padding(.top, 8)
    HStack {
      Button(copied ? "已复制路径" : "复制应用路径") {
        let board = NSPasteboard.general
        board.clearContents()
        copied = board.setString(Bundle.main.bundleURL.path, forType: .string)
      }.help(Bundle.main.bundleURL.path)
      Button("在访达显示") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
    }.padding(.top, 10)
    Divider().padding(.vertical, 12)
    Text("已添加，仍未授权？").font(.system(size: 13, weight: .semibold))
    note("更新后可能保留旧签名。核对应用后，可移除旧的划译授权，再添加当前 HuaYi。").padding(.top, 6)
    Spacer()
    HStack {
      Button("返回") { instructions = .add }.buttonStyle(.link)
      Spacer()
      Button("打开权限页", action: openSettings)
    }
  }

  private func result(_ heading: String, icon: String, message: String) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      title(heading)
      Image(systemName: icon).font(.system(size: 44, weight: .medium)).foregroundStyle(accent)
        .frame(maxWidth: .infinity, minHeight: 103)
        .background(accent.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
      note(message).padding(.top, 14)
    }
  }
  private var testHint: String {
    if let issue = state.lastIssue { return issue.rawValue + "。" }
    let action = state.triggers.drag ? "拖选一句英文，松开鼠标" : "双击一个英文单词"
    if state.lastGesture != nil { return "已收到划词动作。若迟迟没有译文，请在测试文本中重新划选。" }
    return "点「打开测试文本」，在文本编辑里" + action + "。也可以在其他应用里试。"
  }
  @ViewBuilder private var verification: some View {
    switch step {
    case .paused:
      result("划词已暂停", icon: "pause.circle", message: "恢复划词后，才能在其他应用里翻译。")
      Spacer()
      Button("恢复划词", action: resume).buttonStyle(.borderedProminent)
    case .disabled:
      result("仅手动翻译", icon: "switch.2", message: "两种自动取词方式都已关闭。打开其中一种，或用菜单里的「翻译当前选区」。")
      Spacer()
      Button("划译设置…", action: preferences).buttonStyle(.borderedProminent)
    case .unavailable:
      result("监听未启动", icon: "exclamationmark.triangle", message: "系统已授权。请刷新服务后再试。")
      Spacer()
      Button("刷新划词服务", action: refresh).buttonStyle(.borderedProminent)
    case .done:
      result("划词已生效", icon: "checkmark.circle", message: "已在其他应用读到选区并译出。关闭助手后，点菜单栏「划译」可以重新打开。")
      Spacer()
      HStack {
        waiting("已完成跨应用翻译", ready: true)
        Spacer()
        Button("完成", action: finish).buttonStyle(.borderedProminent)
      }
    default:
      title(state.lastIssue == nil ? "在其他应用里试划" : "这次没有译出")
      PermissionDemo(sample: sampleTime, scene: state.triggers.drag ? .select : .word)
      note(testHint).padding(.top, 10)
      Spacer()
      waiting("已授权，等待一次跨应用翻译", ready: true)
      HStack {
        Button("刷新划词服务", action: refresh).buttonStyle(.link)
        Spacer()
        Button("打开测试文本", action: test).buttonStyle(.borderedProminent)
      }.padding(.top, 13)
    }
  }
}
