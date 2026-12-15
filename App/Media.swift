import AVFoundation
import CryptoKit
import Foundation

struct Media: Sendable {
  let url: URL
  let duration: Double
  let digest: String
  let hasAudio: Bool
  let bytes: Int
  static let maxBytes = 512_000_000

  static func inspect(_ file: URL) async throws -> Media {
    let url = file.standardizedFileURL.resolvingSymlinksInPath()
    guard url.isFileURL, ["mov", "mp4", "m4v"].contains(url.pathExtension.lowercased()),
      let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0
    else {
      throw Problem(ui("请选择本机的 MOV、MP4 或 M4V 视频。", "Choose a local MOV, MP4 or M4V video."))
    }
    let asset = AVURLAsset(url: url)
    let seconds = try await asset.load(.duration).seconds
    guard seconds.isFinite, seconds > 0, try await asset.load(.isPlayable),
      try await !asset.loadTracks(withMediaType: .video).isEmpty
    else {
      throw Problem(
        ui(
          "系统无法播放此视频，请导出为 H.264 或 HEVC 的 MP4 再试。",
          "This Mac can't play the video. Export it as an H.264 or HEVC MP4 and try again."))
    }
    let hasAudio = try await !asset.loadTracks(withMediaType: .audio).isEmpty
    let fileHandle = try FileHandle(forReadingFrom: url)
    defer { try? fileHandle.close() }
    var hash = SHA256()
    while let data = try fileHandle.read(upToCount: 1 << 20), !data.isEmpty {
      try Task.checkCancellation()
      hash.update(data: data)
    }
    return Media(
      url: url, duration: seconds,
      digest: hash.finalize().map { String(format: "%02x", $0) }.joined(),
      hasAudio: hasAudio, bytes: size)
  }

  func prepare(_ directory: URL, start: Double, end: Double) async throws -> URL {
    guard start >= 0, end <= duration + 0.001, end > start else {
      throw Problem(ui("请检查片段起止时间。", "Check the clip's start and end times."))
    }
    let full = start == 0 && end >= duration - 0.001
    if full && bytes > Self.maxBytes {
      throw Problem(
        ui(
          "原片超过单文件 512 MB 上限。请在分析窗口选取较短的片段。",
          "The video exceeds the 512 MB file limit. Select a shorter clip in Cloud Analysis."))
    }
    let asset = AVURLAsset(url: url)
    // Decode and re-encode a selection so frames outside the range aren't included as preroll.
    let presets =
      full
      ? [AVAssetExportPresetPassthrough, AVAssetExportPresetHighestQuality]
      : [AVAssetExportPresetHighestQuality]
    for (i, preset) in presets.enumerated() {
      try Task.checkCancellation()
      guard let session = AVAssetExportSession(asset: asset, presetName: preset),
        session.supportedFileTypes.contains(.mp4)
      else { continue }
      let dest = directory.appending(path: "clip-\(i).mp4")
      session.metadata = []
      session.metadataItemFilter = .forSharing()
      if !full {
        session.timeRange = CMTimeRange(
          start: CMTime(seconds: start, preferredTimescale: 60000),
          end: CMTime(seconds: end, preferredTimescale: 60000))
      }
      do { try await session.export(to: dest, as: .mp4) } catch {
        try Task.checkCancellation()
        if preset == AVAssetExportPresetPassthrough { continue }
        throw Problem(
          ui(
            "无法生成 MP4 片段。请确认磁盘空间，或将视频转换为 H.264 后重试。",
            "Could not create the MP4 clip. Check your disk space or convert the video to H.264 and try again."
          ))
      }
      guard let count = try dest.resourceValues(forKeys: [.fileSizeKey]).fileSize, count > 0,
        count <= Self.maxBytes
      else {
        throw Problem(
          ui("所选片段超过 512 MB，请缩短分析范围。", "The clip exceeds 512 MB. Choose a shorter range."))
      }
      return dest
    }
    throw Problem(
      ui(
        "此格式无法导出为 MP4，请先将视频转换为 H.264。",
        "This format can't be exported as MP4. Convert the video to H.264 first."))
  }

  // Only retain the display envelope. No decoded audio or video frame cache.
  static func envelope(_ url: URL, duration: Double) async throws -> [Int] {
    let asset = AVURLAsset(url: url)
    guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
    let output = AVAssetReaderTrackOutput(
      track: track,
      outputSettings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 1, AVSampleRateKey: 12000.0,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false,
      ])
    let reader = try AVAssetReader(asset: asset)
    guard reader.canAdd(output) else { return [] }
    reader.add(output)
    guard reader.startReading() else { return [] }
    let count = Int(min(2000, max(100, duration * 70)))
    var levels = [Double](repeating: 0, count: count)
    while let sample = output.copyNextSampleBuffer(),
      let block = CMSampleBufferGetDataBuffer(sample)
    {
      try Task.checkCancellation()
      let t = CMSampleBufferGetPresentationTimeStamp(sample).seconds
      guard t.isFinite else { continue }
      let n = CMBlockBufferGetDataLength(block) / 2
      var wave = [Int16](repeating: 0, count: n)
      guard n > 0,
        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: n * 2, destination: &wave) == 0
      else { continue }
      for j in wave.indices {
        let f = (t + Double(j) / 12000) / duration
        if f >= 0, f < 1 {
          let k = Int(f * Double(count))
          levels[k] = max(levels[k], abs(Double(wave[j])))
        }
      }
    }
    let peak = levels.max() ?? 0
    guard peak > 0, reader.status == .completed else { return [] }
    return levels.map { Int((99 * pow($0 / peak, 0.64)).rounded()) }
  }
}
