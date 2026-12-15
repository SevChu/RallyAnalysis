import AppKit
import Security

struct Credential {
  static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "local.sevchu.RallyScope")
        + ".api",
      kSecAttrAccount as String: "openai",
    ]
  }

  static func check(_ code: OSStatus) throws {
    guard code == errSecSuccess else {
      let reason =
        SecCopyErrorMessageString(code, nil) as String? ?? ui("错误 \(code)", "Error \(code)")
      throw Problem(ui("无法访问登录钥匙串。", "Unable to access the login keychain. ") + reason)
    }
  }
  static func load() throws -> String? {
    var q = query
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    let code = SecItemCopyMatching(q as CFDictionary, &result)
    if code == errSecItemNotFound { return nil }
    try check(code)
    guard let data = result as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }
  static func save(_ key: String) throws {
    let data = [kSecValueData as String: Data(key.utf8)]
    let code = SecItemUpdate(query as CFDictionary, data as CFDictionary)
    if code == errSecItemNotFound {
      var q = query.merging(data, uniquingKeysWith: { a, _ in a })
      q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      try check(SecItemAdd(q as CFDictionary, nil))
    } else {
      try check(code)
    }
  }

  @MainActor static func edit() throws -> Bool {
    let saved = try load() != nil
    let alert = NSAlert()
    alert.messageText = "OpenAI API Key"
    alert.informativeText =
      ui(
        "GPT-6.3 Astra  ·  api.openai.com\n仅保存在这台 Mac 的登录钥匙串中。只有在确认云端分析时才会使用，回放和导入无需密钥。",
        "GPT-6.3 Astra  ·  api.openai.com\nYour key stays in the login keychain on this Mac. It is only used when you confirm a cloud analysis. Import and playback work without a key."
      )
    let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 365, height: 26))
    field.placeholderString =
      saved
      ? ui("已保存 · 输入新密钥可替换", "Saved · Enter a new key to replace it")
      : ui("粘贴你的 OpenAI API Key", "Paste your OpenAI API key")
    field.lineBreakMode = .byTruncatingTail
    alert.accessoryView = field
    alert.addButton(withTitle: ui("保存", "Save"))
    alert.addButton(withTitle: ui("取消", "Cancel"))
    if saved { alert.addButton(withTitle: ui("移除密钥", "Remove Key")).hasDestructiveAction = true }
    alert.window.initialFirstResponder = field
    defer { field.stringValue = "" }
    switch alert.runModal() {
    case .alertFirstButtonReturn:
      let key = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
      if key.isEmpty && saved { return true }
      guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
        throw Problem(
          ui("请粘贴有效的 API Key，密钥中不能包含空格或换行。", "Paste a valid API key with no spaces or line breaks.")
        )
      }
      try save(key)
      return true
    case .alertThirdButtonReturn:
      try check(SecItemDelete(query as CFDictionary))
      return false
    default: return false
    }
  }
}
