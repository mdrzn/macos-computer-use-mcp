import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let win = NSWindow(
  contentRect: .init(x: 0, y: 0, width: 520, height: 240), styleMask: [.titled, .closable],
  backing: .buffered, defer: false)
win.title = "Mac Use • Test"
win.center()
let field = NSTextField(frame: .init(x: 30, y: 40, width: 460, height: 40))
field.font = .systemFont(ofSize: 22)
let label = NSTextField(labelWithString: "Salva documento")
label.font = .systemFont(ofSize: 30)
label.frame = NSRect(x: 50, y: 140, width: 400, height: 50)
final class Probe: NSObject {
  @objc func pressed() {
    print(NSApp.isActive ? "activated" : "background")
    fflush(stdout)
  }
}
let probe = Probe()
let button = NSButton(title: "Confirm", target: probe, action: #selector(Probe.pressed))
button.frame = NSRect(x: 160, y: 90, width: 180, height: 42)
win.contentView!.addSubview(button)
win.contentView!.addSubview(label)
win.contentView!.addSubview(field)
win.makeKeyAndOrderFront(nil)
win.makeFirstResponder(field)
if CommandLine.arguments.contains("--input") { app.activate(ignoringOtherApps: true) }
Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in
  if field.stringValue == "Mac Use 42" {
    print("verified")
    fflush(stdout)
    app.terminate(nil)
  }
}
Timer.scheduledTimer(withTimeInterval: 35, repeats: false) { _ in app.terminate(nil) }
app.run()
