// SPDX-License-Identifier: GPL-3.0-only

import AppKit

@main struct Checks {
  @MainActor static func main() async throws {
    checkPlacement()
    checkSetupFlow()
    checkSettings()
    if CommandLine.arguments.contains("--windows") {
      do { try checkWindows() } catch {
        print("Window visibility test failed", error)
        exit(1)
      }
    }
    await checkRefresh()
    await checkRecovery()
    await checkSelection()
    let tests = [
      ("The meeting starts at nine.", "en"), ("meeting", "en"), ("你好，今天天气很好。", "zh"),
      ("この文章を翻訳してください。", "ja"), ("Bonjour, je voudrais prendre un café.", "fr"), ("안녕하세요", "ko"),
    ]
    let live = CommandLine.arguments.contains("--translate")
    let engine = OfflineTranslator()
    for (text, code) in tests {
      let pair = LanguagePair(text)
      precondition(pair.source.hasPrefix(code), "Unexpected language for " + text)
      precondition(pair.target == (code == "zh" ? "en" : "zh-Hans"))
      if live && ["zh", "en", "ja"].contains(code) {
        let output = try await engine.translate(text, using: pair)
        precondition(!output.isEmpty)
        print(pair.title, output)
      }
    }
    let big = String(repeating: "一个句子。", count: 620)
    let pieces = OfflineTranslator.segments(big)
    precondition(
      pieces.count > 1 && pieces.joined() == big && pieces.allSatisfy { $0.count <= 1000 })
    precondition(SelectionReader.clean("  1024 / --- ") == nil)
    precondition(SelectionReader.clean("  你好  ") == "你好")
    precondition(SelectionReader.clean(nil) == nil)
    let guide = GuideState(trusted: false)
    precondition(guide.page == .preferences && !guide.trusted)
    guide.trial = .working
    guide.resetPendingTrial()
    precondition(guide.trial == .idle)
    guide.trial = .translated("你好")
    guide.resetPendingTrial()
    precondition(guide.trial == .translated("你好"))
    guide.page = .preferences
    guide.updateAccess(true)
    precondition(guide.trusted && !guide.translatedElsewhere)
    guide.translatedElsewhere = true
    guide.beginSelection()
    precondition(guide.lastGesture != nil && !guide.translatedElsewhere)
    guide.recordIssue(.empty)
    precondition(guide.lastIssue == .empty)
    guide.beginSelection()
    precondition(guide.lastIssue == nil)
    guide.recordIssue(.blocked)
    guide.updateAccess(false)
    precondition(!guide.trusted && !guide.translatedElsewhere && guide.lastIssue == nil)
    for (major, minor, name) in [
      (26, 4, "Accessibility"), (27, 2, "Device Control"),
      (27, 3, "System & App Protection Override"),
    ] {
      let os = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
      let instructions = AccessInstructions(version: os)
      precondition(instructions.pane.contains(name))
      precondition(instructions.usesOverride == (major == 27 && minor >= 3))
    }
    print("PASS")
  }

  @MainActor private static func checkSetupFlow() {
    // Measured on the same Mac. The long sheet shifts down by 135 points.
    let host = CGRect(x: 808, y: 143, width: 740, height: 625)
    let sheet = CGRect(x: 908, y: 286, width: 540, height: 338)
    let tall = CGRect(x: 908, y: 195, width: 540, height: 791)
    let small = CGRect(x: 824, y: 159, width: 66, height: 20)
    let list = SetupObservation(frontToBack: [small, host])
    let choose = SetupObservation(frontToBack: [sheet, small, host])
    let review = SetupObservation(frontToBack: [tall, small, host])
    let hidden = SetupObservation(frontToBack: [])
    precondition(list.panel == nil && list.anchor == host)
    precondition(choose.panel == .scope && choose.anchor == sheet)
    precondition(review.panel == .review && review.anchor == tall)
    precondition(SetupObservation(frontToBack: [sheet]).panel == nil)
    precondition(
      SetupObservation(frontToBack: [sheet.offsetBy(dx: 60, dy: 45), host]).panel == nil)
    precondition(SetupObservation(frontToBack: [tall.offsetBy(dx: 0, dy: 700), host]).panel == nil)
    let display = [tall, small, host].map { SetupObservation.appKitFrame($0, primaryTop: 1117) }
    precondition(SetupObservation(frontToBack: display).panel == .review)
    precondition(
      SetupObservation(frontToBack: display.map { $0.offsetBy(dx: -2240, dy: 310) }).panel
        == .review)
    let version = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
    let model = GuideState(trusted: false, instructions: .init(version: version))
    var tracker = SheetTracker()
    func feed(_ sample: SetupObservation, _ t: Double, _ front: String? = nil) -> SetupStep {
      model.setupPhase = tracker.update(sample, now: t, frontmost: front)
      return model.assistantStep(instructions: .add)
    }
    precondition(feed(list, 0) == .add)
    precondition(feed(choose, 0.3) == .scope)
    precondition(feed(list, 0.6) == .scope)
    precondition(feed(review, 0.9) == .review)
    precondition(feed(hidden, 1.1) == .review && feed(hidden, 20) == .review)
    precondition(feed(list, 21) == .review && feed(review, 21.3) == .review)
    precondition(feed(review, 22, "com.apple.LocalAuthentication.UIAgent") == .confirm)
    precondition(feed(review, 23) == .review)
    precondition(feed(list, 24) == .review && feed(list, 24.7) == .confirm)
    precondition(!model.trusted && !model.translatedElsewhere)
    precondition(feed(choose, 25) == .scope)
    precondition(feed(list, 26) == .scope && feed(list, 27.6) == .add)
    tracker = SheetTracker()
    precondition(feed(review, 28) == .review)
    precondition(feed(list, 29, "com.apple.SecurityAgent") == .confirm)
    precondition(feed(list, 30) == .confirm && !model.trusted)
    model.updateAccess(true)
    precondition(feed(review, 31) == .test)
    model.trial = .translated("sample")
    precondition(feed(list, 32) == .test)
    model.beginSelection()
    model.recordIssue(.empty)
    precondition(feed(list, 33) == .test)
    model.translatedElsewhere = true
    precondition(feed(list, 34) == .done)
    model.updateAccess(false)
    precondition(model.assistantStep(instructions: .add) == .add)
    let old = GuideState(
      trusted: false,
      instructions: .init(version: .init(majorVersion: 26, minorVersion: 4, patchVersion: 0)))
    old.setupPhase = .review
    precondition(old.assistantStep(instructions: .add) == .scope)
    print(
      "PASS: measured short/tall sheets, return, cancel, retry, auth and verification state replay")
  }

  @MainActor private static func checkSettings() {
    let name = "local.huayi.test." + UUID().uuidString
    let store = UserDefaults(suiteName: name)!
    defer { store.removePersistentDomain(forName: name) }
    let g = GuideState(trusted: false, defaults: store)
    let now = Date()
    g.markSetupPending(at: now)
    let relaunched = GuideState(trusted: true, defaults: store)
    precondition(relaunched.resumeSetupIfAuthorized(at: now.addingTimeInterval(25)))
    precondition(!relaunched.resumeSetupIfAuthorized(at: now.addingTimeInterval(26)))
    g.markSetupPending(at: now)
    precondition(!g.resumeSetupIfAuthorized(at: now.addingTimeInterval(30)))
    g.markSetupPending(at: now)
    precondition(!relaunched.resumeSetupIfAuthorized(at: now.addingTimeInterval(2000)))
    g.markSetupPending(at: now)
    g.endSetup()
    precondition(!relaunched.resumeSetupIfAuthorized(at: now.addingTimeInterval(60)))
    print("PASS: one-time setup resume, missing trust, close and expiry")
    var changes = 0
    g.triggersChanged = { changes += 1 }
    precondition(g.triggers.drag && g.triggers.doubleClick)
    precondition(!g.triggers.accepts(distance: 1, dragged: true, clickCount: 1))
    precondition(g.triggers.accepts(distance: 12, dragged: true, clickCount: 1))
    g.triggers.drag = false
    precondition(!g.triggers.accepts(distance: 12, dragged: true, clickCount: 1))
    precondition(g.triggers.accepts(distance: 0, dragged: false, clickCount: 2))
    let saved = GuideState(trusted: false, defaults: store)
    precondition(saved.triggers == g.triggers && changes == 1)
    precondition(g.assistantStep(instructions: .add) == .add)
    precondition(g.assistantStep(instructions: .overview) == .overview)
    g.updateAccess(true)
    precondition(g.assistantStep(instructions: .help) == .test)
    g.trial = .translated("sample")
    precondition(g.assistantStep(instructions: .add) == .test)
    g.translatedElsewhere = true
    precondition(g.assistantStep(instructions: .add) == .done)
    g.triggers.doubleClick = false
    precondition(!g.triggers.automatic && g.assistantStep(instructions: .add) == .disabled)
    g.triggers.drag = true
    precondition(!g.triggers.accepts(distance: 0, dragged: false, clickCount: 2))
    g.paused = true
    precondition(g.assistantStep(instructions: .add) == .paused)
    g.updateAccess(false)
    precondition(g.assistantStep(instructions: .add) == .add)
    let before = DemoFrame(elapsed: 0)
    let plus = DemoFrame(elapsed: 1.08)
    let row = DemoFrame(elapsed: 3.05)
    precondition(before.menu == 0 && plus.cursor == CGPoint(x: 33, y: 104))
    precondition(plus.press < 1 && row.menu == 1 && row.highlighted && row.cursor.x == 121)
    precondition(DemoFrame(elapsed: 4.5).cursor == before.cursor)
    let writer = ApplicationDragSource.item(for: URL(fileURLWithPath: "/Applications/HuaYi.app"))
    let data = writer.pasteboardPropertyList(forType: .fileURL) as? String
    precondition(data?.hasPrefix("file:///Applications/HuaYi.app") == true)
    print("PASS: saved triggers, assistant state, animation phases, drag file URL")
  }

  @MainActor private static func checkPlacement() {
    let main = CGRect(x: 0, y: 24, width: 1512, height: 920)
    let external = CGRect(x: -1680, y: -200, width: 1680, height: 1050)
    let target = CGRect(x: 240, y: 190, width: 780, height: 660)
    let size = SetupAssistant.size
    let right = WindowPlacement.frame(size: size, in: main, beside: target)
    precondition(right.minX == target.maxX + 12 && main.contains(right))
    let edge = target.offsetBy(dx: 450, dy: 75)
    let left = WindowPlacement.frame(size: size, in: main, beside: edge)
    precondition(left.maxX == edge.minX - 12 && main.contains(left))
    let other = SetupObservation.appKitFrame(
      CGRect(x: -1500, y: 300, width: 820, height: 650), primaryTop: 982)
    precondition(other.minY == 32 && other.minX == -1500)
    precondition(
      WindowPlacement.display(for: other, pointer: .zero, screens: [main, external]) == 1)
    precondition(WindowPlacement.display(for: other, pointer: .zero, screens: [main]) == 0)
    precondition(
      WindowPlacement.display(for: nil, pointer: CGPoint(x: -70, y: 70), screens: [main, external])
        == 1)
    for area in [main, external, CGRect(x: 0, y: 0, width: 960, height: 540)] {
      for t in [
        other, edge, target, area, CGRect(x: area.minX, y: area.midY, width: 100, height: 1200),
      ] {
        for side in [WindowPlacement.Side.left, .right, nil] {
          let result = WindowPlacement.frame(size: size, in: area, beside: t, preferred: side)
          precondition(area.contains(result) && result.size == size)
        }
      }
    }
    print(
      "PASS: left/right placement, overlapping screens, disconnected display and small desktops")
  }

  @MainActor private static func checkWindows() throws {
    enum WindowFailure: Error { case notVisible }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let windows = GuideWindows()
    let state = GuideState(trusted: false)
    let prefs = Guide(state: state, request: {}, showPage: { _ in }, resume: {})
    let helper = SetupAssistant(
      state: state, openSettings: {}, refresh: {}, test: {}, move: {},
      finish: {}, preferences: {}, resume: {})
    func check(_ window: NSWindow?, _ label: String) throws {
      // Occlusion updates arrive as AppKit events and need a running event pump.
      let deadline = Date(timeIntervalSinceNow: 0.65)
      while Date() < deadline {
        if let event = app.nextEvent(
          matching: .any, until: deadline, inMode: .default, dequeue: true)
        {
          app.sendEvent(event)
        }
        app.updateWindows()
      }
      guard let window else { throw CocoaError(.coderValueNotFound) }
      let inside = NSScreen.screens.contains { $0.visibleFrame.contains(window.frame) }
      let exposed = window.occlusionState.contains(.visible)
      print(
        label, "frame", window.frame, "inside", inside, "activeSpace", window.isOnActiveSpace,
        "exposed", exposed, "isVisible", window.isVisible, "display",
        window.screen?.visibleFrame ?? .zero,
        "level", window.level.rawValue)
      guard inside, window.isVisible, window.isOnActiveSpace, exposed, !window.isMiniaturized
      else { throw WindowFailure.notVisible }
    }
    defer {
      windows.closeHelper()
      windows.settings?.close()
    }
    windows.showSettings(root: prefs, page: .preferences)
    try check(windows.settings, "settings")
    windows.showHelper(root: helper, needsAccess: false)
    try check(windows.helper, "assistant")
    precondition(windows.settings?.isVisible == false)
    let first = windows.helper!.frame
    windows.moveHelper()
    try check(windows.helper, "moved")
    precondition(windows.helper!.frame != first)
    windows.closeHelper()
    windows.showHelper(root: helper, needsAccess: false)
    try check(windows.helper, "reopened helper")
    windows.showSettings(root: prefs, page: .preferences)
    try check(windows.settings, "reopened settings")
    precondition(windows.helper == nil)
  }

  @MainActor private static func checkRecovery() async {
    var completions = 0
    let watch = ReleaseWatch()
    var held = true
    watch.start(interval: .milliseconds(2), pressed: { held }) { completions += 1 }
    watch.start(interval: .milliseconds(2), pressed: { false }) { completions += 10 }
    try? await Task.sleep(for: .milliseconds(20))
    precondition(completions == 0)
    held = false
    try? await Task.sleep(for: .milliseconds(40))
    precondition(completions == 1)
    watch.start(interval: .milliseconds(2), pressed: { false }) { completions += 1 }
    watch.cancel()
    let wake = WakeRecovery()
    var rebuilds = 0
    for _ in 0..<3 { wake.schedule(after: .milliseconds(3)) { rebuilds += 1 } }
    try? await Task.sleep(for: .milliseconds(40))
    precondition(rebuilds == 1 && completions == 1)
    wake.schedule(after: .milliseconds(3)) { rebuilds += 1 }
    wake.cancel()
    try? await Task.sleep(for: .milliseconds(30))
    precondition(rebuilds == 1)
    print("PASS: coalesced wake events, cancellation during a gesture and missed release recovery")
  }

  @MainActor private static func checkRefresh() async {
    var tokens = Set<Int>()
    var callbacks: [(NSEvent) -> Void] = []
    var fail = false
    var delivered = 0
    let service = SelectionService(
      install: { callback in
        precondition(tokens.isEmpty, "Old monitor was not removed first")
        if fail { return nil }
        callbacks.append(callback)
        tokens.insert(callbacks.count)
        return callbacks.count
      },
      remove: { token in precondition(tokens.remove(token as! Int) != nil) })
    func refresh(trusted: Bool = true, paused: Bool = false) {
      service.refresh(trusted: trusted, paused: paused) { _ in delivered += 1 }
    }
    refresh(trusted: false)
    precondition(tokens.isEmpty && service.state == .needsAccess)
    service.refresh(trusted: true, paused: false, automatic: false) { _ in delivered += 1 }
    precondition(tokens.isEmpty && service.state == .manual)
    service.refresh(trusted: false, paused: false, automatic: false) { _ in delivered += 1 }
    precondition(tokens.isEmpty && service.state == .needsAccess)
    refresh()
    let reader = service.reader
    let translator = service.translator
    var stale = false
    func pending() -> Task<Void, Never> {
      Task {
        try? await Task.sleep(for: .milliseconds(20))
        if !Task.isCancelled { stale = true }
      }
    }
    let request = pending()
    let progress = pending()
    service.current = request
    service.progress = progress
    for _ in 0..<50 { refresh() }
    await request.value
    await progress.value
    precondition(!stale && request.isCancelled && progress.isCancelled)
    precondition(service.current == nil && service.progress == nil)
    precondition(service.reader !== reader && service.translator !== translator)
    precondition(tokens.count == 1 && service.state == .listening)
    // A local event value only. Never post a mouse event or read another app.
    let event = NSEvent.otherEvent(
      with: .applicationDefined, location: .zero, modifierFlags: [],
      timestamp: 0, windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0)!
    for callback in callbacks { callback(event) }
    precondition(delivered == 1)
    refresh(paused: true)
    refresh(paused: true)
    callbacks.last?(event)
    precondition(tokens.isEmpty && service.state == .paused && delivered == 1)
    refresh()
    refresh(trusted: false)
    precondition(tokens.isEmpty && service.state == .needsAccess)
    fail = true
    refresh()
    precondition(tokens.isEmpty && service.state == .unavailable)
    fail = false
    refresh()
    precondition(tokens.count == 1 && service.state == .listening)
    refresh(paused: true)
    print(
      "PASS: monitor replacement ×50, cancellation, pause, access changes, failed install and recovery"
    )
  }

  @MainActor private static func checkSelection() async {
    var attempts = 0
    var retries = 0
    var issue: SelectionReader.Result?
    let delayed = await SelectionService.selection(
      while: { true }, unavailable: { issue = $0 },
      beforeRetry: { retries += 1 }
    ) {
      attempts += 1
      return attempts == 1 ? .empty : .text("meeting")
    }
    precondition(delayed == "meeting" && attempts == 2 && retries == 1 && issue == nil)
    attempts = 0
    let empty = await SelectionService.selection(while: { true }, unavailable: { issue = $0 }) {
      attempts += 1
      return .empty
    }
    precondition(empty == nil && attempts == 2 && issue == .empty)
    attempts = 0
    let protected = await SelectionService.selection(
      while: { true }, unavailable: { issue = $0 },
      beforeRetry: { preconditionFailure("Protected fields cannot be retried") }
    ) {
      attempts += 1
      return .blocked
    }
    precondition(protected == nil && attempts == 1 && issue == .blocked)
    var active = true
    let switched = await SelectionService.selection(while: { active }) {
      active = false
      return .text("old")
    }
    precondition(switched == nil)
    let cancelled = Task {
      await SelectionService.selection(while: { true }) {
        preconditionFailure("A cancelled request cannot read a selection")
      }
    }
    cancelled.cancel()
    let result = await cancelled.value
    precondition(result == nil)
    print("PASS: one delayed retry, no retry on protected input, app switch and cancellation")
  }
}
