// SPDX-License-Identifier: AGPL-3.0-only
import AppKit
import ApplicationServices

enum Mode: String {
  case preview = "dry-run"
  case background, drive
}

func announce(_ mode: Mode, _ action: String) {
  DistributedNotificationCenter.default().postNotificationName(
    Notification.Name("io.github.mdrzn.mac-use.activity"), object: nil,
    userInfo: ["mode": mode.rawValue, "action": action], deliverImmediately: true)
}

func validateStep(_ a: J, _ s: Shot) throws {
  guard let op = a["op"] as? String, direct.contains(op) else { throw Failure("Unknown step") }
  var fields: Set<String> = ["op", "window"]
  if op == "type_text" {
    fields.insert("text")
    guard let value = a["text"] as? String, (1...4096).contains(value.utf16.count) else {
      throw Failure("Invalid text length")
    }
  } else if op == "press_keys" {
    fields.insert("keys")
    guard let seq = a["keys"] as? [String], let last = seq.last, keys[last.lowercased()] != nil,
      seq.dropLast().allSatisfy({ mods[$0.lowercased()] != nil })
    else { throw Failure("Invalid key combination") }
  } else {
    fields.formUnion(["x", "y"])
    _ = try s.point(int(a, "x"), int(a, "y"), .zero)
    if op == "drag" {
      fields.formUnion(["end_x", "end_y"])
      _ = try s.point(int(a, "end_x"), int(a, "end_y"), .zero)
    }
    if op == "click" || op == "double_click" {
      fields.insert("button")
      if let b = a["button"], !["left", "right"].contains(b as? String ?? "") {
        throw Failure("Invalid button")
      }
      if op == "click" {
        fields.insert("count")
        if a["count"] != nil, !(1...3).contains(try int(a, "count")) {
          throw Failure("Invalid count")
        }
      }
    }
    if op == "scroll" {
      fields.formUnion(["amount", "notches"])
      guard (a["amount"] == nil) != (a["notches"] == nil),
        abs(try int(a, a["amount"] == nil ? "notches" : "amount")) <= 100
      else { throw Failure("Expected one scroll amount") }
    }
  }
  guard Set(a.keys).isSubset(of: fields) else { throw Failure("Unexpected step field") }
  if let window = a["window"], window as? String != String(s.id) {
    throw Failure("Cross-window batch rejected")
  }
}

// No foreground fallback. Require a unique app window at the captured bounds.
func axGet(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(element, name as CFString, &value)
  return value
}
func axRect(_ item: AXUIElement) -> CGRect? {
  var p = CGPoint.zero
  var z = CGSize.zero
  guard let a = axGet(item, kAXPositionAttribute), let b = axGet(item, kAXSizeAttribute),
    CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID(),
    AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &z)
  else { return nil }
  return CGRect(origin: p, size: z)
}
func axWindow(_ s: Shot, _ rect: CGRect) throws -> AXUIElement {
  guard AXIsProcessTrusted(), permitted(s.pid) else { throw Failure("Accessibility required") }
  let app = AXUIElementCreateApplication(s.pid)
  AXUIElementSetMessagingTimeout(app, 0.3)
  let matches = (axGet(app, kAXWindowsAttribute) as? [AXUIElement] ?? []).filter {
    axRect($0) == rect
  }
  guard matches.count == 1, axGet(matches[0], kAXMinimizedAttribute) as? Bool != true else {
    throw Failure("Cannot uniquely match target window")
  }
  return matches[0]
}
func backgroundRect(_ s: Shot) throws -> CGRect {
  try requireArmed()
  guard !readonly, AXIsProcessTrusted(), permitted(s.pid),
    let list = CGWindowListCopyWindowInfo(
      [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [J],
    let top = list.first(where: {
      $0[kCGWindowOwnerPID as String] as? Int32 == s.pid
        && $0[kCGWindowLayer as String] as? Int == 0
    }),
    top[kCGWindowNumber as String] as? UInt32 == s.id,
    let raw = top[kCGWindowBounds as String] as? NSDictionary,
    let rect = CGRect(dictionaryRepresentation: raw), rect.size == s.size
  else {
    throw Failure("Background requires Accessibility and the app’s top visible window")
  }
  return rect
}
func backgroundPress(_ s: Shot, _ point: CGPoint, _ rect: CGRect) throws -> Bool {
  let win = try axWindow(s, rect)
  var hit: AXUIElement?
  let app = AXUIElementCreateApplication(s.pid)
  AXUIElementSetMessagingTimeout(app, 0.3)
  guard AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success,
    let el = hit,
    let owner = axGet(el, kAXWindowAttribute), CFEqual(owner, win), let frame = axRect(el),
    frame.contains(point),
    ["AXButton", "AXCheckBox", "AXRadioButton", "AXLink"].contains(
      axGet(el, kAXRoleAttribute) as? String ?? "")
  else { return false }
  guard try backgroundRect(s) == rect else { throw Failure("Window moved") }
  let result = AXUIElementPerformAction(el, kAXPressAction as CFString)
  if result == .actionUnsupported { return false }
  guard result == .success else {
    throw Failure("AXPress not confirmed. Check target before retrying.")
  }
  return true
}
func backgroundText(_ s: Shot, _ text: String, _ rect: CGRect) throws {
  let win = try axWindow(s, rect)
  let app = AXUIElementCreateApplication(s.pid)
  guard let ref = axGet(app, kAXFocusedUIElementAttribute),
    CFGetTypeID(ref) == AXUIElementGetTypeID()
  else { throw Failure("No focused text field in target app") }
  let field = ref as! AXUIElement
  guard let owner = axGet(field, kAXWindowAttribute), CFEqual(owner, win),
    ["AXTextField", "AXTextArea", "AXComboBox"].contains(
      axGet(field, kAXRoleAttribute) as? String ?? ""),
    axGet(field, kAXSubroleAttribute) as? String != "AXSecureTextField",
    try backgroundRect(s) == rect
  else { throw Failure("Background editing requires a non-secure target field") }
  guard
    AXUIElementSetAttributeValue(field, kAXSelectedTextAttribute as CFString, text as CFString)
      == .success
  else { throw Failure("App did not confirm insertion. No keystroke fallback.") }
}

func lease() -> String? {
  let url = base.appendingPathComponent(".armed")
  guard
    let date = try? url.resourceValues(forKeys: [.contentModificationDateKey])
      .contentModificationDate,
    (-4...0).contains(date.timeIntervalSinceNow),
    let key = try? String(contentsOf: url, encoding: .utf8), UUID(uuidString: key) != nil
  else { return nil }
  return key
}
var sessionLease: String?
func requireArmed() throws {
  try active()
  guard let key = lease(), key == sessionLease else {
    throw Failure("Enable input locally and select a mode again")
  }
}
func voiceInstruction() throws -> String {
  let src = base.appendingPathComponent(".voice")
  let dest = base.appendingPathComponent(".voice-" + UUID().uuidString)
  guard env["MACUSE_REMOTE"] != "1", !readonly, rename(src.path, dest.path) == 0 else {
    throw Failure("Record and approve an instruction in Mac Use first")
  }
  defer { try? FileManager.default.removeItem(at: dest) }
  let values = try dest.resourceValues(forKeys: [
    .isRegularFileKey, .contentModificationDateKey, .isSymbolicLinkKey,
  ])
  guard values.isRegularFile == true, values.isSymbolicLink != true,
    let date = values.contentModificationDate, (-60...0).contains(date.timeIntervalSinceNow)
  else { throw Failure("Voice instruction expired") }
  return try String(contentsOf: dest, encoding: .utf8)
}
