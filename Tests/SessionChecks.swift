import Foundation

// Real AVFoundation export and waveform, local-only HTTP stub. No credentials.
@main struct SessionChecks {
  static func jobs() throws -> Set<String> {
    if !FileManager.default.fileExists(atPath: Scratch.root.path) { return [] }
    return Set(try FileManager.default.contentsOfDirectory(atPath: Scratch.root.path))
  }

  static func main() async throws {
    let movie = try await Media.inspect(URL(fileURLWithPath: CommandLine.arguments[1]))
    let originalJobs = try jobs()
    for mode: Stub.Mode in [.valid, .fail, .slow] {
      let stub = Stub(mode)
      let client = Cloud(key: "offline-test", transport: stub)
      let task = Task {
        try await client.run(movie, start: 0, end: movie.duration) { _ in }
      }
      if mode == .slow {
        while await stub.requests.count < 2 {
          try await Task.sleep(for: .milliseconds(20))
        }
        let active = try jobs().subtracting(originalJobs)
        precondition(active.count == 1)
        task.cancel()
      }
      do {
        let (entry, removed) = try await task.value
        precondition(mode == .valid && removed && entry.rally.shots.count == 3)
      } catch {
        if mode == .slow { precondition(error is CancellationError) }
        else if mode == .fail { precondition(error.localizedDescription.contains("401")) }
        else { throw error }
      }
      let remaining = try jobs()
      precondition(remaining.subtracting(originalJobs).isEmpty)
      let calls = await stub.requests
      precondition(calls.last == "DELETE /v1/files/file-demo")
      print(mode, "job removed after real export and simulated network")
    }
    let source = try await Media.inspect(movie.url)
    precondition(source.digest == movie.digest)
    print("Input unchanged")
  }
}
