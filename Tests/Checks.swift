// SPDX-License-Identifier: GPL-3.0-only

import Foundation

@main struct Checks {
  @MainActor static func main() async throws {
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
    precondition(guide.page == .trial && !guide.trusted)
    guide.trial = .working
    guide.resetPendingTrial()
    precondition(guide.trial == .idle)
    guide.trial = .translated("你好")
    guide.resetPendingTrial()
    precondition(guide.trial == .translated("你好"))
    guide.page = .access
    guide.updateAccess(true)
    precondition(guide.trusted && !guide.translatedElsewhere)
    guide.translatedElsewhere = true
    guide.updateAccess(false)
    precondition(!guide.trusted && !guide.translatedElsewhere)
    for (major, minor, name) in [
      (26, 4, "Accessibility"), (27, 2, "Device Control"),
      (27, 3, "System & App Protection Override"),
    ] {
      let os = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
      precondition(AccessInstructions(version: os).pane.contains(name))
    }
    print("PASS")
  }
}
