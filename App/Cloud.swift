import Foundation

enum AnalysisStep: String, Sendable {
  case loading, preparing, uploading, analyzing, cleaning, cancelling
}
typealias Status = @MainActor @Sendable (AnalysisStep) -> Void

protocol Transport: Sendable {
  func call(_ request: URLRequest, body: URL?) async throws -> (Data, Int)
}

final class HTTPS: NSObject, Transport, URLSessionTaskDelegate {
  func call(_ request: URLRequest, body: URL?) async throws -> (Data, Int) {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 3600
    let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    defer { session.finishTasksAndInvalidate() }
    let pair: (Data, URLResponse)
    if let body {
      pair = try await session.upload(for: request, fromFile: body)
    } else if request.url?.lastPathComponent == "responses" {
      // Receive SSE continuously, using a mapped download rather than accumulating
      // video frames in RAM. Unlink the backing file as soon as it is mapped.
      let (temp, response) = try await session.download(for: request)
      defer { try? FileManager.default.removeItem(at: temp) }
      pair = (try Data(contentsOf: temp, options: .alwaysMapped), response)
    } else {
      pair = try await session.data(for: request)
    }
    return (pair.0, (pair.1 as? HTTPURLResponse)?.statusCode ?? 0)
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

struct Cloud: Sendable {
  let key: String
  var transport: any Transport = HTTPS()
  // Freeze the note language when the user confirms the upload.
  var english = InterfaceLanguage.english

  private func request(_ path: String, method: String = "POST") -> URLRequest {
    var req = URLRequest(url: URL(string: "https://api.openai.com/v1/" + path)!)
    req.httpMethod = method
    req.timeoutInterval = method == "DELETE" ? 20 : 1800
    req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
    return req
  }

  private func send(_ req: URLRequest, file: URL? = nil) async throws -> Data {
    let (data, status) = try await transport.call(req, body: file)
    guard (200..<300).contains(status) else {
      let message: String
      switch status {
      case 401:
        message = ui(
          "API Key 无效。请在设置中更新密钥。", "Invalid API key. Update your key in the RallyScope menu.")
      case 403, 404:
        message = ui(
          "请确认 API 项目有权使用 GPT-6.3 Astra、视频工具和文件接口。",
          "Check that your API project can use GPT-6.3 Astra, video tools and the Files API.")
      case 413: message = ui("视频过大，请选择较短的片段。", "The video is too large. Select a shorter clip.")
      case 429:
        message = ui(
          "用量或请求频率超限，请检查项目额度后再试。",
          "Usage or rate limit reached. Check your project's quota and try again.")
      case 500...599:
        message = ui("OpenAI 服务暂时不可用，请稍后重试。", "OpenAI is temporarily unavailable. Try again later.")
      default:
        let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let details = (payload?["error"] as? [String: Any])?["message"] as? String
        message =
          details.map { String($0.replacingOccurrences(of: key, with: "•••").prefix(300)) }
          ?? ui("请求未被接受。", "The request was rejected.")
      }
      throw Problem("OpenAI \(status) · " + message)
    }
    return data
  }

  private func upload(_ clip: URL) async throws -> String {
    let boundary = "Rally-" + UUID().uuidString
    let temp = clip.deletingLastPathComponent().appending(path: "\(boundary).body")
    let marker = "--" + boundary + "\r\nContent-Disposition: form-data; name="
    var header = ""
    for (name, value) in [
      ("purpose", "user_data"), ("expires_after[anchor]", "created_at"),
      ("expires_after[seconds]", "3600"),
    ] {
      header += marker + "\"\(name)\"\r\n\r\n" + value + "\r\n"
    }
    header += marker + "\"file\"; filename=\"rally.mp4\"\r\nContent-Type: video/mp4\r\n\r\n"
    try Data(header.utf8).write(to: temp)
    defer { try? FileManager.default.removeItem(at: temp) }
    do {
      let input = try FileHandle(forReadingFrom: clip)
      defer { try? input.close() }
      let output = try FileHandle(forWritingTo: temp)
      defer { try? output.close() }
      try output.seekToEnd()
      while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty {
        try Task.checkCancellation()
        try output.write(contentsOf: chunk)
      }
      try output.write(contentsOf: Data("\r\n--\(boundary)--\r\n".utf8))
    }
    var req = request("files")
    req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
    let data = try await send(req, file: temp)
    struct File: Decodable { let id: String }
    guard let id = try? JSONDecoder().decode(File.self, from: data).id,
      id.hasPrefix("file-"), id.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    else {
      throw Problem(
        ui(
          "上传未返回有效文件编号。上传文件已申请 1 小时后过期。",
          "The upload returned no valid file ID. A one-hour expiry was requested."))
    }
    return id
  }

  // A completed event carries the authoritative response. Skip the earlier
  // deltas and duplicated base64 video data without building a second JSON tree.
  private static func finalEvent(_ data: Data) throws -> Data {
    let failure = Problem(
      ui(
        "流式连接未返回完整分析，未保留本次结果。",
        "The stream ended before the analysis was complete. No result was saved."))
    return try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Data in
      let prefix = Array("data:".utf8)
      var end = bytes.count
      while end > 0 {
        while end > 0 && (bytes[end - 1] == 10 || bytes[end - 1] == 13) { end -= 1 }
        var start = end
        while start > 0 && bytes[start - 1] != 10 { start -= 1 }
        if bytes[start..<end].starts(with: prefix) {
          var payload = start + prefix.count
          while payload < end && bytes[payload] == 32 { payload += 1 }
          if payload < end && !bytes[payload..<end].elementsEqual("[DONE]".utf8) {
            return data[(data.startIndex + payload)..<(data.startIndex + end)]
          }
        }
        end = start
      }
      throw failure
    }
  }

  static func parse(_ data: Data) throws -> Report {
    struct Reply: Decodable {
      struct Item: Decodable {
        struct Part: Decodable {
          let type: String
          let text: String?
        }
        let type: String
        let content: [Part]?
        let status: String?
        let call_id: String?
        let output: ReadOutput?
        struct ReadOutput: Decodable {
          let diagnostic: Bool
          init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            diagnostic = (try? value.decode(String.self)) != nil
          }
        }
      }
      let status: String
      let output: [Item]
    }
    struct Event: Decodable {
      let type: String
      let response: Reply?
    }
    let reply: Reply
    let decoder = JSONDecoder()
    if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 123,
      let object = try? decoder.decode(Reply.self, from: data)
    {
      reply = object
    } else {
      let last = try finalEvent(data)
      guard let event = try? decoder.decode(Event.self, from: last),
        event.type == "response.completed", let full = event.response
      else {
        throw Problem(
          ui(
            "流式分析未完成，未保留本次结果。请检查网络和用量。",
            "The stream was incomplete. No result was saved. Check your connection and API usage."))
      }
      reply = full
    }
    guard reply.status == "completed" else {
      throw Problem(
        ui(
          "分析没有完成。请检查用量或选取更短的片段。",
          "The analysis didn't finish. Check your usage or select a shorter clip."))
    }
    let parts = reply.output.filter { $0.type == "message" }.flatMap { $0.content ?? [] }
    guard !parts.contains(where: { $0.type == "refusal" }) else {
      throw Problem(
        ui("模型未能分析这段录像，试试其他片段。", "The model could not analyze this video. Try a different clip."))
    }
    let reads = reply.output.filter { $0.type == "video_read_call" && $0.status != "incomplete" }
    let failed = Set(
      reply.output.compactMap { item -> String? in
        guard item.type == "video_read_call_output",
          item.output?.diagnostic == true || item.status == "incomplete"
        else { return nil }
        return item.call_id
      })
    guard reads.contains(where: { !failed.contains($0.call_id ?? "") }) else {
      throw Problem(
        ui("未能确认模型读取过视频，本次结果未保存。", "Video processing could not be verified. No result was saved."))
    }
    let text = parts.filter { $0.type == "output_text" }.compactMap(\.text).joined()
    guard let report = try? JSONDecoder().decode(Report.self, from: Data(text.utf8)) else {
      throw Problem(ui("没有收到完整的逐拍数据。请尝试较短的片段。", "Shot data was incomplete. Try a shorter clip."))
    }
    return report
  }

  // A cancelled parent must not cancel the separate DELETE request.
  func analyze(clip: URL, seconds: Double, status: @escaping Status) async throws -> (Report, Bool)
  {
    try Task.checkCancellation()
    await status(.uploading)
    let id = try await upload(clip)
    let result: Result<Report, Error>
    do {
      try Task.checkCancellation()
      await status(.analyzing)
      var req = request("responses")
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
      req.httpBody = try Tennis.body(file: id, seconds: seconds, english: english)
      result = .success(try Self.parse(await send(req)))
    } catch { result = .failure(error) }

    await status(.cleaning)
    let removed = await Task.detached { () -> Bool in
      struct Deleted: Decodable { let deleted: Bool }
      guard let data = try? await send(request("files/" + id, method: "DELETE")) else {
        return false
      }
      return (try? JSONDecoder().decode(Deleted.self, from: data).deleted) == true
    }.value
    switch result {
    case .success(let report): return (report, removed)
    case .failure(let error):
      if !removed {
        throw Problem(
          error.localizedDescription
            + ui(
              " 云端删除未确认，文件已设置 1 小时过期。",
              " Could not confirm deletion. The upload was set to expire after one hour."),
          cleanupUnconfirmed: true)
      }
      throw error
    }
  }

  func run(_ media: Media, start: Double, end: Double, status: @escaping Status) async throws -> (
    Entry, Bool
  ) {
    let directory = try Scratch.create()
    defer { try? FileManager.default.removeItem(at: directory) }
    let duration = end - start
    await status(.preparing)
    // Ensure the file under the selected path has not been replaced since preview.
    let current = try await Media.inspect(media.url)
    guard current.digest == media.digest else {
      throw Problem(
        ui("视频已改变，请重新导入后再分析。", "The video has changed. Import it again before analyzing."))
    }
    let clip = try await media.prepare(directory, start: start, end: end)
    let peaks = (try? await Media.envelope(clip, duration: duration)) ?? []
    let (report, removed) = try await analyze(clip: clip, seconds: duration, status: status)
    try Task.checkCancellation()
    let rally = try Rally.from(report, duration: duration, offset: start, peaks: peaks)
    let entry = Entry(
      id: UUID().uuidString, path: media.url.path, digest: media.digest,
      created: Date(), duration: media.duration, rally: rally)
    return (entry, removed)
  }
}
