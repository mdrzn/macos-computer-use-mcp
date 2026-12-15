import AppKit

final class Dexter {
  var process: Process?
  private var requests: FileHandle?
  private var responses: FileHandle?
  var loadMillis = 0
  var inferenceMillis = 0.0
  var running: Bool { process?.isRunning == true }
  var state: J {
    [
      "phase": running ? "ready" : "idle", "backend": "Dexter-1 MLX", "load_ms": loadMillis,
      "last_inference_ms": inferenceMillis, "idle_seconds": 300,
    ]
  }
  func close() {
    try? requests?.close()
    if running { process?.terminate() }
    requests = nil
    responses = nil
    process = nil
  }
  deinit { close() }
  private func receive(_ timeout: Int32) throws -> J {
    guard let handle = responses else { throw Failure("No model process") }
    var fd = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
    guard poll(&fd, 1, timeout) > 0 else {
      close()
      throw Failure("Model timeout")
    }
    let data = handle.availableData
    guard !data.isEmpty, let obj = try JSONSerialization.jsonObject(with: data) as? J else {
      close()
      throw Failure("Dexter failed to start or stopped")
    }
    if let error = obj["error"] as? String { throw Failure(error) }
    return obj
  }
  func start() throws {
    if running { return }
    close()
    let p = Process()
    let i = Pipe()
    let o = Pipe()
    p.executableURL = base.appendingPathComponent(".refs/dexter/server/.venv/bin/python")
    p.arguments = [base.appendingPathComponent("model/worker.py").path]
    p.environment = [
      "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin:/opt/homebrew/bin",
      "TMPDIR": NSTemporaryDirectory(), "HF_HUB_OFFLINE": "1",
    ]
    p.standardInput = i
    p.standardOutput = o
    p.standardError = FileHandle.standardError
    try p.run()
    requests = i.fileHandleForWriting
    responses = o.fileHandleForReading
    process = p
    let hello = try receive(120000)
    guard hello["ready"] as? Bool == true else {
      close()
      throw Failure("Model not ready")
    }
    loadMillis = hello["load_ms"] as? Int ?? 0
  }
  func predict(_ shot: Shot, _ task: String, _ pos: [Double], _ timeout: Int32) throws -> J {
    guard running, let file = requests else { throw Failure("Call warmup first") }
    let req: J = ["jpeg": try jpeg(shot)["data"]!, "instruction": task, "position": pos]
    try file.write(contentsOf: Data((try json(req) + "\n").utf8))
    let value = try receive(timeout)
    inferenceMillis = value["ms"] as? Double ?? 0
    return value
  }
}
extension Server {
  func infer(_ a: J, execute: Bool) async throws -> [J] {
    guard let task = a["instruction"] as? String, !task.isEmpty, task.utf8.count <= 512,
      let id = a["window"] as? String
    else { throw Failure("Expected window and instruction") }
    let seconds = a["timeout_s"] as? Double ?? 15
    guard seconds >= 3, seconds <= 60 else { throw Failure("timeout_s outside 3–60") }
    let low = task.lowercased()
    var op = "move"
    if execute {
      if low.hasPrefix("double click ") || low.hasPrefix("double-click ") {
        op = "double_click"
      } else if low.hasPrefix("click ") || low.hasPrefix("right click ")
        || low.hasPrefix("right-click ")
      {
        op = "click"
      } else if low.hasPrefix("scroll up ") || low.hasPrefix("scroll down ") {
        op = "scroll"
      } else if !low.hasPrefix("move ") && !low.hasPrefix("hover ") {
        throw Failure(
          "Supported gestures: move, hover, click, double-click, right-click, scroll up/down")
      }
    }
    let w = try await window(a)
    let s = try await grab(w, [:])
    if execute && mode != .preview { _ = try mode == .background ? backgroundRect(s) : target(s) }
    let verbs = [
      "double-click ", "double click ", "right-click ", "right click ", "click ", "hover over ",
      "move to ", "hover ",
    ]
    if let prefix = verbs.first(where: { low.hasPrefix($0) }) {
      var label = String(task.dropFirst(prefix.count))
      if label.lowercased().hasPrefix("the ") { label = String(label.dropFirst(4)) }
      for suffix in [" button", " text", " label"] where label.lowercased().hasSuffix(suffix) {
        label = String(label.dropLast(suffix.count))
        break
      }
      label = label.trimmingCharacters(in: CharacterSet(charactersIn: " ’‘“”'\""))
      if let hit = try matchLabel(label, recognize(s)) {
        if execute {
          return try await labelAction(
            "act",
            [
              "window": id, "label": label, "gesture": op,
              "button": low.hasPrefix("right") ? "right" : "left",
            ])
        }
        shot = s
        var answer = hit
        answer["engine"] = "ocr"
        return [msg(try json(answer))]
      }
    }
    if execute && (op == "click" || op == "double_click") {
      throw Failure("No unique text target. Inspect predict and screenshot before a direct click.")
    }
    try model.start()
    let rect = w.frame
    let cursor = CGEvent(source: nil)?.location ?? .zero
    let pos =
      rect.contains(cursor)
      ? [(cursor.x - rect.minX) / rect.width, (cursor.y - rect.minY) / rect.height] : [0.5, 0.5]
    let value = try model.predict(s, task, pos.map { Double($0) }, Int32(seconds * 1000))
    try active()
    shot = s
    if !execute {
      var preview = value
      preview["engine"] = "dexter"
      return [msg(try json(preview))]
    }
    guard value["impossible"] as? Bool == false, let now = CGEvent(source: nil)?.location,
      hypot(now.x - cursor.x, now.y - cursor.y) < 3
    else { throw Failure("Model refused or pointer changed") }
    let x = try int(value, "x")
    let y = try int(value, "y")
    let fresh = try await window(a)
    guard fresh.frame == w.frame, fresh.owningApplication?.processID == s.pid else {
      throw Failure("Target changed")
    }
    let next = try await grab(fresh, [:])
    let area = CGRect(x: x - 32, y: y - 24, width: 64, height: 48)
    func patch(_ img: CGImage) -> Data? {
      guard let region = img.cropping(to: area) else { return nil }
      return NSBitmapImageRep(cgImage: region).representation(using: .png, properties: [:])
    }
    guard let first = patch(s.image), first == patch(next.image) else {
      throw Failure("Target pixels changed")
    }
    var args: J = ["window": id, "x": x, "y": y]
    if op == "scroll" { args["notches"] = low.hasPrefix("scroll up") ? 1 : -1 }
    if op == "click" && low.hasPrefix("right") { args["button"] = "right" }
    shot = next
    return try await call(op, args)
  }
}
