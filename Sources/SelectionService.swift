// SPDX-License-Identifier: GPL-3.0-only

import AppKit

/// Owns the state that can be replaced without relaunching the menu bar app.
@MainActor
final class SelectionService {
  enum State { case paused, needsAccess, unavailable, manual, listening }
  typealias Install = (@escaping (NSEvent) -> Void) -> Any?
  private let install: Install
  private let remove: (Any) -> Void
  private var monitor: Any?
  private var preparation: Task<Void, Never>?
  private(set) var reader = SelectionReader()
  private(set) var translator = OfflineTranslator()
  private(set) var state = State.needsAccess
  var current: Task<Void, Never>?
  var progress: Task<Void, Never>?

  init(
    install: @escaping Install = { handler in
      NSEvent.addGlobalMonitorForEvents(
        matching: [
          .leftMouseDown, .leftMouseUp, .leftMouseDragged,
          .rightMouseDown, .otherMouseDown, .scrollWheel,
        ], handler: handler)
    },
    remove: @escaping (Any) -> Void = NSEvent.removeMonitor
  ) {
    self.install = install
    self.remove = remove
  }

  func cancelTranslation() {
    current?.cancel()
    current = nil
    progress?.cancel()
    progress = nil
    translator.cancel()
  }

  func refresh(
    trusted: Bool, paused: Bool, automatic: Bool = true, receive: @escaping (NSEvent) -> Void
  ) {
    cancelTranslation()
    preparation?.cancel()
    preparation = nil
    if let monitor { remove(monitor) }
    monitor = nil
    reader = SelectionReader()
    translator = OfflineTranslator()
    if paused {
      state = .paused
    } else if !trusted {
      state = .needsAccess
    } else if !automatic {
      state = .manual
    } else {
      monitor = install { [weak self, reader] event in
        // A queued callback from the previous monitor must never start a new translation.
        guard let self, self.reader === reader, self.state == .listening else { return }
        receive(event)
      }
      state = monitor == nil ? .unavailable : .listening
    }
  }

  func prepareCurrent(refresh: Bool = false) {
    preparation?.cancel()
    guard state == .listening, let app = NSWorkspace.shared.frontmostApplication else { return }
    let pid = app.processIdentifier
    let id = app.bundleIdentifier ?? ""
    preparation = Task { [reader] in
      await reader.prepare(pid, bundle: id, refresh: refresh)
    }
  }

  // Some apps publish the new selection shortly after mouse-up. Retry an empty read only.
  static func selection(
    while isCurrent: () -> Bool, unavailable: (SelectionReader.Result) -> Void = { _ in },
    beforeRetry: () async -> Void = {},
    read: () async -> SelectionReader.Result
  ) async -> String? {
    for (attempt, delay) in [85, 160].enumerated() {
      do { try await Task.sleep(for: .milliseconds(delay)) } catch { return nil }
      guard !Task.isCancelled, isCurrent() else { return nil }
      let result = await read()
      guard !Task.isCancelled, isCurrent() else { return nil }
      switch result {
      case .text(let text): return text
      case .blocked:
        unavailable(.blocked)
        return nil
      case .empty:
        if attempt == 0 { await beforeRetry() }
      }
    }
    unavailable(.empty)
    return nil
  }
}

/// A temporary check during an observed drag, for apps that consume the mouse-up.
@MainActor
final class ReleaseWatch {
  private var watch: Task<Void, Never>?

  func start(
    interval: Duration = .milliseconds(80),
    pressed: @escaping () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 },
    released: @escaping () -> Void
  ) {
    guard watch == nil else { return }
    watch = Task { [weak self] in
      for _ in 0..<375 {
        do { try await Task.sleep(for: interval) } catch { return }
        guard self != nil, !Task.isCancelled else { return }
        if !pressed() {
          self?.watch = nil
          released()
          return
        }
      }
      self?.watch = nil
    }
  }

  func cancel() {
    watch?.cancel()
    watch = nil
  }
}

// Screen wake, system wake and user-session activation can arrive in one burst.
@MainActor
final class WakeRecovery {
  private var pending: Task<Void, Never>?

  func cancel() {
    pending?.cancel()
    pending = nil
  }

  func schedule(after delay: Duration = .milliseconds(900), action: @escaping @MainActor () -> Void)
  {
    cancel()
    pending = Task { [weak self] in
      do { try await Task.sleep(for: delay) } catch { return }
      guard let self, !Task.isCancelled else { return }
      self.pending = nil
      action()
    }
  }
}
