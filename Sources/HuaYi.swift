// SPDX-License-Identifier: GPL-3.0-only

import AppKit
import ApplicationServices
import SwiftUI

@main
@MainActor
final class HuaYi: NSObject, NSApplicationDelegate {
  private let guide = GuideState(trusted: AXIsProcessTrusted())
  private let translator = OfflineTranslator()
  private let popup = Popup()
  private let reader = DispatchQueue(label: "local.huayi.selection.read", qos: .userInitiated)
  private var globalMonitor: Any?
  private var localMonitor: Any?
  private var status: NSStatusItem!
  private var guideWindow: NSWindow?
  private var toggleItem: NSMenuItem!
  private var current: Task<Void, Never>?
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
    status.button?.title = "划译"
    status.button?.toolTip = "划译 · 设备端翻译"
    let menu = NSMenu()
    let title = menu.addItem(withTitle: "划译  ·  本机翻译", action: nil, keyEquivalent: "")
    title.isEnabled = false
    menu.addItem(.separator())
    toggleItem = menu.addItem(withTitle: "暂停划词", action: #selector(toggle), keyEquivalent: "")
    toggleItem.target = self
    menu.addItem(withTitle: "试译与权限…", action: #selector(showGuide), keyEquivalent: "").target = self
    menu.addItem(.separator())
    menu.addItem(withTitle: "退出划译", action: #selector(quit), keyEquivalent: "q").target = self
    status.menu = menu
    guide.finishDemo = { [weak self] text, point in
      guard let self, !self.guide.paused else { return }
      self.dismiss()
      self.guide.trial = .working
      self.current = Task { [weak self] in
        try? await Task.sleep(nanoseconds: 65_000_000)
        guard let self, !Task.isCancelled else { return }
        await self.translate(text, at: point, demo: true)
      }
    }
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
      if let self, event.window === self.guideWindow { self.dismiss() }
      return event
    }
    updateMouseMonitor()
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(appChanged),
      name: NSWorkspace.didActivateApplicationNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(hideOnClose),
      name: NSWindow.willCloseNotification, object: nil)
    authTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: true) { [weak self] _ in
      Task { @MainActor in self?.refreshTrust() }
    }
    if !guide.trusted || !UserDefaults.standard.bool(forKey: "hasShownGuide") {
      showGuide()
      UserDefaults.standard.set(true, forKey: "hasShownGuide")
    } else {
      prepareCurrent()
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showGuide()
    return false
  }
  @objc private func quit() { NSApp.terminate(nil) }
  @objc private func hideOnClose(_ n: Notification) {
    if n.object as? NSWindow === guideWindow { dismiss() }
  }
  @objc private func toggle() {
    dismiss()
    guide.paused.toggle()
    updateMouseMonitor()
    start = nil
    toggleItem.title = guide.paused ? "恢复划词" : "暂停划词"
    status.button?.title = guide.paused ? "划译 Ⅱ" : "划译"
    if !guide.paused { prepareCurrent() }
  }
  private func requestTrust() {
    let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
    if !AXIsProcessTrustedWithOptions(opts),
      let url = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
    {
      NSWorkspace.shared.open(url)
    }
  }
  @objc private func showGuide() {
    dismiss()
    refreshTrust()
    guide.page = .trial
    if guideWindow == nil {
      let root = Guide(
        state: guide, request: { [weak self] in self?.requestTrust() },
        closeWindow: { [weak self] in self?.guideWindow?.close() },
        resume: { [weak self] in self?.toggle() })
      let panel = NSWindow(contentViewController: NSHostingController(rootView: root))
      panel.title = "划译"
      panel.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
      panel.titlebarAppearsTransparent = true
      panel.titleVisibility = .hidden
      panel.isReleasedWhenClosed = false
      panel.center()
      guideWindow = panel
    }
    guideWindow?.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  @objc private func appChanged() {
    dismiss()
    refreshTrust()
    prepareCurrent()
  }
  private func refreshTrust() {
    let trusted = AXIsProcessTrusted()
    if trusted != guide.trusted {
      guide.updateAccess(trusted)
      updateMouseMonitor()
      if trusted { prepareCurrent() } else { dismiss() }
    }
  }
  private func prepareCurrent() {
    guard guide.trusted, !guide.paused, let app = NSWorkspace.shared.frontmostApplication else {
      return
    }
    let pid = app.processIdentifier
    let id = app.bundleIdentifier ?? ""
    reader.async { SelectionReader.prepare(pid, bundle: id) }
  }
  // Do not keep a global event monitor running while paused or before consent.
  private func updateMouseMonitor() {
    if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
    globalMonitor = nil
    start = nil
    guard guide.trusted, !guide.paused else { return }
    let types: NSEvent.EventTypeMask = [
      .leftMouseDown, .leftMouseUp, .leftMouseDragged,
      .rightMouseDown, .otherMouseDown, .scrollWheel,
    ]
    globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: types) { [weak self] event in
      self?.receive(event)
    }
  }
  private func receive(_ event: NSEvent) {
    guard !guide.paused, guide.trusted else { return }
    let position =
      event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
    switch event.type {
    case .leftMouseDown:
      dismiss()
      start = position
      dragged = false
    case .leftMouseDragged:
      if start != nil { dragged = true }
    case .leftMouseUp:
      guard let origin = start else { return }
      start = nil
      let end = position
      guard (dragged && hypot(end.x - origin.x, end.y - origin.y) >= 2) || event.clickCount >= 2
      else { return }
      guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
      dismiss()
      current = Task { [weak self] in
        try? await Task.sleep(nanoseconds: 85_000_000)
        guard let self, !Task.isCancelled,
          pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
        else { return }
        let points = [end, origin].map(SelectionReader.screenPoint)
        let selected: String? = await withCheckedContinuation { cont in
          self.reader.async { cont.resume(returning: SelectionReader.read(pid, at: points)) }
        }
        guard !Task.isCancelled, let text = selected,
          pid == NSWorkspace.shared.frontmostApplication?.processIdentifier
        else { return }
        await self.translate(text, at: end)
      }
    case .scrollWheel, .otherMouseDown, .rightMouseDown:
      start = nil
      dismiss()
    default: break
    }
  }
  private func dismiss() {
    current?.cancel()
    current = nil
    guide.resetPendingTrial()
    popup.hide()
  }
  private func translate(_ text: String, at point: NSPoint, demo: Bool = false) async {
    let pair = LanguagePair(text)
    let close = { [weak self] in self?.dismiss() ?? () }
    let busy = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 190_000_000)
      guard !Task.isCancelled, !demo else { return }
      self?.popup.show(title: pair.title, text: "", at: point, loading: true, close: close)
    }
    defer { busy.cancel() }
    do {
      let result = try await translator.translate(text, using: pair)
      guard !Task.isCancelled else { return }
      guard !result.isEmpty else { throw LocalFailure.empty }
      if demo {
        guide.trial = .translated(result)
        return
      } else if !guide.translatedElsewhere {
        guide.translatedElsewhere = true
      }
      popup.show(title: pair.title, text: result, at: point, close: close)
    } catch {
      guard !Task.isCancelled else { return }
      let message = (error as? LocalFailure)?.explanation ?? "本机翻译未完成，请重新选择文字。"
      if demo {
        guide.trial = .failed(message)
        return
      }
      popup.show(title: pair.title, text: message, at: point, failed: true, close: close)
    }
  }
}
