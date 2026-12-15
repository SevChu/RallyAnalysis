import AVFoundation
import Foundation

actor Stub: Transport {
  enum Mode { case valid, fail, refused, slow, noCleanup }
  let mode: Mode
  private(set) var requests: [String] = []
  init(_ mode: Mode = .valid) { self.mode = mode }

  static let fixture = #"""
    {"playerA":"林越","playerB":"陈澄","lineups":[{"rally":1,"near":"A"},{"rally":2,"near":"B"}],
     "note":"测试回合 <img src=x>","shots":[
      {"t":0.15,"side":"far","hand":"FH","kind":"防守","speed":119,"source":"estimate","rally":1,"confidence":"high",
       "hit":{"x":-3,"y":25,"z":1.1},"bounce":{"t":0.95,"point":{"x":1,"y":2,"z":0.03}},"end":null},
      {"t":1.35,"side":"near","hand":"BH","kind":"进攻","speed":null,"source":"unknown","rally":1,"confidence":"medium",
       "hit":{"x":1.5,"y":-1,"z":0.8},"bounce":null,"end":{"t":2.04,"point":{"x":3,"y":19,"z":0.7}}},
      {"t":3.5,"side":"near","hand":"UN","kind":"待定","speed":null,"source":"unknown","rally":2,"confidence":"low",
       "hit":null,"bounce":null,"end":null}]}
    """#
  func call(_ request: URLRequest, body: URL?) async throws -> (Data, Int) {
    precondition(request.url!.host == "api.openai.com")
    precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer offline-test")
    let name = request.httpMethod! + " " + request.url!.path
    requests.append(name)
    switch name {
    case "POST /v1/files":
      let file = try Data(contentsOf: body!, options: .mappedIfSafe)
      let head = String(decoding: file.prefix(550), as: UTF8.self)
      precondition(
        head.contains("user_data") && head.contains("expires_after[seconds]")
          && head.contains("3600"))
      precondition(head.contains("rally.mp4") && !head.contains("ScreenRecording"))
      precondition(file.range(of: Data("ftyp".utf8)) != nil)
      return (Data(#"{"id":"file-demo"}"#.utf8), 200)
    case "POST /v1/responses":
      let obj = try JSONSerialization.jsonObject(with: request.httpBody!) as! [String: Any]
      let text = String(decoding: request.httpBody!, as: UTF8.self)
      precondition(obj["model"] as? String == "gpt-6.3-astra" && obj["store"] as? Bool == false)
      for field in ["input_video_reference", "file-demo", "video_read", "json_schema", "strict",
                    "playerA", "playerB", "lineups"] {
        precondition(text.contains(field))
      }
      precondition(obj["stream"] as? Bool == true)
      precondition(request.value(forHTTPHeaderField: "Accept")=="text/event-stream")
      if mode == .fail { return (Data(), 401) }
      if mode == .slow { try await Task.sleep(for: .seconds(20)) }
      let part =
        mode == .refused ? ["type": "refusal"] : ["type": "output_text", "text": Self.fixture]
      let output: [[String: Any]] = [
        ["type": "video_read_call"], ["type": "video_read_call_output"],
        ["type": "message", "content": [part]],
      ]
      let event: [String: Any] = [
        "type": "response.completed", "response": ["status":"completed","output":output] as [String:Any]
      ]
      var body = Data("event: response.created\ndata: {}\n\nevent: response.completed\ndata: ".utf8)
      body.append(try JSONSerialization.data(withJSONObject:event))
      body.append(Data("\r\n\r\ndata: [DONE]\r\n\r\n".utf8))
      return (body,200)
    case "DELETE /v1/files/file-demo":
      if mode == .noCleanup { return (Data(), 503) }
      return (Data(#"{"deleted":true}"#.utf8), 200)
    default: fatalError("Unexpected network call")
    }
  }
}
