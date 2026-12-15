import Foundation

// Exercise production HTTP requests only against an ephemeral, loopback-only mock.
struct Loopback: Transport {
  let port: Int
  func call(_ request: URLRequest, body: URL?) async throws -> (Data, Int) {
    var local = request
    local.url = URL(string: "http://127.0.0.1:\(port)" + request.url!.path)!
    return try await HTTPS().call(local, body: body)
  }
}

@main struct LoopbackChecks {
  static func main() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(
      path: "testrally-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let clip = folder.appending(path: "sample.mp4")
    try Data("test-data".utf8).write(to: clip)
    let client = Cloud(
      key: "local-placeholder", transport: Loopback(port: Int(CommandLine.arguments[1])!))
    let (report, removed) = try await client.analyze(clip: clip, seconds: 4.5) { print($0) }
    precondition(removed && report.note == "ok")
    print("URLSession loopback transport OK")
  }
}
