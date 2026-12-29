import Foundation

enum Language: String, CaseIterable {
  case system, english, chinese

  static var current: Language = load() {
    didSet { UserDefaults.standard.set(current.rawValue, forKey: "interfaceLanguage") }
  }
  static func load(from preferences: UserDefaults = .standard) -> Language {
    Language(rawValue: preferences.string(forKey: "interfaceLanguage") ?? "") ?? .system
  }
  func usesChinese(preferred: [String]) -> Bool {
    if self != .system { return self == .chinese }
    for tag in preferred {
      switch tag.lowercased().prefix(2) {
      case "en": return false
      case "zh": return true
      default: continue
      }
    }
    return false
  }
  var title: String {
    switch self {
    case .system: return tr("Follow System", "跟随系统")
    case .english: return "English"
    case .chinese: return "简体中文"
    }
  }
}

func tr(_ en: String, _ zh: String) -> String {
  Language.current.usesChinese(preferred: Locale.preferredLanguages) ? zh : en
}

func itemCount(_ count: Int) -> String {
  tr(count == 1 ? "1 item" : "\(count) items", "\(count) 个项目")
}
