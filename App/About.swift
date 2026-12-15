import AppKit

@MainActor
final class AboutPanel: NSPanel {
  private let heading = NSTextField(labelWithString: "")
  private let languages = NSSegmentedControl(
    labels: ["中文", "English"], trackingMode: .selectOne, target: nil, action: nil)
  private let scroll = NSTextView.scrollableTextView()
  private let translations: [String]

  init() {
    let bundle = Bundle.main
    let source =
      bundle.url(forResource: "LICENSE", withExtension: "txt")
      .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
    // The text file has a shared copyright header followed by Chinese and English.
    let parts = source.components(separatedBy: "\n---\n")
    translations = parts.count == 3 ? Array(parts.dropFirst()) : [source, source]
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 536, height: 536),
      styleMask: [.titled, .closable], backing: .buffered, defer: false)
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    backgroundColor = NSColor(srgbRed: 0.098, green: 0.114, blue: 0.141, alpha: 1)
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    isExcludedFromWindowsMenu = true

    func info(_ key: String) -> String {
      bundle.object(forInfoDictionaryKey: key) as? String ?? ""
    }
    let icon = NSImageView(image: NSApp.applicationIconImage)
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.widthAnchor.constraint(equalToConstant: 76).isActive = true
    icon.heightAnchor.constraint(equalTo: icon.widthAnchor).isActive = true
    let name = NSTextField(labelWithString: info("CFBundleDisplayName"))
    name.font = .systemFont(ofSize: 25, weight: .bold)
    let version = NSTextField(
      labelWithString: info("CFBundleShortVersionString") + " (" + info("CFBundleVersion") + ")")
    version.textColor = .secondaryLabelColor
    let product = NSStackView(views: [name, version])
    product.alignment = .firstBaseline
    let copyright = NSTextField(labelWithString: info("NSHumanReadableCopyright"))
    copyright.isSelectable = true
    let identity = NSStackView(views: [product, copyright])
    identity.orientation = .vertical
    identity.alignment = .leading
    identity.spacing = 4
    let header = NSStackView(views: [icon, identity])
    header.spacing = 12

    let divider = NSBox()
    divider.boxType = .separator
    heading.font = .systemFont(ofSize: 17, weight: .semibold)
    heading.textColor = NSColor(srgbRed: 0.824, green: 0.98, blue: 0.322, alpha: 1)
    languages.setAccessibilityLabel("许可协议语言 / License language")
    languages.target = self
    languages.action = #selector(changeLanguage)
    let controls = NSStackView(views: [heading, NSView(), languages])
    scroll.drawsBackground = false
    scroll.borderType = .noBorder
    scroll.autohidesScrollers = true
    if let text = scroll.documentView as? NSTextView {
      text.isEditable = false
      text.isSelectable = true
      text.drawsBackground = false
      text.textContainer?.lineFragmentPadding = 0
    }
    let stack = NSStackView(views: [header, divider, controls, scroll])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 16
    stack.edgeInsets = NSEdgeInsets(top: 0, left: 28, bottom: 20, right: 28)
    contentView = stack
    for row in [divider, controls, scroll] {
      row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
    }
    applyInterfaceLanguage()
    center()
  }

  func applyInterfaceLanguage() {
    title = ui("关于 RallyScope", "About RallyScope")
    languages.selectedSegment = InterfaceLanguage.english ? 1 : 0
    changeLanguage()
  }

  @objc private func changeLanguage() {
    let index = languages.selectedSegment
    guard translations.indices.contains(index), let text = scroll.documentView as? NSTextView
    else { return }
    heading.stringValue = index == 0 ? "软件许可协议" : "Software License Agreement"
    text.setAccessibilityLabel(heading.stringValue)
    let document = NSMutableAttributedString()
    let body = translations[index].trimmingCharacters(in: .whitespacesAndNewlines)
    for section in body.components(separatedBy: "\n\n") {
      for (line, value) in section.components(separatedBy: "\n").enumerated() {
        let style = NSMutableParagraphStyle()
        style.paragraphSpacing = line == 0 ? 3 : 13
        style.lineSpacing = 2
        document.append(
          NSAttributedString(
            string: value + "\n",
            attributes: [
              .font: NSFont.systemFont(ofSize: 13.5, weight: line == 0 ? .semibold : .regular),
              .foregroundColor: line == 0 ? NSColor.labelColor : NSColor(white: 0.83, alpha: 1),
              .paragraphStyle: style,
            ]))
      }
    }
    text.textStorage?.setAttributedString(document)
    text.setSelectedRange(NSRange(location: 0, length: 0))
    text.scrollToBeginningOfDocument(nil)
  }

  override func cancelOperation(_ sender: Any?) { performClose(sender) }
}
