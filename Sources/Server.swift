import AppKit
import ApplicationServices

func json(_ x: Any) throws -> String {
  String(
    decoding: try JSONSerialization.data(
      withJSONObject: x, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
}
func msg(_ s: String) -> J { ["type": "text", "text": s] }
let direct = ["move", "click", "double_click", "scroll", "drag", "type_text", "press_keys"]
func tools() -> [J] {
  var list = [J]()
  func add(_ name: String, _ desc: String, _ fields: String = "", _ optional: String = "") {
    let req = fields.split(separator: " ").map(String.init)
    var props = J()
    for k in req + optional.split(separator: " ").map(String.init) {
      var field: J = ["type": "string"]
      switch k {
      case "x", "y", "end_x", "end_y", "notches", "count", "amount": field = ["type": "integer"]
      case "timeout_s": field = ["type": "number"]
      case "mode": field["enum"] = ["dry-run", "background", "drive"]
      case "button": field["enum"] = ["left", "right"]
      case "region":
        field = ["type": "array", "items": ["type": "integer"], "minItems": 4, "maxItems": 4]
      case "keys": field = ["type": "array", "items": ["type": "string"], "minItems": 1]
      case "steps":
        field = [
          "type": "array", "minItems": 1, "maxItems": 12,
          "items": [
            "type": "object", "required": ["op"],
            "properties": ["op": ["type": "string", "enum": direct]],
          ],
        ]
      default: break
      }
      props[k] = field
    }
    list.append([
      "name": name, "description": desc,
      "inputSchema": [
        "type": "object", "properties": props, "required": req, "additionalProperties": false,
      ] as J,
    ])
  }
  add("status", "Check permissions, pause state and active features.")
  add("windows", "List permitted visible window IDs without focusing them.")
  add(
    "screenshot",
    "Get a window image. Optional region [left,top,width,height] in full returned image pixels. Subsequent coordinates use the most recent image.",
    "window", "region")
  add("ocr", "Read text and center points in the last screenshot.", "window")
  add("inspect", "Read labeled controls in the captured window with Accessibility.", "window")
  add(
    "find", "Find a unique exact visible text label with fresh OCR. Sets the latest screenshot.",
    "window label", "region")
  add("wait_for", "Wait up to eight seconds for a unique visible label.", "window label", "region")
  if !readonly {
    add(
      "set_mode",
      "Choose dry-run (default), background (only the target process) or drive (physical desktop). Only enable real input with user consent.",
      "mode")
    if env["MACUSE_REMOTE"] != "1" {
      add(
        "voice_instruction",
        "Read one locally approved voice instruction. Never starts recording or executes commands.")
    }
    add("warmup", "Load local Dexter-1 MLX. First load may exceed 30 seconds.")
    add("close", "Unload this session’s local model.")
    add(
      "predict", "Locate via exact OCR or preview Dexter prediction. Does not send input.",
      "window instruction", "timeout_s")
    if allow.isEmpty && env["MACUSE_REMOTE"] != "1" {
      add(
        "focus",
        "Request foreground focus for a unique local window, then take a fresh screenshot.",
        "window")
    }
    add(
      "act",
      "Use an exact label or short English instruction. Clicks require a unique text match. MLX can move or scroll.",
      "window", "label gesture region instruction timeout_s")
    for name in direct.prefix(3) {
      add(
        name, "Use the most recent screenshot in the chosen mode.", "window x y",
        name == "move" ? "" : (name == "click" ? "button count" : "button"))
    }
    add("drag", "Drag left mouse button.", "window x y end_x end_y")
    add("scroll", "Scroll lines, positive up.", "window x y", "notches amount")
    add("type_text", "Send Unicode to the focused control.", "window text")
    add("press_keys", "Chord, e.g. [cmd,a] or [enter].", "window keys")
    add(
      "batch",
      "Up to 12 direct steps with op and arguments. No rollback. Returns final screenshot.",
      "window steps")
  }
  return list
}
func inspect(_ s: Shot) throws -> [J] {
  guard let rect = try windowBounds(s), rect.size == s.size else { throw Failure("Window changed") }
  let win = try axWindow(s, rect)
  let get = axGet
  var result = [J]()
  var count = 0
  let deadline = Date().addingTimeInterval(2)
  func visit(_ e: AXUIElement, _ depth: Int) {
    guard depth < 16, count < 400, Date() < deadline else { return }
    count += 1
    if get(e, kAXSubroleAttribute) as? String == "AXSecureTextField" { return }
    let title =
      (get(e, kAXTitleAttribute) as? String) ?? (get(e, kAXDescriptionAttribute) as? String) ?? ""
    if !title.isEmpty {
      result.append([
        "role": get(e, kAXRoleAttribute) as? String ?? "", "title": String(title.prefix(256)),
      ])
    }
    for child in (get(e, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(100) {
      visit(child, depth + 1)
    }
  }
  visit(win, 0)
  try active()
  return result
}
func windowBounds(_ s: Shot) throws -> CGRect? {
  guard let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, s.id) as? [J],
    let first = list.first, first[kCGWindowOwnerPID as String] as? Int32 == s.pid,
    first[kCGWindowIsOnscreen as String] as? Bool == true,
    let bounds = first[kCGWindowBounds as String] as? NSDictionary
  else { return nil }
  return CGRect(dictionaryRepresentation: bounds)
}
final class Server {
  let model = Dexter()
  var mode = Mode.preview
  var previousMs = 0
  var shot: Shot?
  func call(_ name: String, _ a: J) async throws -> [J] {
    let start = ProcessInfo.processInfo.systemUptime
    defer { previousMs = Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
    guard let spec = tools().first(where: { $0["name"] as? String == name }),
      let schema = spec["inputSchema"] as? J, let props = schema["properties"] as? J,
      Set(a.keys).isSubset(of: Set(props.keys)),
      Set(schema["required"] as? [String] ?? []).isSubset(of: Set(a.keys))
    else { throw Failure("Unavailable tool or invalid arguments") }
    if name == "status" {
      return [
        msg(
          try json(
            [
              "screen": CGPreflightScreenCaptureAccess(), "accessibility": AXIsProcessTrusted(),
              "readOnly": readonly, "paused": FileManager.default.fileExists(atPath: pause),
              "armed": lease() != nil, "previousCallMs": previousMs, "desktop": "main",
              "mode": mode.rawValue, "model": model.state,
            ] as J))
      ]
    }
    if name == "close" {
      model.close()
      return [msg("Model stopped")]
    }
    try active()
    if name != "set_mode" { announce(mode, name) }
    if name == "set_mode" {
      guard let value = Mode(rawValue: a["mode"] as? String ?? "") else {
        throw Failure("Invalid mode")
      }
      if value != .preview {
        guard AXIsProcessTrusted() else { throw Failure("Enable Accessibility first") }
        guard let key = lease() else {
          throw Failure("Enable real input in the local Mac Use menu first")
        }
        sessionLease = key
      }
      mode = value
      shot = nil
      announce(mode, name)
      return [msg("Mode: " + mode.rawValue + ". Capture the target again.")]
    }
    if name == "voice_instruction" { return [msg(try voiceInstruction())] }
    if name == "warmup" {
      try model.start()
      return [msg(try json(model.state))]
    }
    if name == "predict" || (name == "act" && a["instruction"] != nil) {
      guard a["label"] == nil && a["gesture"] == nil && a["region"] == nil else {
        throw Failure("Use either OCR label or instruction")
      }
      return try await infer(a, execute: name == "act")
    }
    if ["find", "act", "wait_for"].contains(name) { return try await labelAction(name, a) }
    if name == "focus" {
      shot = nil
      if mode == .preview {
        _ = try await window(a)
        return [msg("Dry-run: would request focus")]
      }
      guard mode == .drive else { throw Failure("Focus requires drive mode") }
      try requireArmed()
      try await focusWindow(a)
      return [msg("Focus requested. Verify with screenshot.")]
    }
    if name == "windows" {
      let rows: [J] = try await windows().map { w in
        [
          "window": String(w.windowID), "app": w.owningApplication?.applicationName ?? "",
          "bundle": w.owningApplication?.bundleIdentifier ?? "", "title": w.title ?? "",
          "width": w.frame.width, "height": w.frame.height,
        ]
      }
      return [msg(try json(rows))]
    }
    if name == "screenshot" {
      shot = nil
      let s = try await grab(window(a), a)
      let image = try jpeg(s)
      shot = s
      return [image]
    }
    guard let s = shot, a["window"] as? String == String(s.id), permitted(s.pid) else {
      throw Failure("Take a fresh screenshot first")
    }
    if name == "ocr" { return [msg(try json(recognize(s)))] }
    if name == "inspect" { return [msg(try json(inspect(s)))] }
    let steps = name == "batch" ? a["steps"] as? [J] ?? [] : [a.merging(["op": name]) { $1 }]
    guard (1...12).contains(steps.count),
      steps.allSatisfy({ direct.contains($0["op"] as? String ?? "") })
    else { throw Failure("Invalid steps") }
    for step in steps { try validateStep(step, s) }
    if mode == .preview {
      let plan = steps.map { step in step.filter { !["text", "keys"].contains($0.key) } }
      return [msg(try json(["mode": "dry-run", "executed": false, "steps": plan] as J))]
    }
    try requireArmed()
    let fd = open(
      base.appendingPathComponent(".control.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw Failure("Cannot create lock") }
    defer { Darwin.close(fd) }
    guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw Failure("Busy") }
    for (i, step) in steps.enumerated() {
      do {
        try requireArmed()
        try input(step["op"] as! String, step, s, mode)
      } catch {
        shot = nil
        throw Failure("Step \(i+1) interrupted, earlier effects may remain. \(error)")
      }
    }
    if ["batch", "click", "double_click", "drag", "move", "scroll"].contains(name) {
      shot = nil
      try await Task.sleep(nanoseconds: 100_000_000)
      let w = try await window(a)
      guard w.owningApplication?.processID == s.pid else {
        throw Failure("Actions executed, target changed")
      }
      let next = try await grab(w, [:])
      shot = next
      return [try jpeg(next)]
    }
    return [msg("Input posted. Verify result before continuing.")]
  }
  func reply(_ r: J) async -> J? {
    guard let id = r["id"] else { return nil }
    var out: J = ["id": id, "jsonrpc": "2.0"]
    let p = r["params"] as? J ?? [:]
    switch r["method"] as? String {
    case "initialize":
      let ver = p["protocolVersion"] as? String ?? ""
      out["result"] =
        [
          "protocolVersion": ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"].contains(ver)
            ? ver : "2025-11-25", "serverInfo": ["name": "mac-use", "version": "0.3.0"],
          "capabilities": ["tools": J()],
        ] as J
    case "ping": out["result"] = J()
    case "tools/list": out["result"] = ["tools": tools()]
    case "tools/call":
      do {
        out["result"] = [
          "content": try await call(p["name"] as? String ?? "", p["arguments"] as? J ?? [:])
        ]
      } catch {
        out["result"] = ["isError": true, "content": [msg(String(describing: error))]] as J
      }
    default: out["error"] = ["code": -32601, "message": "Method not found"] as J
    }
    return out
  }
}
@main struct Main {
  static func main() async {
    if CommandLine.arguments.contains("--selftest") {
      do {
        let good: J = ["text": "Caffè", "confidence": 0.94]
        let unique = try matchLabel("CAFFE", [good])
        let weak = try matchLabel("Caffè", [["text": "Caffè", "confidence": 0.5]])
        guard unique != nil, weak == nil else { throw Failure("match failure") }
        do {
          _ = try matchLabel("caffe", [good, good])
          exit(1)
        } catch {}
        print("OCR selection OK")
        try fixture()
        return
      } catch {
        print(error)
        exit(1)
      }
    }
    if CommandLine.arguments.contains("--permissions") {
      _ = CGRequestScreenCaptureAccess()
      _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
      return
    }
    _ = NSApplication.shared
    signal(SIGPIPE, SIG_IGN)
    let server = Server()
    while let line = readLine() {
      do {
        guard let req = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? J else {
          throw Failure("Invalid request")
        }
        if let res = await server.reply(req) {
          print(try json(res))
          fflush(stdout)
        }
      } catch {
        print(#"{"jsonrpc":"2.0","id":null,"error":{"code":-32700,"message":"Parse error"}}"#)
        fflush(stdout)
      }
    }
  }
}
