// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices
import SwiftUI

@main
@MainActor
final class HuaYi: NSObject, NSApplicationDelegate {
  private let guide = GuideState(trusted: AXIsProcessTrusted(), defaults: .standard)
  private let service = SelectionService()
  private let wake = WakeRecovery()
  private let releaseWatch = ReleaseWatch()
  private let popup = Popup()
  private var localMonitor: Any?
  private var status: NSStatusItem!
  private var statusItem: NSMenuItem!
  private let windows = GuideWindows()
  private var selectionItem: NSMenuItem!
  private var toggleItem: NSMenuItem!
  private var feedback: Task<Void, Never>?
  private var start: NSPoint?
  private var dragged = false
  private var authTimer: Timer?

  static func main() {
    let app = NSApplication.shared
    let delegate = HuaYi()
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.appearance = nil
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    statusItem = menu.addItem(withTitle: "划译", action: nil, keyEquivalent: "")
    statusItem.isEnabled = false
    menu.addItem(.separator())
    @discardableResult func item(
      _ title: String, _ symbol: String, _ action: Selector,
      key: String = ""
    ) -> NSMenuItem {
      let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
      entry.target = self
      entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
      return entry
    }
    item("显示设置助手", "checkmark.shield", #selector(openAssistant))
    item("划译设置…", "gearshape", #selector(showSettings), key: ",")
    item("试译一句", "character.bubble", #selector(showTrial))
    menu.addItem(.separator())
    selectionItem = item("翻译当前选区", "text.cursor", #selector(translateSelection))
    toggleItem = item("暂停划词", "pause", #selector(toggle))
    item("刷新划词服务", "arrow.clockwise", #selector(refreshService))
    menu.addItem(.separator())
    item("退出划译", "power", #selector(quit), key: "q")
    status.menu = menu
    guide.triggersChanged = { [weak self] in self?.rebuildService() }
    guide.finishDemo = { [weak self] text, point in
      guard let self else { return }
      self.dismiss()
      self.guide.trial = .working
      self.service.current = Task { [weak self] in
        try? await Task.sleep(nanoseconds: 65_000_000)
        guard let self, !Task.isCancelled else { return }
        await self.translate(text, at: point ?? .zero, demo: true, showDemoPopup: point != nil)
      }
    }
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
      if let self, event.window === self.windows.settings { self.dismiss() }
      return event
    }
    rebuildService()
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(appChanged),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(willSleep(_:)), name: NSWorkspace.willSleepNotification, object: nil
    )
    for name in [
      NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
      NSWorkspace.sessionDidBecomeActiveNotification,
    ] {
      NSWorkspace.shared.notificationCenter.addObserver(
        self, selector: #selector(resumed(_:)), name: name, object: nil)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(hideOnClose),
      name: NSWindow.willCloseNotification, object: nil)
    authTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refreshTrust() }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(screensChanged(_:)),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    if guide.resumeSetupIfAuthorized() {
      openAssistant()
    } else {
      showSettings()
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if windows.raiseHelperIfVisible() { return false }
    showSettings()
    return false
  }
  @objc private func quit() { NSApp.terminate(nil) }
  @objc private func screensChanged(_ n: Notification) { windows.screenChanged() }
  @objc private func hideOnClose(_ n: Notification) {
    guard let window = n.object as? NSWindow else { return }
    if window === windows.settings { dismiss() }
    windows.windowClosed(window)
  }
  @objc private func toggle() {
    guide.paused.toggle()
    rebuildService()
  }
  @objc private func refreshService() {
    rebuildService(manual: true)
    if service.state == .needsAccess && windows.helper == nil { showSettings() }
  }
  @objc private func willSleep(_ notification: Notification) {
    wake.cancel()
    releaseWatch.cancel()
    start = nil
    dragged = false
    dismiss()
  }
  @objc private func resumed(_ notification: Notification) {
    wake.schedule { [weak self] in
      self?.guide.lastWake = Date()
      self?.windows.screenChanged()
      self?.rebuildService()
    }
  }
  private func openPrivacySettings() {
    refreshTrust()
    guard !guide.trusted else { return }
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    guard !AXIsProcessTrustedWithOptions(opts) else {
      refreshTrust()
      return
    }
    let workspace = NSWorkspace.shared
    let id = "com.apple.systempreferences"
    let openPane: @MainActor () -> Void = { [weak self] in
      guard let self, self.windows.helper != nil, !self.guide.trusted else { return }
      if !workspace.open(AccessInstructions.settingsURL),
        let fallback = URL(
          string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
      {
        workspace.open(fallback)
      }
      self.windows.followSettings()
    }
    if NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
      let url = workspace.urlForApplication(withBundleIdentifier: id)
    {
      // Send the pane link after the host is ready, including on a cold start.
      workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in
        Task { @MainActor in openPane() }
      }
    } else {
      openPane()
    }
  }
  @objc private func openAssistant() {
    dismiss()
    refreshTrust()
    if guide.translatedElsewhere {
      guide.translatedElsewhere = false
      guide.lastGesture = nil
      updateStatus(refreshed: false)
    }
    let root = SetupAssistant(
      state: guide,
      openSettings: { [weak self] in self?.openPrivacySettings() },
      refresh: { [weak self] in self?.refreshService() },
      test: { [weak self] in self?.openExample() },
      move: { [weak self] in self?.windows.moveHelper() },
      finish: { [weak self] in
        self?.guide.endSetup()
        self?.windows.closeHelper()
      },
      preferences: { [weak self] in self?.showSettings() },
      resume: { [weak self] in self?.toggle() })
    guide.markSetupPending()
    windows.showHelper(root: root, needsAccess: !guide.trusted)
    if !guide.trusted {
      // An existing sheet is already on the right page. Preserve its progress.
      if guide.setupPhase == .add {
        openPrivacySettings()
      } else {
        NSRunningApplication.runningApplications(
          withBundleIdentifier: "com.apple.systempreferences"
        )
        .first?.activate(options: [])
        windows.followSettings()
      }
    }
  }
  private func openExample() {
    guard service.state == .listening else {
      refreshService()
      return
    }
    do {
      windows.followExample()
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("HuaYi-" + UUID().uuidString, isDirectory: true)
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
      let file = folder.appendingPathComponent("划译测试.txt")
      try "The library opens at nine every morning.\n\n明天见。\n"
        .write(to: file, atomically: true, encoding: .utf8)
      if let textEdit = NSWorkspace.shared.urlForApplication(
        withBundleIdentifier: "com.apple.TextEdit")
      {
        NSWorkspace.shared.open(
          [file], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration()
        ) { _, error in
          if error != nil {
            Task { @MainActor in NSWorkspace.shared.open(file) }
          }
        }
      } else {
        NSWorkspace.shared.open(file)
      }
    } catch {
      NSAlert(error: error).runModal()
    }
  }
  @objc private func showSettings() { present(.preferences) }
  @objc private func showTrial() { present(.trial) }
  private func present(_ page: GuideState.Page) {
    dismiss()
    refreshTrust()
    guide.endSetup()
    guide.page = page
    let root = Guide(
      state: guide,
      request: { [weak self] in self?.openAssistant() },
      showPage: { [weak self] page in self?.present(page) },
      resume: { [weak self] in self?.toggle() })
    windows.showSettings(root: root, page: page)
  }
  @objc private func appChanged() {
    dismiss()
    if !refreshTrust() { service.prepareCurrent() }
  }
  @discardableResult private func refreshTrust() -> Bool {
    guard AXIsProcessTrusted() != guide.trusted else { return false }
    rebuildService()
    return true
  }
  private func rebuildService(manual: Bool = false) {
    wake.cancel()
    releaseWatch.cancel()
    feedback?.cancel()
    start = nil
    dragged = false
    let previouslyTrusted = guide.trusted
    guide.updateAccess(AXIsProcessTrusted())
    if previouslyTrusted && !guide.trusted && windows.helper != nil {
      guide.markSetupPending()
      windows.followSettings()
    }
    guide.translatedElsewhere = false
    guide.lastGesture = nil
    guide.recordIssue(nil)
    service.refresh(
      trusted: guide.trusted, paused: guide.paused, automatic: guide.triggers.automatic
    ) { [weak self] in
      self?.receive($0)
    }
    clearPresentation()
    guide.listenerUnavailable = service.state == .unavailable
    service.prepareCurrent(refresh: true)
    toggleItem.title = guide.paused ? "恢复划词" : "暂停划词"
    toggleItem.image = NSImage(
      systemSymbolName: guide.paused ? "play" : "pause", accessibilityDescription: nil)
    selectionItem.isHidden = service.state != .listening && service.state != .manual
    updateStatus(refreshed: manual)
    if manual {
      feedback = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(2)) } catch { return }
        self?.updateStatus(refreshed: false)
      }
    }
  }

  private func updateStatus(refreshed: Bool) {
    let message: String
    let label: String
    switch service.state {
    case .paused:
      message = refreshed ? "已刷新，仍处于暂停状态" : "划词已暂停"
      label = refreshed ? "仍暂停" : "划译 Ⅱ"
    case .needsAccess:
      message = "未授权，请点「显示设置助手」"
      label = refreshed ? "需授权" : "划译 !"
    case .unavailable:
      message = "监听未启动，请刷新划词服务"
      label = refreshed ? "未启动" : "划译 !"
    case .manual:
      message = guide.lastIssue?.rawValue ?? "仅手动翻译"
      label = "划译"
    case .listening:
      if refreshed {
        message = "已刷新，请重新划词"
      } else if let last = guide.lastGesture {
        let result = guide.lastIssue?.rawValue ?? (guide.translatedElsewhere ? "已译出" : "收到划词动作")
        message = last.formatted(date: .omitted, time: .standard) + "  " + result
      } else {
        message = "监听已启动，等待划词"
      }
      label = refreshed ? "划译 ✓" : "划译"
    }
    statusItem.title = "划译  ·  " + message
    status.button?.title = label
    status.button?.toolTip = statusItem.title
  }
  private func receive(_ event: NSEvent) {
    guard !guide.paused, guide.trusted else { return }
    let position =
      event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    switch event.type {
    case .leftMouseDown:
      // A live gesture wins over a pending wake refresh.
      wake.cancel()
      releaseWatch.cancel()
      dismiss()
      start = position
      dragged = false
    case .leftMouseDragged:
      if guide.triggers.drag && !dragged {
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        if start == nil { start = position }
        dragged = true
        releaseWatch.start { [weak self] in
          guard let self else { return }
          guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
            self.start = nil
            self.dragged = false
            return
          }
          self.finishGesture(at: NSEvent.mouseLocation, clickCount: 1)
        }
      }
    case .leftMouseUp:
      finishGesture(at: position, clickCount: event.clickCount)
    case .scrollWheel, .otherMouseDown, .rightMouseDown:
      releaseWatch.cancel()
      start = nil
      dragged = false
      dismiss()
    default: break
    }
  }
  private func finishGesture(at end: NSPoint, clickCount: Int) {
    releaseWatch.cancel()
    defer {
      start = nil
      dragged = false
    }
    guard let origin = start,
      guide.triggers.accepts(
        distance: hypot(end.x - origin.x, end.y - origin.y), dragged: dragged,
        clickCount: clickCount)
    else { return }
    var anchors = [origin, end]
    if abs(end.y - origin.y) < 20 && abs(end.x - origin.x) > 8 {
      anchors.insert(NSPoint(x: (origin.x + end.x) / 2, y: (origin.y + end.y) / 2), at: 0)
    }
    readSelection(at: end, anchors: anchors)
  }

  @objc private func translateSelection() {
    readSelection(at: NSEvent.mouseLocation, anchors: [])
  }

  private func readSelection(at end: NSPoint, anchors: [NSPoint]) {
    guard service.state == .listening || (service.state == .manual && anchors.isEmpty),
      let app = NSWorkspace.shared.frontmostApplication,
      app.processIdentifier != ProcessInfo.processInfo.processIdentifier
    else { return }
    let pid = app.processIdentifier
    let bundle = app.bundleIdentifier ?? ""
    let points = anchors.map(SelectionReader.screenPoint)
    dismiss()
    guide.beginSelection()
    updateStatus(refreshed: false)
    service.current = Task { [weak self, reader = service.reader] in
      let text = await SelectionService.selection(
        while: { pid == NSWorkspace.shared.frontmostApplication?.processIdentifier },
        unavailable: { result in
          guard let self, !self.refreshTrust() else { return }
          self.guide.recordIssue(result == .blocked ? .blocked : .empty)
          self.updateStatus(refreshed: false)
          if anchors.isEmpty {
            self.popup.show(
              title: "翻译当前选区", text: self.guide.lastIssue?.rawValue ?? "没有选中文字",
              at: end, failed: true, close: { [weak self] in self?.dismiss() })
          }
        },
        beforeRetry: { await reader.prepare(pid, bundle: bundle, refresh: true) },
        read: { await reader.read(pid, at: points) })
      guard let text, !Task.isCancelled else { return }
      await self?.translate(text, at: end)
    }
  }
  private func dismiss() {
    service.cancelTranslation()
    clearPresentation()
  }
  private func clearPresentation() {
    guide.resetPendingTrial()
    popup.hide()
  }
  private func translate(
    _ text: String, at point: NSPoint, demo: Bool = false, showDemoPopup: Bool = false
  ) async {
    let pair = LanguagePair(text)
    let close = { [weak self] in self?.dismiss() ?? () }
    let busy = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 190_000_000)
      guard !Task.isCancelled, !demo else { return }
      self?.popup.show(title: pair.title, text: "", at: point, loading: true, close: close)
    }
    service.progress = busy
    defer { busy.cancel() }
    do {
      let result = try await service.translator.translate(text, using: pair)
      guard !Task.isCancelled else { return }
      guard !result.isEmpty else { throw LocalFailure.empty }
      if demo {
        guide.trial = .translated(result)
        if showDemoPopup { popup.show(title: pair.title, text: result, at: point, close: close) }
        return
      }
      guide.recordIssue(nil)
      guide.endSetup()
      guide.translatedElsewhere = true
      updateStatus(refreshed: false)
      popup.show(title: pair.title, text: result, at: point, close: close)
    } catch {
      guard !Task.isCancelled else { return }
      let message = (error as? LocalFailure)?.explanation ?? "本机翻译未完成，请重新选择文字。"
      if demo {
        guide.trial = .failed(message)
        return
      }
      guide.recordIssue(.translation)
      updateStatus(refreshed: false)
      popup.show(title: pair.title, text: message, at: point, failed: true, close: close)
    }
  }
}
