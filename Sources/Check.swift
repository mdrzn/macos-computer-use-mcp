import AppKit
import CoreText

func fixture() throws {
  guard
    let ctx = CGContext(
      data: nil, width: 640, height: 240, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  else { throw Failure("No bitmap") }
  ctx.setFillColor(CGColor(gray: 1, alpha: 1))
  ctx.fill(CGRect(x: 0, y: 0, width: 640, height: 240))
  let label = NSAttributedString(
    string: "Salva documento",
    attributes: [.font: CTFontCreateWithName("Helvetica" as CFString, 48, nil)])
  ctx.textPosition = CGPoint(x: 75, y: 100)
  CTLineDraw(CTLineCreateWithAttributedString(label), ctx)
  guard let img = ctx.makeImage() else { throw Failure("Image creation failed") }
  let s = Shot(
    id: 1, pid: 1, size: CGSize(width: 750, height: 500),
    crop: CGRect(x: 25, y: 50, width: 320, height: 120), pixels: CGSize(width: 640, height: 240),
    image: img)
  let p = try s.point(0, 0, CGPoint(x: -800, y: 25))
  guard p == CGPoint(x: -774.75, y: 75.25), (try? s.point(640, 0, .zero)) == nil,
    try jpeg(s)["mimeType"] as? String == "image/jpeg"
  else { throw Failure("Geometry or JPEG") }
  print("Retina crop, negative origin, bounds, JPEG OK")
  if CommandLine.arguments.contains("--vision") {
    let result = try recognize(s)
    guard try matchLabel("Salva documento", result) != nil else {
      throw Failure("OCR fixture failed")
    }
    print("OCR OK", result)
  }
}
