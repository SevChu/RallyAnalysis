import Foundation

struct Problem: LocalizedError, Sendable {
  let text: String
  let cleanupUnconfirmed: Bool
  init(_ text: String, cleanupUnconfirmed: Bool = false) {
    self.text = text
    self.cleanupUnconfirmed = cleanupUnconfirmed
  }
  var errorDescription: String? { text }
}

struct Point: Codable, Sendable {
  let x, y, z: Double
  var valid: Bool { abs(x) <= 16 && (-15...39).contains(y) && (0...16).contains(z) }
  var array: [Double] { [x, y, z] }
}
struct Mark: Codable, Sendable {
  let t: Double
  let point: Point
}
struct Observation: Codable, Sendable {
  let t: Double
  let side, hand, kind: String
  let speed: Int?
  let source: String
  let hit: Point?
  let bounce, end: Mark?
  let confidence: String
  let rally: Int
}
// A and B identify the same two people for the entire clip. Side stays camera-relative.
struct Lineup: Codable, Sendable {
  let rally: Int
  let near: String?
}
struct Report: Codable, Sendable {
  let playerA, playerB: String?
  let lineups: [Lineup]?
  let near, far: String?  // Names from 2.0 reports only.
  let note: String
  let shots: [Observation]
}

struct Segment: Codable, Sendable {
  let t, until: Double
  let start, end: [Double]
  let drag, gravity: Double

  init(_ a: Mark, _ b: Mark) {
    t = a.t
    until = b.t
    start = a.point.array
    end = b.point.array
    drag = min(0.8, max(0.01, 0.019 * hypot(end[0] - start[0], end[1] - start[1])))
    gravity = 10.5
  }
}
struct Shot: Codable, Sendable {
  let t: Double
  let hand, kind: String
  let v: Int?
  let segments: [Segment]
  var r: Int?  // Physical end (0 near, 1 far), never a player ID.
  var bounced: Bool?
  var source: String?
  var confidence: String?
  var rally: Int?
}
struct Rally: Codable, Sendable {
  let total: Double
  let shots: [Shot]
  let peaks: [Int]
  var radar: Int?
  var names: [String]?
  var lineups: [Lineup]?
  var note: String?
  var offset: Double?

  static func from(_ report: Report, duration: Double, offset: Double, peaks: [Int]) throws -> Rally
  {
    let input = report.shots
    guard !input.isEmpty else {
      throw Problem(
        ui(
          "没有识别出可确认的击球。请换用球场和击球动作更清晰的片段。",
          "No shots could be confirmed. Try a clip with a clearer view of the court and players."))
    }
    var shots = [Shot]()
    for (i, item) in input.enumerated() {
      guard item.t >= 0, item.t < duration,
        item.t - (shots.last?.t ?? -1) >= 0.08,
        ["near", "far"].contains(item.side), item.rally > 0,
        item.rally >= (shots.last?.rally ?? 1),
        ["SV", "FH", "BH", "VO", "SM", "UN"].contains(item.hand),
        ["发球", "防守", "相持", "进攻", "失误", "制胜分", "待定"].contains(item.kind)
      else {
        throw Problem(
          ui(
            "第 \(i+1) 拍的时间或类别无效。请缩短片段重试，已保存的回放不会受影响。",
            "Shot \(i+1) has an invalid time or type. Try a shorter clip. Existing replays are unaffected."
          ))
      }
      let next = i + 1 < input.count ? input[i + 1] : nil
      let boundary = min(duration, next?.t ?? duration)
      let limit = min(boundary, item.t + 5)
      var segments: [Segment] = []
      var bounced = false
      // A missing observation is a gap, never a fabricated bounce or a path across cuts.
      if let hit = item.hit, hit.valid {
        var from = Mark(t: item.t, point: hit)
        if let b = item.bounce, b.t > item.t + 0.03, b.t <= limit, b.point.valid, b.point.z <= 0.2 {
          let ground = Mark(t: b.t, point: Point(x: b.point.x, y: b.point.y, z: 0.033))
          segments.append(Segment(from, ground))
          from = ground
          bounced = true
        }
        var end = item.end
        if end == nil, let next, next.rally == item.rally, next.side != item.side,
          let contact = next.hit, next.t <= limit, !["失误", "制胜分"].contains(item.kind)
        {
          end = Mark(t: next.t, point: contact)
        }
        if let e = end, e.point.valid, e.t > from.t + 0.015, e.t <= limit {
          segments.append(Segment(from, e))
        }
      }
      let speed = item.speed.flatMap {
        (1...300).contains($0) && ["radar", "estimate"].contains(item.source) ? $0 : nil
      }
      shots.append(
        Shot(
          t: item.t, hand: item.hand, kind: item.kind, v: speed, segments: segments,
          r: item.side == "near" ? 0 : 1, bounced: bounced,
          source: speed == nil ? "unknown" : item.source,
          confidence: item.confidence, rally: item.rally))
    }
    func label(_ value: String?, _ fallback: String) -> String {
      let s = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return s.isEmpty ? fallback : String(s.prefix(24))
    }
    let legacy = report.lineups == nil && report.playerA == nil && report.playerB == nil
    var names = [
      label(legacy ? report.near : report.playerA, "球员 A"),
      label(legacy ? report.far : report.playerB, "球员 B"),
    ]
    if names[0].caseInsensitiveCompare(names[1]) == .orderedSame {
      names = ["球员 A", "球员 B"]
    }
    // Join by rally ID, never by array index. Missing or conflicting evidence
    // must not shift a later exchange or silently copy the previous mapping.
    let groups = Dictionary(grouping: report.lineups ?? [], by: \.rally)
    var lineups = [Lineup]()
    for shot in input where shot.rally != lineups.last?.rally {
      let records = groups[shot.rally] ?? []
      let near = records.count == 1 ? records[0].near : nil
      let confirmed = near == "A" || near == "B" ? near : nil
      lineups.append(Lineup(rally: shot.rally, near: legacy && lineups.isEmpty ? "A" : confirmed))
    }
    let radar = shots.first { $0.hand == "SV" && $0.source == "radar" }?.v
    return Rally(
      total: duration, shots: shots, peaks: peaks, radar: radar, names: names, lineups: lineups,
      note: String(report.note.prefix(500)), offset: offset)
  }
}

struct Entry: Sendable {
  let id: String
  var path: String
  let digest: String
  let created: Date
  let duration: Double
  let rally: Rally
  var outcome: String?
  var nearOverrides: [String: String]?

  mutating func setNear(_ value: String, for number: Int) throws {
    guard ["A", "B", "unknown", "auto"].contains(value),
      rally.shots.contains(where: { $0.rally == number })
    else { throw Problem(ui("无效的回合或球员。", "Invalid rally or player.")) }
    var edits = nearOverrides ?? [:]
    edits[String(number)] = value == "auto" ? nil : value
    nearOverrides = edits.isEmpty ? nil : edits
  }

  var url: URL { URL(fileURLWithPath: path) }
}
