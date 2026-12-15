import Foundation

@main struct CloudChecks {
  static func checkLineups() throws {
    typealias Object = [String: Any]
    var fixture = try JSONSerialization.jsonObject(with: Data(Stub.fixture.utf8)) as! Object
    func converted(_ lineups: [Object]?) throws -> Rally {
      fixture["lineups"] = lineups
      let data = try JSONSerialization.data(withJSONObject: fixture)
      let report = try JSONDecoder().decode(Report.self, from: data)
      let replay = try Rally.from(report, duration: 4.25, offset: 1, peaks: [])
      precondition(replay.shots.map(\.r) == [1, 0, 0])
      precondition(replay.shots[0].segments[0].start == [-3, 25, 1.1])
      return replay
    }
    let first: Object = ["rally": 1, "near": "A"]
    let swapped: Object = ["rally": 2, "near": "B"]
    let same: Object = ["rally": 2, "near": "A"]
    let reversed = try converted([swapped, first])
    precondition(reversed.lineups?.map(\.near) == ["A", "B"])
    let unchanged = try converted([first, same])
    precondition(unchanged.lineups?.map(\.near) == ["A", "A"])
    for updates in [
      [first], [first, same, swapped], [first, ["rally": 2, "near": NSNull()]],
      [first, ["rally": 2, "near": "near"]], [first, ["rally": 3, "near": "B"]],
    ] {
      let unknown = try converted(updates)
      precondition(unknown.lineups?.map(\.near) == ["A", nil])
    }
    let partial = try converted([swapped])
    precondition(partial.lineups?.map(\.near) == [nil, "B"])
    fixture["playerA"] = " "
    fixture["playerB"] = NSNull()
    let anonymous = try converted([first, swapped])
    precondition(anonymous.names == ["球员 A", "球员 B"])
    precondition(anonymous.lineups?.last?.near == "B")
    fixture["playerA"] = nil
    fixture["playerB"] = nil
    fixture["near"] = "旧版甲"
    fixture["far"] = "旧版乙"
    let legacy = try converted(nil)
    precondition(legacy.names == ["旧版甲", "旧版乙"])
    precondition(legacy.lineups?.map(\.near) == ["A", nil])
    print("Stable players, camera-relative sides, ambiguous mappings and legacy data passed")
  }

  static func main() async throws {
    precondition(InterfaceLanguage.system.resolve(["zh-Hant-TW", "en-US"]) == .zh)
    precondition(InterfaceLanguage.system.resolve(["en-GB", "zh-Hans"]) == .en)
    precondition(InterfaceLanguage.system.resolve(["it", "zh-CN"]) == .zh)
    precondition(InterfaceLanguage.system.resolve(["de-DE"]) == .en)
    precondition(InterfaceLanguage.en.resolve(["zh-Hans"]) == .en)
    precondition(InterfaceLanguage.zh.resolve(["en"]) == .zh)
    for english in [false, true] {
      let data = try Tennis.body(file: "file-demo", seconds: 4.25, english: english)
      let body = String(decoding: data, as: UTF8.self)
      precondition(body.contains(english ? "note 用英文" : "note 用简体中文"))
      precondition(body.contains("制胜分") && body.contains("进攻"))
    }
    print("System language, explicit overrides and note language passed")
    try checkLineups()
    let temp = FileManager.default.temporaryDirectory.appending(
      path: "RallyChecks-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let clip = temp.appending(path: "clip.mp4")
    try Data("sample ftyp".utf8).write(to: clip)
    let expected = ["POST /v1/files", "POST /v1/responses", "DELETE /v1/files/file-demo"]
    for mode: Stub.Mode in [.valid, .fail, .refused, .slow, .noCleanup] {
      let stub = Stub(mode)
      let cloud = Cloud(key: "offline-test", transport: stub)
      let job = Task { try await cloud.analyze(clip: clip, seconds: 4.25, status: { _ in }) }
      if mode == .slow {
        while await stub.requests.count < 2 { try await Task.sleep(for: .milliseconds(15)) }
        job.cancel()
      }
      do {
        let (report, deleted) = try await job.value
        precondition(mode == .valid || mode == .noCleanup)
        precondition(deleted == (mode == .valid))
        let rally = try Rally.from(report, duration: 4.25, offset: 1, peaks: [])
        precondition(rally.shots.count == 3 && rally.shots[0].segments.count == 2)
        precondition(rally.shots[1].v == nil && rally.shots[1].segments.count == 1)
        precondition(rally.shots[2].segments.isEmpty && rally.shots[2].bounced == false)
        do {
          _ = try Rally.from(report, duration: 2, offset: 0, peaks: [])
          fatalError("out-of-bounds shot accepted")
        } catch is Problem {}
        let history = SessionHistory()
        var entry = Entry(
          id: UUID().uuidString, path: clip.path, digest: "test", created: Date(), duration: 5.25,
          rally: rally)
        history.save(entry)
        precondition(history.entries.first?.rally.lineups?.map(\.near) == ["A", "B"])
        for (name, id) in [("X", 1), ("B", 99)] {
          do {
            try entry.setNear(name, for: id)
            fatalError("invalid adjustment accepted")
          } catch is Problem {}
        }
        try entry.setNear("A", for: 2)
        history.save(entry)
        let saved = history.entries.first!
        precondition(saved.nearOverrides == ["2": "A"] && saved.rally.lineups?.last?.near == "B")
        try entry.setNear("auto", for: 2)
        precondition(entry.nearOverrides == nil)
        precondition(history.entries.first?.rally.shots[1].segments[0].until == 2.04)
        precondition(SessionHistory().entries.isEmpty)
        history.clear()
        precondition(history.entries.isEmpty)
        history.save(entry)
        history.remove(entry)
        precondition(history.entries.isEmpty && FileManager.default.fileExists(atPath: clip.path))
      } catch {
        if mode == .slow {
          precondition(error is CancellationError)
        } else if mode == .fail {
          precondition(error.localizedDescription.contains("401"))
        } else if mode == .refused {
          precondition(error.localizedDescription.contains(ui("未能分析", "could not analyze")))
        } else {
          throw error
        }
      }
      let requests = await stub.requests
      precondition(requests == expected)
      print(mode, "passed", requests)
    }
    for json in [
      "data: {\"type\":\"response.output_text.done\"}\n\n",
      "data: {\"type\":\"response.failed\"}\n\n",
      "data: [DONE]\r\n",
      "{}", #"{"status":"incomplete","output":[]}"#,
      #"{"status":"completed","output":[{"type":"message","content":[]}]}"#,
    ] {
      do {
        _ = try Cloud.parse(Data(json.utf8))
        fatalError("missing output accepted")
      } catch is Problem {}
    }
    let scratch = temp.appending(path:"jobs")
    let live = try Scratch.create(in:scratch)
    let stale = scratch.appending(path:"2147483647-\(UUID().uuidString)")
    let foreign = scratch.appending(path:"keep")
    let link = scratch.appending(path:"2147483646-\(UUID().uuidString)")
    for item in [stale,foreign] {
      try FileManager.default.createDirectory(at:item,withIntermediateDirectories:false)
      try Data([0,1]).write(to:item.appending(path:"clip.mp4"))
    }
    try FileManager.default.createSymbolicLink(at:link,withDestinationURL:foreign)
    Scratch.sweep(in:scratch)
    precondition(!FileManager.default.fileExists(atPath:stale.path))
    for keep in [live,foreign,link] {precondition(FileManager.default.fileExists(atPath:keep.path))}
    print("Stale jobs removed. Live jobs, unknown files and symlinks preserved.")
    let remaining = try FileManager.default.contentsOfDirectory(atPath: temp.path)
    precondition(!remaining.contains(where: { $0.hasSuffix(".body") }))
    print("Response validation, history and cleanup checks passed")
  }
}
