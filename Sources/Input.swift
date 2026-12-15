import AppKit
import ApplicationServices

func target(_ s: Shot, _ point: CGPoint? = nil) throws -> CGRect {
  try requireArmed()
  guard !readonly, AXIsProcessTrusted(), permitted(s.pid),
    NSWorkspace.shared.frontmostApplication?.processIdentifier == s.pid,
    let list = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [J]
  else { throw Failure("Need Accessibility and foreground target") }
  for item in list {
    guard let dict = item[kCGWindowBounds as String] as? NSDictionary,
      let rect = CGRect(dictionaryRepresentation: dict),
      let layer = item[kCGWindowLayer as String] as? Int, layer >= 0
    else { continue }
    if item[kCGWindowNumber as String] as? UInt32 == s.id,
      item[kCGWindowOwnerPID as String] as? Int32 == s.pid
    {
      guard rect.size == s.size else { throw Failure("Window resized, take a fresh screenshot") }
      return rect
    }
    if layer == 0 && item[kCGWindowOwnerPID as String] as? Int32 == s.pid {
      throw Failure("Different window focused")
    }
    if let p = point, rect.contains(p), (item[kCGWindowAlpha as String] as? Double ?? 1) > 0 {
      throw Failure("Point obscured")
    }
  }
  throw Failure("Window lost")
}
let keys: [String: UInt16] = [
  "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12,
  "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23,
  "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "enter": 36, "return": 36,
  "l": 37, "j": 38, "k": 40, "n": 45, "m": 46, "tab": 48, "space": 49, "backspace": 51, "esc": 53,
  "escape": 53, "delete": 117, "left": 123, "right": 124, "down": 125, "up": 126, "home": 115,
  "end": 119, "pageup": 116, "pagedown": 121,
]
let mods: [String: CGEventFlags] = [
  "cmd": .maskCommand, "command": .maskCommand, "ctrl": .maskControl, "control": .maskControl,
  "shift": .maskShift, "alt": .maskAlternate, "option": .maskAlternate,
]
func input(_ op: String, _ a: J, _ s: Shot, _ mode: Mode) throws {
  guard mode != .preview else { throw Failure("Preview cannot inject events") }
  let bg = mode == .background
  let rect = try bg ? backgroundRect(s) : target(s)
  var expected = CGEvent(source: nil)?.location
  if bg { _ = try axWindow(s, rect) }
  func post(_ event: CGEvent) {
    event.setIntegerValueField(.eventSourceUserData, value: 0x4D4350)
    if bg { event.postToPid(s.pid) } else { event.post(tap: .cghidEventTap) }
  }
  func verify(_ p: CGPoint? = nil) throws {
    if !bg, let old = expected, let now = CGEvent(source: nil)?.location,
      hypot(now.x - old.x, now.y - old.y) > 4
    {
      throw Failure("Pointer moved manually")
    }
    guard try (bg ? backgroundRect(s) : target(s, p)) == rect else { throw Failure("Window moved") }
  }
  if op == "type_text" || op == "press_keys" {
    if bg {
      if op == "type_text", let text = a["text"] as? String {
        try backgroundText(s, text, rect)
        return
      }
      guard let owner = axGet(AXUIElementCreateApplication(s.pid), kAXFocusedWindowAttribute),
        CFEqual(owner, try axWindow(s, rect))
      else { throw Failure("Wrong keyboard target") }
    }
    var element: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        AXUIElementCreateApplication(s.pid), kAXFocusedUIElementAttribute as CFString, &element)
        == .success, let el = element
    else { throw Failure("Cannot verify focused element") }
    var role: CFTypeRef?
    AXUIElementCopyAttributeValue(el as! AXUIElement, kAXSubroleAttribute as CFString, &role)
    if role as? String == "AXSecureTextField" { throw Failure("Secure field") }
    func key(_ code: UInt16, _ flags: CGEventFlags, _ chars: [UInt16]) throws {
      try verify()
      for down in [true, false] {
        guard let e = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down) else {
          throw Failure("Key creation failed")
        }
        e.flags = flags
        if !chars.isEmpty {
          e.keyboardSetUnicodeString(stringLength: chars.count, unicodeString: chars)
        }
        post(e)
      }
    }
    if op == "type_text" {
      guard let str = a["text"] as? String, !str.isEmpty, str.utf16.count <= 4096 else {
        throw Failure("Expected 1–4096 UTF16 units")
      }
      for c in str.unicodeScalars { try key(0, [], Array(String(c).utf16)) }
    } else {
      guard let seq = a["keys"] as? [String], let last = seq.last,
        let code = keys[last.lowercased()]
      else { throw Failure("Invalid key") }
      var flags = CGEventFlags()
      for m in seq.dropLast() {
        guard let f = mods[m.lowercased()] else { throw Failure("Unknown modifier") }
        flags.insert(f)
      }
      try key(code, flags, [])
    }
    return
  }
  let p = try s.point(int(a, "x"), int(a, "y"), rect.origin)
  try verify(p)
  let right = a["button"] as? String == "right"
  func mouse(_ type: CGEventType, _ pt: CGPoint, _ count: Int64 = 1) {
    let e = CGEvent(
      mouseEventSource: nil, mouseType: type, mouseCursorPosition: pt,
      mouseButton: right ? .right : .left)
    e?.setIntegerValueField(.mouseEventClickState, value: count)
    if let e {
      post(e)
      if !bg { expected = pt }
    }
  }
  switch op {
  case "move": mouse(.mouseMoved, p)
  case "click", "double_click":
    let times = op == "click" ? (a["count"] as? Int ?? 1) : 2
    guard (1...3).contains(times) else { throw Failure("Click count must be 1–3") }
    if bg && !right && times == 1, try backgroundPress(s, p, rect) { return }
    for n in 1...times {
      try verify(p)
      mouse(right ? .rightMouseDown : .leftMouseDown, p, Int64(n))
      mouse(right ? .rightMouseUp : .leftMouseUp, p, Int64(n))
      if n < times { usleep(55000) }
    }
  case "scroll":
    let n = try int(a, a["notches"] != nil ? "notches" : "amount")
    guard abs(n) <= 100 else { throw Failure("Scroll out of bounds") }
    let e = CGEvent(
      scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(n), wheel2: 0,
      wheel3: 0)
    e?.location = p
    if let e { post(e) }
  case "drag":
    let end = try s.point(int(a, "end_x"), int(a, "end_y"), rect.origin)
    var last = p
    mouse(.leftMouseDown, p)
    defer { mouse(.leftMouseUp, last) }
    for i in 1...24 {
      usleep(12000)
      let t = Double(i) / 24
      let next = CGPoint(x: p.x + (end.x - p.x) * t, y: p.y + (end.y - p.y) * t)
      if !bg, let cur = CGEvent(source: nil)?.location, hypot(cur.x - last.x, cur.y - last.y) > 4 {
        throw Failure("Pointer interrupted")
      }
      try verify(next)
      mouse(.leftMouseDragged, next)
      last = next
    }
  default: throw Failure("Unknown action")
  }
}

func focusWindow(_ a: J) async throws {
  guard !readonly, allow.isEmpty, AXIsProcessTrusted() else {
    throw Failure("Local Accessibility required")
  }
  let w = try await window(a)
  guard let pid = w.owningApplication?.processID,
    let app = NSRunningApplication(processIdentifier: pid)
  else { throw Failure("App lost") }
  let agent = AXUIElementCreateApplication(pid)
  var all: CFTypeRef?
  guard AXUIElementCopyAttributeValue(agent, kAXWindowsAttribute as CFString, &all) == .success,
    let list = all as? [AXUIElement]
  else { throw Failure("No accessible windows") }
  let matches = list.filter { item in
    var pos: CFTypeRef?
    var size: CFTypeRef?
    var p = CGPoint.zero
    var s = CGSize.zero
    AXUIElementCopyAttributeValue(item, kAXPositionAttribute as CFString, &pos)
    AXUIElementCopyAttributeValue(item, kAXSizeAttribute as CFString, &size)
    guard let pos, let size, CFGetTypeID(pos) == AXValueGetTypeID(),
      CFGetTypeID(size) == AXValueGetTypeID(),
      AXValueGetValue(pos as! AXValue, .cgPoint, &p), AXValueGetValue(size as! AXValue, .cgSize, &s)
    else { return false }
    return CGRect(origin: p, size: s) == w.frame
  }
  guard matches.count == 1 else { throw Failure("Cannot uniquely identify the window") }
  let fd = open(
    base.appendingPathComponent(".control.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
  guard fd >= 0 else { throw Failure("Control lock unavailable") }
  defer { Darwin.close(fd) }
  guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw Failure("Busy") }
  try requireArmed()
  guard app.activate(options: []),
    AXUIElementPerformAction(matches[0], kAXRaiseAction as CFString) == .success
  else { throw Failure("Focus request refused") }
}
