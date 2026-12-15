import Foundation

func matchLabel(_ label: String, _ rows: [J]) throws -> J? {
  func normalize(_ s: String) -> String {
    s.trimmingCharacters(in: .whitespacesAndNewlines).folding(
      options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "it_IT"))
  }
  let term = normalize(label)
  guard !term.isEmpty else { throw Failure("Empty label") }
  let hits = rows.filter {
    normalize($0["text"] as? String ?? "") == term && ($0["confidence"] as? Double ?? 0) >= 0.7
  }
  guard hits.count <= 1 else { throw Failure("Ambiguous text, select a smaller region") }
  return hits.first
}
extension Server {
  func labelAction(_ name: String, _ a: J) async throws -> [J] {
    guard let label = a["label"] as? String else { throw Failure("Expected label") }
    let gesture = a["gesture"] as? String ?? "click"
    guard ["move", "click", "double_click"].contains(gesture) else {
      throw Failure("Unsupported gesture")
    }
    let until = ContinuousClock.now.advanced(by: .seconds(name == "wait_for" ? 8 : 0))
    shot = nil
    let initial = try await window(a)
    repeat {
      let current = try await window(a)
      guard current.owningApplication?.processID == initial.owningApplication?.processID else {
        throw Failure("Target changed")
      }
      let s = try await grab(current, a)
      if let hit = try matchLabel(label, recognize(s)) {
        try active()
        if name == "act" {
          let fresh = try await window(a)
          guard fresh.frame == current.frame, fresh.owningApplication?.processID == s.pid else {
            throw Failure("Window changed")
          }
          let verify = try await grab(fresh, a)
          guard let second = try matchLabel(label, recognize(verify)),
            abs(try int(second, "x") - int(hit, "x")) <= 2,
            abs(try int(second, "y") - int(hit, "y")) <= 2
          else { throw Failure("Label moved") }
          shot = verify
          var args: J = ["x": try int(second, "x"), "y": try int(second, "y")]
          args["window"] = a["window"]
          if gesture == "click", let button = a["button"] as? String { args["button"] = button }
          return try await call(gesture, args)
        }
        shot = s
        return [msg(try json(hit))]
      }
      if name == "wait_for" { try await Task.sleep(nanoseconds: 350_000_000) }
    } while ContinuousClock.now < until
    throw Failure("No exact OCR match")
  }
}
