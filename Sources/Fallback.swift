import AppKit

// Stream only in memory. Never persist window contents in a temporary file.
func fallbackOCR(_ s: Shot) throws -> [J] {
  let process = Process()
  let input = Pipe()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/tesseract")
  process.arguments = ["stdin", "stdout", "-l", "eng", "--psm", "11", "tsv"]
  process.standardInput = input
  process.standardOutput = output
  process.standardError = FileHandle.nullDevice
  guard let png = NSBitmapImageRep(cgImage: s.image).representation(using: .png, properties: [:])
  else { throw Failure("Cannot encode OCR frame") }
  try process.run()
  try input.fileHandleForWriting.write(contentsOf: png)
  try input.fileHandleForWriting.close()
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus == 0 else { throw Failure("Tesseract unavailable") }
  var result = [J]()
  var prior = ""
  var words = [String]()
  var box = CGRect.null
  var confidence = 1.0
  func save() {
    if !words.isEmpty {
      result.append([
        "text": words.joined(separator: " "), "confidence": confidence, "x": Int(box.midX),
        "y": Int(box.midY), "engine": "tesseract",
      ])
    }
  }
  for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
    let v = line.split(separator: "\t", omittingEmptySubsequences: false)
    guard v.count == 12, v[0] == "5", let x = Int(v[6]), let y = Int(v[7]), let w = Int(v[8]),
      let h = Int(v[9]), let c = Double(v[10])
    else { continue }
    let key = v[1...4].joined(separator: ".")
    if key != prior {
      save()
      words = []
      box = .null
      confidence = 1
      prior = key
    }
    box = box.union(CGRect(x: x, y: y, width: w, height: h))
    words.append(String(v[11]))
    confidence = min(c / 100, confidence)
  }
  save()
  return result
}
