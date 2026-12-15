import Foundation

enum InterfaceLanguage: String, CaseIterable {
  case system, zh, en

  static var selection: Self {
    get {
      Self(rawValue: UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "") ?? .system
    }
    set {
      UserDefaults.standard.set(newValue.rawValue, forKey: "interfaceLanguage")
    }
  }

  func resolve(_ preferences: [String]) -> Self {
    guard self == .system else { return self }
    for identifier in preferences {
      switch Locale(identifier: identifier).language.languageCode?.identifier {
      case "zh": return .zh
      case "en": return .en
      default: continue
      }
    }
    return .en
  }

  static var english: Bool { selection.resolve(Locale.preferredLanguages) == .en }
}

func ui(_ chinese: String, _ english: String) -> String {
  InterfaceLanguage.english ? english : chinese
}
