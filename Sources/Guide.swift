// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import SwiftUI

struct AccessInstructions {
  let pane: String
  let add: String
  let confirm: String

  init(version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
    if (version.majorVersion, version.minorVersion) >= (27, 3) {
      pane = "System & App Protection Override"
      add = "点「＋」，在最近请求中选择「划译」。"
      confirm = "如需全局划词，先阅读完整控制权限的说明，确认后按系统提示验证。"
    } else if version.majorVersion >= 27 {
      pane = "Device Control and Data Access"
      add = "在应用列表中添加或找到「划译」。"
      confirm = "查看系统说明，按提示确认允许访问。"
    } else {
      pane = "辅助功能（Accessibility）"
      add = "找到「划译」。若未列出，点「＋」添加应用。"
      confirm = "打开「划译」旁边的开关，按系统提示验证。"
    }
  }
}

@MainActor final class GuideState: ObservableObject {
  enum Trial: Equatable {
    case idle, working
    case translated(String)
    case failed(String)
  }
  enum Page { case trial, access }

  @Published var trusted: Bool
  @Published var paused = false
  @Published var trial: Trial = .idle
  @Published var page: Page = .trial
  @Published var translatedElsewhere = false
  var finishDemo: ((String, NSPoint) -> Void)?
  let instructions: AccessInstructions

  init(trusted: Bool, instructions: AccessInstructions = .init()) {
    self.trusted = trusted
    self.instructions = instructions
  }
  func updateAccess(_ granted: Bool) {
    if !granted { translatedElsewhere = false }
    trusted = granted
  }
  func resetPendingTrial() {
    if trial == .working { trial = .idle }
  }
}

private final class DemoField: NSTextView {
  weak var model: GuideState?
  override func mouseDown(with event: NSEvent) {
    super.mouseDown(with: event)
    finish()
  }
  override func mouseUp(with event: NSEvent) {
    super.mouseUp(with: event)
    finish()
  }
  private func finish() {
    guard let model, !model.paused else { return }
    let range = selectedRange()
    guard range.length > 0, NSMaxRange(range) <= (string as NSString).length,
      let selected = SelectionReader.clean((string as NSString).substring(with: range))
    else { return }
    model.finishDemo?(selected, NSEvent.mouseLocation)
  }
}

private struct SampleText: NSViewRepresentable {
  let state: GuideState
  func makeNSView(context: Context) -> NSTextView {
    let box = DemoField(frame: NSRect(x: 0, y: 0, width: 400, height: 38))
    box.model = state
    box.string = "The meeting starts at nine."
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

struct Guide: View {
  @ObservedObject var state: GuideState
  var request: () -> Void
  var closeWindow: () -> Void
  var resume: () -> Void
  @Environment(\.colorScheme) private var scheme

  private var accent: Color {
    scheme == .dark
      ? Color(red: 0.34, green: 0.86, blue: 0.79) : Color(red: 0.0, green: 0.38, blue: 0.37)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 10) {
        ZStack {
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(
              LinearGradient(
                colors: [
                  Color(red: 0.04, green: 0.67, blue: 0.61),
                  Color(red: 0.06, green: 0.34, blue: 0.73),
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
          Image(systemName: "character.bubble.fill").font(.system(size: 20)).foregroundStyle(.white)
        }.frame(width: 38, height: 38)
        Text("划译").font(.system(size: 19, weight: .semibold))
        Spacer()
        Label("本机翻译", systemImage: "lock.fill")
          .font(.system(size: 12, weight: .medium)).foregroundStyle(accent)
      }.padding(.bottom, 24)
      if state.paused {
        pausedPage
      } else if state.page == .trial {
        trialPage
      } else if !state.trusted {
        accessPage
      } else {
        readyPage
      }
      Spacer(minLength: 10)
      Divider().padding(.bottom, 16)
      HStack(spacing: 12) { controls }.controlSize(.large)
    }
    .padding(.horizontal, 32).padding(.top, 34).padding(.bottom, 22)
    .frame(width: 536, height: 492, alignment: .topLeading)
    .background(Color(nsColor: .windowBackgroundColor))
  }

  private func heading(_ title: String, _ subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.system(size: 25, weight: .semibold))
      Text(subtitle).font(.system(size: 14)).foregroundStyle(.secondary).lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
    }.padding(.bottom, 19)
  }
  @ViewBuilder private var trialPage: some View {
    heading("选中文字，松手看译文", "试着拖选下面这句话，或双击一个单词。这里无需授权。")
    VStack(alignment: .leading, spacing: 6) {
      Text("英语").font(.system(size: 12, weight: .medium)).foregroundStyle(accent)
      SampleText(state: state).frame(height: 36)
      Divider().padding(.vertical, 5)
      HStack(spacing: 6) {
        Text("简体中文").font(.system(size: 12, weight: .medium))
        if case .translated = state.trial {
          Image(systemName: "checkmark.circle.fill").font(.system(size: 12))
            .accessibilityLabel("试译成功")
        }
      }.foregroundStyle(accent)
      Group {
        switch state.trial {
        case .idle:
          Text("译文会显示在这里").foregroundStyle(.secondary)
        case .working:
          HStack {
            ProgressView().controlSize(.small)
            Text("正在本机翻译…")
          }
        case .translated(let output):
          Text(output).fontWeight(.medium)
        case .failed(let explanation):
          Text(explanation).font(.system(size: 13)).lineLimit(3).fixedSize(
            horizontal: false, vertical: true)
        }
      }.font(.system(size: 18)).frame(maxWidth: .infinity, minHeight: 31, alignment: .leading)
    }
    .padding(.horizontal, 19).padding(.vertical, 16)
    .background(
      accent.opacity(scheme == .dark ? 0.08 : 0.055), in: RoundedRectangle(cornerRadius: 15)
    )
    .overlay(RoundedRectangle(cornerRadius: 15).stroke(accent.opacity(0.22), lineWidth: 1))
    Text("外语自动译成简体中文，中文自动译成英文。")
      .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 15)
  }

  private func step(_ number: Int, _ text: String) -> some View {
    HStack(alignment: .firstTextBaseline, spacing: 11) {
      Text(String(number)).font(.system(size: 12, weight: .semibold, design: .rounded))
        .foregroundStyle(accent)
        .frame(width: 23, height: 23).background(accent.opacity(0.12), in: Circle())
      Text(text).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder private var accessPage: some View {
    heading("在其他应用里划词", "macOS 的全局权限允许访问数据并控制整台 Mac。划译用它读取选区，不记录按键或翻译历史。你可以跳过这一步。")
    VStack(alignment: .leading, spacing: 12) {
      step(1, "在「系统设置 → 隐私与安全性」中打开\n" + state.instructions.pane + "。")
      step(2, state.instructions.add)
      step(3, state.instructions.confirm)
    }
    Text("可在同一位置撤销权限。系统若要求重启应用，请重新打开划译。")
      .font(.system(size: 12)).foregroundStyle(.secondary).padding(.top, 16)
      .fixedSize(horizontal: false, vertical: true)
  }

  @ViewBuilder private var readyPage: some View {
    heading(
      state.translatedElsewhere ? "跨应用翻译已生效" : "去其他应用试一次",
      state.translatedElsewhere ? "你已经在其他应用中完成了一次翻译。" : "系统已授权。切到浏览器或文稿里，选一段能复制的正文。")
    VStack(alignment: .leading, spacing: 16) {
      step(1, "拖选一句话，或双击单词。松手后，译文会在鼠标旁出现。")
      step(2, "点一下其他位置，或滚动原页面，就能收起译文。")
      step(3, "关闭这个窗口后，在菜单栏点「划译」可暂停、试译或退出。")
    }
    Text("图片、密码框及部分没有提供选区的界面无法取词。")
      .font(.system(size: 13)).foregroundStyle(.secondary).padding(.top, 22)
  }

  @ViewBuilder private var pausedPage: some View {
    heading("划词已暂停", "恢复后，你可以继续在这里试译。")
    Text("暂停期间，划译停止监听跨应用的鼠标动作。").font(.system(size: 14))
  }

  @ViewBuilder private var controls: some View {
    if state.paused {
      Spacer()
      Button("恢复划词", action: resume).buttonStyle(.borderedProminent)
    } else if state.page == .trial {
      Button("留在菜单栏", action: closeWindow).buttonStyle(.plain)
      Spacer()
      Button(state.trusted ? "查看使用方法" : "设置跨应用划词") { state.page = .access }
        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
    } else {
      Button("返回试译") { state.page = .trial }.buttonStyle(.plain)
      Spacer()
      if state.trusted {
        Button("完成", action: closeWindow).buttonStyle(.borderedProminent)
      } else {
        Button("稍后再说", action: closeWindow).buttonStyle(.plain)
        Button("打开系统设置…", action: request).buttonStyle(.borderedProminent)
      }
    }
  }
}
