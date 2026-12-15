import AppKit
import ApplicationServices
import ScreenCaptureKit
import Vision

typealias J = [String: Any]
struct Failure: Error, CustomStringConvertible {
  let description: String
  init(_ reason: String) { description = reason }
}
func int(_ obj: J, _ key: String) throws -> Int {
  guard let num = obj[key] as? NSNumber, CFGetTypeID(num) != CFBooleanGetTypeID(),
    let value = obj[key] as? Int, abs(Double(value)) < 1_000_000
  else {
    throw Failure("Invalid " + key)
  }
  return value
}
struct Shot {
  let id: CGWindowID, pid: pid_t, size: CGSize, crop: CGRect, pixels: CGSize, image: CGImage
  func point(_ x: Int, _ y: Int, _ origin: CGPoint) throws -> CGPoint {
    guard x >= 0, y >= 0, Double(x) < pixels.width, Double(y) < pixels.height else {
      throw Failure("Outside screenshot")
    }
    return .init(
      x: origin.x + crop.minX + (Double(x) + 0.5) * crop.width / pixels.width,
      y: origin.y + crop.minY + (Double(y) + 0.5) * crop.height / pixels.height)
  }
}
let base = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
  .resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
let pause = base.appendingPathComponent("PAUSED").path
let env = ProcessInfo.processInfo.environment
let readonly = env["MACUSE_READONLY"] == "1"
let allow = Set((env["MACUSE_APPS"] ?? "").split(separator: ",").map(String.init))
func active() throws {
  if FileManager.default.fileExists(atPath: pause) { throw Failure("Paused locally") }
  guard let session = CGSessionCopyCurrentDictionary() as? J,
    session["CGSSessionScreenIsLocked"] as? Bool != true,
    session["kCGSSessionOnConsoleKey"] as? Bool == true
  else { throw Failure("No unlocked console") }
}
func permitted(_ pid: pid_t) -> Bool {
  guard let app = NSRunningApplication(processIdentifier: pid), let bid = app.bundleIdentifier,
    !["com.apple.loginwindow", "com.apple.SecurityAgent", "com.apple.systempreferences"].contains(
      bid)
  else { return false }
  return allow.isEmpty || allow.contains(bid)
}
func windows() async throws -> [SCWindow] {
  try active()
  guard CGPreflightScreenCaptureAccess() else {
    throw Failure("Screen Recording permission required")
  }
  return try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
    .windows.filter {
      $0.windowLayer == 0 && $0.frame.width > 1 && $0.frame.height > 1
        && permitted($0.owningApplication?.processID ?? -1)
    }
}
func window(_ a: J) async throws -> SCWindow {
  guard let id = UInt32(String(describing: a["window"] ?? "")),
    let w = try await windows().first(where: { $0.windowID == id })
  else { throw Failure("Window unavailable or denied") }
  return w
}
func grab(_ w: SCWindow, _ a: J) async throws -> Shot {
  let filter = SCContentFilter(desktopIndependentWindow: w)
  let cfg = SCStreamConfiguration()
  cfg.showsCursor = false
  cfg.ignoreShadowsSingleWindow = true
  let size = w.frame.size
  let scale = min(Double(filter.pointPixelScale), 1568 / max(size.width, size.height))
  cfg.width = max(1, Int(size.width * scale))
  cfg.height = max(1, Int(size.height * scale))
  var img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
  let full = CGRect(x: 0, y: 0, width: img.width, height: img.height)
  var crop = CGRect(origin: .zero, size: size)
  if let val = a["region"] {
    guard let v = val as? [Int], v.count == 4, v.allSatisfy({ $0 >= 0 && $0 <= 1568 }), v[2] > 0,
      v[3] > 0
    else { throw Failure("Invalid region") }
    let r = CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
    guard full.contains(r), let part = img.cropping(to: r) else {
      throw Failure("Region outside image")
    }
    img = part
    crop = r.applying(.init(scaleX: size.width / full.width, y: size.height / full.height))
  }
  try active()
  guard let pid = w.owningApplication?.processID, permitted(pid) else {
    throw Failure("Target lost")
  }
  return Shot(
    id: w.windowID, pid: pid, size: size, crop: crop,
    pixels: .init(width: img.width, height: img.height), image: img)
}
func jpeg(_ s: Shot) throws -> J {
  guard
    let data = NSBitmapImageRep(cgImage: s.image).representation(
      using: .jpeg, properties: [.compressionFactor: 0.88])
  else { throw Failure("JPEG failed") }
  return ["type": "image", "mimeType": "image/jpeg", "data": data.base64EncodedString()]
}
func recognize(_ s: Shot) throws -> [J] {
  let r = VNRecognizeTextRequest()
  r.recognitionLanguages = ["it-IT", "en-US"]
  do {
    try VNImageRequestHandler(cgImage: s.image).perform([r])
  } catch {
    return try fallbackOCR(s)
  }
  return (r.results ?? []).compactMap { obs -> J? in
    guard let candidate = obs.topCandidates(1).first else { return nil }
    return [
      "text": candidate.string, "confidence": Double(candidate.confidence),
      "x": Int(obs.boundingBox.midX * s.pixels.width),
      "y": Int((1 - obs.boundingBox.midY) * s.pixels.height),
    ]
  }
}
