import AppKit
import UniformTypeIdentifiers
import WebKit

@MainActor
final class Coordinator: NSObject, NSApplicationDelegate, WKNavigationDelegate,
  WKScriptMessageHandler
{
  private var window: NSWindow!
  private var aboutPanel: AboutPanel?
  private var web: WKWebView!
  private let index = Bundle.main.resourceURL!.appending(path: "Web/index.html")
  private var media: Media?
  private var rally: Rally?
  private var record: Entry?
  private var ready = false
  private var navigation: WKNavigation?
  private var job: Task<Void, Never>?
  private var progress: AnalysisStep?
  private var pendingFile: URL?
  private var outcomeItems: [NSMenuItem] = []
  private var speedItems: [NSMenuItem] = []
  let session = SessionHistory()
  #if INTEGRATION
    var didTest = false
    func testEmpty() { show(nil) }
    func testTimeline(_ movie: Media, rally: Rally) { show(movie, analysis: rally) }
  #endif
  private let defaults = UserDefaults.standard
  private var speedMode: String {
    get { defaults.bool(forKey: "flightSpeed") ? "flight" : "launch" }
    set { defaults.set(newValue == "flight", forKey: "flightSpeed") }
  }
  private var result: String? {
    if let custom = record?.outcome { return custom }
    switch rally?.shots.last?.kind {
    case "失误": return "lost"
    case "制胜分": return "winner"
    default: return nil
    }
  }
  func applicationDidFinishLaunching(_ notification: Notification) {
    Scratch.sweep()
    #if INTEGRATION
      // The integration bundle uses its own defaults, independent of the user's language.
      if !CommandLine.arguments.contains("--check-language") { InterfaceLanguage.selection = .zh }
    #endif
    defaults.removeObject(forKey: "recentAnalysis")
    defaults.removeObject(forKey: "lastShotWinner")
    NSApp.appearance = NSAppearance(named: .darkAqua)
    makeMenu()
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = .nonPersistent()
    #if INTEGRATION
      cfg.preferences.inactiveSchedulingPolicy = .none
    #endif
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.preferences.isElementFullscreenEnabled = false
    cfg.userContentController.add(self, name: "rally")
    web = WKWebView(frame: .zero, configuration: cfg)
    web.navigationDelegate = self
    let bg = NSColor(srgbRed: 16 / 255, green: 19 / 255, blue: 24 / 255, alpha: 1)
    web.underPageBackgroundColor = bg
    let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    let height = min(940, screen.height - 62)
    let width = min(screen.width - 42, height * 1.66)
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: width, height: height),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    window.backgroundColor = bg
    window.contentMinSize = NSSize(width: 910, height: 610)
    window.contentView = web
    window.isReleasedWhenClosed = false
    window.center()
    window.setFrameAutosaveName("RallyScopeMain")
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(web)
    NSApp.activate()
    show(nil)
    #if INTEGRATION
      guard let path = CommandLine.arguments.dropFirst().first else {
        fatalError("Integration test needs a path to a local movie")
      }
      load(URL(fileURLWithPath: path))
    #else
      if let first = pendingFile { load(first) }
    #endif
  }

  func applicationWillTerminate(_ notification: Notification) {
    session.clear()
    record = nil
    rally = nil
    media = nil
    web.configuration.userContentController.removeScriptMessageHandler(forName: "rally")
    Scratch.sweep()
  }

  func application(_ sender: NSApplication, open urls: [URL]) {
    guard let url = urls.first, url.isFileURL else { return }
    if web == nil { pendingFile = url } else if job == nil { load(url) }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let task = job else { return .terminateNow }
    task.cancel()
    Task {
      await task.value
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }

  private func show(_ file: Media?, analysis: Rally? = nil, entry: Entry? = nil) {
    media = file
    record = entry
    rally = analysis ?? entry?.rally
    ready = false
    updateTitle()
    updateCheck()
    // index.html is self-contained. Only grant the current video as a local subresource.
    navigation = web.loadFileURL(index, allowingReadAccessTo: file?.url ?? index)
  }
  private func load(_ url: URL, entry: Entry? = nil) {
    guard job == nil else { return }
    setProgress(.loading)
    job = Task {
      defer { finishJob() }
      do {
        let file = try await Media.inspect(url)
        try Task.checkCancellation()
        if var entry {
          guard entry.digest == file.digest else {
            notice(
              ui(
                "这份视频与原分析不匹配。请重新定位原文件。",
                "This video doesn't match the analysis. Locate the original file."))
            Task { @MainActor in self.pick(matching: entry) }
            return
          }
          if entry.path != file.url.path {
            entry.path = file.url.path
            session.save(entry)
          }
          show(file, entry: entry)
        } else {
          show(file)
        }
      } catch { handle(error) }
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard navigation === self.navigation else { return }
    ready = true
    var state: [String: Any] = [
      "name": media?.url.lastPathComponent ?? "",
      "src": media?.url.absoluteString ?? "",
      "duration": media?.duration ?? 0, "hasAudio": media?.hasAudio ?? false,
      "english": InterfaceLanguage.english, "progress": progress?.rawValue ?? "",
      "mode": speedMode, "outcome": result ?? "",
      "currentID": record?.id ?? "",
      "nearOverrides": record?.nearOverrides ?? [:],
    ]
    if let rally, let data = try? JSONEncoder().encode(rally) {
      state["analysis"] = try? JSONSerialization.jsonObject(with: data)
    }
    web.callAsyncJavaScript("window.mount(state)", arguments: ["state": state], in: nil, in: .page)
    { [weak self] response in
      if case .failure(let error) = response { self?.notice(error.localizedDescription) }
    }
    #if INTEGRATION
      if !didTest && media != nil {
        didTest = true
        exercise(web: webView, window: window)
      }
    #endif
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    show(media, analysis: rally, entry: record)
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(
      action.request.url?.standardizedFileURL == index.standardizedFileURL ? .allow : .cancel)
  }
  private func run(_ key: String, _ value: Any = "") {
    guard ready else { return }
    web.callAsyncJavaScript(
      "window.rallyCommand?.(key,value)", arguments: ["key": key, "value": value], in: nil,
      in: .page)
  }
  private func setProgress(_ step: AnalysisStep?) {
    progress = step
    run("progress", step?.rawValue ?? "")
  }
  private func finishJob() {
    job = nil
    setProgress(nil)
  }
  private func notice(_ text: String) {
    #if INTEGRATION
      print("Unexpected alert", text)
      exit(1)
    #else
      let alert = NSAlert()
      alert.messageText = "RallyScope"
      alert.informativeText = text
      alert.addButton(withTitle: ui("好", "OK"))
      alert.runModal()
    #endif
  }
  private func handle(_ error: Error) {
    if !Task.isCancelled || (error as? Problem)?.cleanupUnconfirmed == true {
      notice(error.localizedDescription)
    }
  }
  private func pick(matching entry: Entry? = nil) {
    run("pause")
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.quickTimeMovie, .mpeg4Movie, .init(filenameExtension: "m4v")!]
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.message =
      entry.map { ui("请重新定位原视频 · ", "Locate Original Video · ") + $0.url.lastPathComponent }
      ?? ui("选择本机网球录像。导入时不会上传。", "Choose a tennis video on this Mac. Importing won't upload it.")
    panel.prompt = entry == nil ? ui("导入", "Import") : ui("重新定位", "Locate")
    guard panel.runModal() == .OK, let url = panel.url else { return }
    load(url, entry: entry)
  }
  private func history() {
    let items: [[String: Any]] = session.entries.map { item in
      [
        "id": item.id, "name": item.url.lastPathComponent, "count": item.rally.shots.count,
        "date": item.created.timeIntervalSince1970 * 1000,
        "time": item.rally.total, "offset": item.rally.offset ?? 0,
        "present": FileManager.default.isReadableFile(atPath: item.path),
      ]
    }
    run("history", items)
  }
  private func choose(_ id: String, deleting: Bool) {
    guard let item = session.entries.first(where: { $0.id == id }) else {
      history()
      return
    }
    if deleting {
      let alert = NSAlert()
      alert.messageText = ui("删除这次分析？", "Remove this replay?")
      alert.informativeText = ui(
        "将移除本次回放，保留原视频。再次分析会产生 API 费用。",
        "The original video will stay on your Mac. Analyzing it again will incur API charges.")
      alert.addButton(withTitle: ui("取消", "Cancel"))
      alert.addButton(withTitle: ui("删除", "Remove")).hasDestructiveAction = true
      if alert.runModal() == .alertSecondButtonReturn {
        session.remove(item)
        if item.id == record?.id {
          show(media)
          return
        }
      }
      history()
    } else if FileManager.default.isReadableFile(atPath: item.path) {
      load(item.url, entry: item)
    } else {
      pick(matching: item)
    }
  }
  private func analyze(start: Double, end: Double) {
    guard let media, start.isFinite, end.isFinite, start >= 0, end <= media.duration + 0.001,
      end > start, job == nil
    else { return }
    let client: Cloud
    #if INTEGRATION
      client = Cloud(key: "offline-test", transport: Stub())
    #else
      do {
        var stored = try Credential.load()
        if stored == nil {
          guard try Credential.edit() else { return }
          stored = try Credential.load()
        }
        guard let key = stored else { return }
        client = Cloud(key: key)
      } catch {
        notice(error.localizedDescription)
        return
      }
    #endif
    job = Task {
      defer { finishJob() }
      do {
        let (entry, removed) = try await client.run(
          media, start: start, end: min(media.duration, end)
        ) { value in
          self.setProgress(value)
        }
        try Task.checkCancellation()
        session.save(entry)
        show(media, entry: entry)
        if !removed {
          notice(
            ui(
              "未确认删除云端文件，上传时已设置 1 小时过期。",
              "Could not confirm deletion of the uploaded file. It was set to expire after one hour."
            ))
        }
      } catch { handle(error) }
    }
  }

  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.webView === web, message.frameInfo.isMainFrame, ready,
      let body = message.body as? [String: Any], let key = body["action"] as? String
    else { return }
    if key == "cancel" {
      if let job {
        job.cancel()
        setProgress(.cancelling)
      }
      return
    }
    guard job == nil else { return }
    switch key {
    case "submit":
      if let a = body["start"] as? Double, let b = body["end"] as? Double {
        analyze(start: a, end: b)
      }
    case "choose", "delete":
      if let id = body["id"] as? String { choose(id, deleting: key == "delete") }
    case "lineup":
      guard var item = record, body["id"] as? String == item.id,
        let number = body["rally"] as? Int, let value = body["near"] as? String
      else { return }
      do {
        try item.setNear(value, for: number)
        session.save(item)
        record = item
      } catch {
        notice(
          ui("未能保存本回合的球员位置。", "Couldn't save the player positions for this rally. ")
            + error.localizedDescription)
      }
      run("lineups", record?.nearOverrides ?? [:])
    case "original": if let media { show(media) }
    case "import", "history", "settings": perform(key)
    default: break
    }
  }

  @objc private func performAction(_ item: NSMenuItem) {
    if let key = item.representedObject as? String { perform(key) }
  }
  private func perform(_ key: String) {
    guard job == nil else { return }
    switch key {
    case "import": pick()
    case "history": history()
    case "settings":
      run("pause")
      do { _ = try Credential.edit() } catch { notice(error.localizedDescription) }
    case "lost", "winner", "restore":
      guard rally?.shots.isEmpty == false else { return }
      if var item = record {
        item.outcome = key == "restore" ? nil : key
        session.save(item)
        record = item
      }
      updateCheck()
      run("end")
      run(key)
    case "flight", "launch":
      speedMode = key
      updateCheck()
      run(key)
    default: run(key)
    }
  }
  private func updateCheck() {
    for entry in speedItems {
      entry.state = (entry.representedObject as? String) == speedMode ? .on : .off
    }
    for entry in outcomeItems {
      entry.state = (entry.representedObject as? String) == result ? .on : .off
      entry.isEnabled =
        rally != nil && (entry.representedObject as? String != "restore" || record?.outcome != nil)
    }
  }
  @objc private func showAbout(_ sender: Any?) {
    if aboutPanel == nil { aboutPanel = AboutPanel() }
    aboutPanel?.makeKeyAndOrderFront(sender)
  }
  private func updateTitle() {
    window.title = "RallyScope · " + (media?.url.lastPathComponent ?? ui("回合分析", "Rally Analysis"))
  }
  @objc private func changeLanguage(_ item: NSMenuItem) {
    guard let id = item.representedObject as? String, let choice = InterfaceLanguage(rawValue: id)
    else { return }
    InterfaceLanguage.selection = choice
    makeMenu()
    updateTitle()
    aboutPanel?.applyInterfaceLanguage()
    run("language", InterfaceLanguage.english)
  }
  private func makeMenu() {
    let menu = NSMenu()
    func sub(_ title: String) -> NSMenu {
      let sub = NSMenu(title: title)
      let root = NSMenuItem(title: title, action: nil, keyEquivalent: "")
      root.submenu = sub
      menu.addItem(root)
      return sub
    }
    @discardableResult func cmd(
      _ title: String, _ key: String, _ shortcut: String = "", in target: NSMenu
    ) -> NSMenuItem {
      let item = target.addItem(
        withTitle: title, action: #selector(performAction(_:)), keyEquivalent: shortcut)
      item.representedObject = key
      item.target = self
      return item
    }
    let app = sub("RallyScope")
    app.addItem(
      withTitle: ui("关于 RallyScope", "About RallyScope"), action: #selector(showAbout(_:)),
      keyEquivalent: ""
    ).target = self
    cmd(ui("设置 API Key…", "Set API Key…"), "settings", ",", in: app)
    let languages = NSMenu(title: "语言 / Language")
    app.addItem(withTitle: languages.title, action: nil, keyEquivalent: "").submenu = languages
    for choice in InterfaceLanguage.allCases {
      let title =
        switch choice {
        case .system: ui("跟随系统", "System Default")
        case .zh: "简体中文"
        case .en: "English"
        }
      let item = languages.addItem(
        withTitle: title, action: #selector(changeLanguage(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = choice.rawValue
      item.state = choice == InterfaceLanguage.selection ? .on : .off
    }
    app.addItem(.separator())
    app.addItem(
      withTitle: ui("隐藏 RallyScope", "Hide RallyScope"), action: #selector(NSApplication.hide(_:)),
      keyEquivalent: "h")
    app.addItem(
      withTitle: ui("退出 RallyScope", "Quit RallyScope"),
      action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"
    )
    let file = sub(ui("文件", "File"))
    cmd(ui("导入视频…", "Import Video…"), "import", "o", in: file)
    cmd(ui("云端分析…", "Cloud Analysis…"), "analyze", "r", in: file)
    cmd(ui("本次回放", "Session Replays"), "history", "y", in: file)
    let edit = sub(ui("编辑", "Edit"))
    edit.addItem(withTitle: ui("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(
      withTitle: ui("拷贝", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(
      withTitle: ui("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(
      withTitle: ui("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"
    )
    let playback = sub(ui("回放", "Playback"))
    cmd(ui("播放或暂停", "Play or Pause"), "play", in: playback)
    cmd(ui("上一拍", "Previous Shot"), "back", in: playback)
    cmd(ui("下一拍", "Next Shot"), "next", in: playback)
    cmd(ui("回到开头", "Go to Start"), "start", in: playback)
    cmd(ui("跳至末拍", "Go to Last Shot"), "end", in: playback)
    playback.addItem(.separator())
    let speed = NSMenu(title: ui("球速显示", "Ball Speed"))
    playback.addItem(withTitle: ui("球速显示", "Ball Speed"), action: nil, keyEquivalent: "").submenu =
      speed
    speedItems = [
      cmd(ui("本拍出球速度", "Speed at Impact"), "launch", in: speed),
      cmd(ui("飞行中估速", "Estimated In-Flight Speed"), "flight", in: speed),
    ]
    let outcome = NSMenu(title: ui("末拍结果", "Last Shot Outcome"))
    outcome.autoenablesItems = false
    playback.addItem(withTitle: ui("末拍结果", "Last Shot Outcome"), action: nil, keyEquivalent: "")
      .submenu = outcome
    outcomeItems = [
      cmd(ui("失误", "Error"), "lost", in: outcome), cmd(ui("制胜分", "Winner"), "winner", in: outcome),
      cmd(ui("恢复分析结果", "Restore Original Result"), "restore", in: outcome),
    ]
    updateCheck()
    let windows = sub(ui("窗口", "Window"))
    windows.addItem(
      withTitle: ui("关闭", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"
    )
    windows.addItem(
      withTitle: ui("最小化", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)),
      keyEquivalent: "m")
    windows.addItem(
      withTitle: ui("缩放", "Zoom"), action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
    let fullscreen = windows.addItem(
      withTitle: ui("切换全屏", "Toggle Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)),
      keyEquivalent: "f")
    fullscreen.keyEquivalentModifierMask = [.command, .control]
    NSApp.windowsMenu = windows
    NSApp.mainMenu = menu
  }
}

let app = NSApplication.shared
let coordinator = Coordinator()
app.setActivationPolicy(.regular)
app.delegate = coordinator
app.run()
