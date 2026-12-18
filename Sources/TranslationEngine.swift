// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import NaturalLanguage
import Translation

struct LanguagePair: Equatable {
  let source: String
  let target: String
  init(_ text: String) {
    source = Self.detect(text)
    target = source.hasPrefix("zh") ? "en" : "zh-Hans"
  }
  static func name(_ code: String) -> String {
    if code.hasPrefix("zh") { return code == "zh-Hant" ? "繁体中文" : "中文" }
    return Locale(identifier: "zh-Hans").localizedString(forLanguageCode: code) ?? code
  }
  var title: String { Self.name(source) + "  →  " + Self.name(target) }

  private static func detect(_ text: String) -> String {
    let sample = String(text.prefix(1000))
    let scalars = sample.unicodeScalars
    if scalars.contains(where: { (0x3041...0x30FA).contains($0.value) }) { return "ja" }
    if scalars.contains(where: { (0xAC00...0xD7A3).contains($0.value) }) { return "ko" }
    let recognizer = NLLanguageRecognizer()
    recognizer.processString(sample)
    let top = recognizer.dominantLanguage
    let ideographs = scalars.filter { (0x3400...0x9FFF).contains($0.value) }.count
    if ideographs > 0
      && (ideographs * 4 >= scalars.count || top == .simplifiedChinese
        || top == .traditionalChinese)
    {
      return top == .traditionalChinese ? "zh-Hant" : "zh-Hans"
    }
    if scalars.allSatisfy({ $0.isASCII })
      && sample.split(whereSeparator: { $0.isWhitespace }).count <= 2
    {
      let probabilities = recognizer.languageHypotheses(withMaximum: 2)
      if let top, top != .english, (probabilities[top] ?? 0) > 0.90 { return top.rawValue }
      return "en"
    }
    return top?.rawValue ?? "en"
  }
}

enum LocalFailure: Error {
  case notInstalled, unsupported, empty
  var explanation: String {
    switch self {
    case .notInstalled: return "请在系统设置的「通用 → 语言与地区 → 翻译语言」下载这组语言。"
    case .empty: return "没有收到译文，请重新选择文字。"
    case .unsupported: return "苹果设备端翻译暂不支持这组语言。"
    }
  }
}

@MainActor
final class OfflineTranslator {
  private let high = LanguageAvailability(preferredStrategy: .highFidelity)
  private let fast = LanguageAvailability(preferredStrategy: .lowLatency)
  private var activeSession: TranslationSession?

  func cancel() {
    activeSession?.cancel()
    activeSession = nil
  }

  func translate(_ text: String, using pair: LanguagePair) async throws -> String {
    let source = Locale.Language(identifier: pair.source)
    let target = Locale.Language(identifier: pair.target)
    let preferred = await high.status(from: source, to: target)
    try Task.checkCancellation()
    let strategy: TranslationSession.Strategy
    if preferred == .installed {
      strategy = .highFidelity
    } else {
      let alternate = await fast.status(from: source, to: target)
      guard alternate == .installed else {
        throw (preferred == .supported || alternate == .supported)
          ? LocalFailure.notInstalled : .unsupported
      }
      strategy = .lowLatency
    }
    try Task.checkCancellation()
    let session = TranslationSession(
      installedSource: source, target: target, preferredStrategy: strategy)
    activeSession = session
    defer {
      if activeSession === session { cancel() }
    }
    var pieces: [String] = []
    for segment in Self.segments(text) {
      try Task.checkCancellation()
      let response = try await session.translate(segment)
      try Task.checkCancellation()
      pieces.append(response.targetText)
    }
    return pieces.joined(separator: "\n")
  }

  nonisolated static func segments(_ text: String) -> [String] {
    var rest = text[...]
    var pieces: [String] = []
    while !rest.isEmpty {
      let end =
        rest.index(rest.startIndex, offsetBy: 1000, limitedBy: rest.endIndex) ?? rest.endIndex
      var cut = end
      if end != rest.endIndex {
        let tail = rest[rest.index(end, offsetBy: -480)..<end]
        if let breakAt = tail.lastIndex(where: { ".!?。！？\n".contains($0) })
          ?? tail.lastIndex(where: { $0.isWhitespace })
        {
          cut = rest.index(after: breakAt)
        }
      }
      let piece = rest[..<cut].trimmingCharacters(in: .whitespacesAndNewlines)
      if !piece.isEmpty { pieces.append(piece) }
      rest = rest[cut...]
    }
    return pieces
  }
}
