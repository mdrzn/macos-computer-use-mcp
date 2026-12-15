import AVFoundation
import AppKit

final class Menu: NSObject, NSApplicationDelegate {
  let root = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
  func file(_ name: String) -> URL { root.appendingPathComponent(name) }
  var paused: Bool { FileManager.default.fileExists(atPath: file("PAUSED").path) }
  var status: NSStatusItem!
  var toggle, arm, voice, esc: NSMenuItem!
  var recorder: AVAudioRecorder?
  var busy = false
  var generation = UUID()
  var until = Date.distantPast, activityUntil = Date.distantPast
  var key = UUID().uuidString, activity = ""
  var previous = -10.0
  var monitors = [Any]()
  var listening: Bool { CGPreflightListenEventAccess() || AXIsProcessTrusted() }
  func applicationDidFinishLaunching(_ notification: Notification) {
    status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menu = NSMenu()
    menu.autoenablesItems = false
    func add(_ action: Selector) -> NSMenuItem {
      let item = menu.addItem(withTitle: "", action: action, keyEquivalent: "")
      item.target = self
      return item
    }
    toggle = add(#selector(change))
    arm = add(#selector(enable))
    esc = add(#selector(request))
    voice = add(#selector(record))
    add(#selector(folder)).title = "Apri cartella"
    add(#selector(stop)).title = "Pausa ed esci"
    status.menu = menu
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(show(_:)),
      name: Notification.Name("io.github.mdrzn.mac-use.activity"), object: nil)
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: .keyDown, handler: { [weak self] e in self?.check(e) })
    {
      monitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: .keyDown,
      handler: { [weak self] e in
        self?.check(e)
        return e
      })
    {
      monitors.append(local)
    }
    update()
    RunLoop.main.add(
      Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in self?.update() }, forMode: .common
    )
  }
  @objc func show(_ n: Notification) {
    guard let m = n.userInfo?["mode"] as? String, ["drive", "background", "dry-run"].contains(m),
      let a = n.userInfo?["action"] as? String,
      a.range(of: "^[a-z_]{1,20}$", options: .regularExpression) != nil
    else { return }
    activity = m + " · " + a
    activityUntil = Date().addingTimeInterval(1.5)
    update()
  }
  func check(_ e: NSEvent) {
    guard e.keyCode == 53, !e.isARepeat,
      e.cgEvent?.getIntegerValueField(.eventSourceUserData) != 0x4D4350
    else { return }
    if e.timestamp - previous < 1 && !paused { change() }
    previous = e.timestamp
  }
  @objc func request() {
    _ = CGRequestListenEventAccess()
    update()
  }
  @objc func enable() {
    guard !paused else { return }
    key = UUID().uuidString
    until = until > Date() ? .distantPast : Date().addingTimeInterval(900)
    update()
  }
  func update() {
    let fm = FileManager.default
    if paused {
      until = .distantPast
      generation = UUID()
      recorder?.stop()
      recorder?.deleteRecording()
      recorder = nil
    }
    let ticket = file(".armed")
    if until > Date() {
      do { try Data(key.utf8).write(to: ticket, options: .atomic) } catch { until = .distantPast }
    }
    let live = until > Date()
    if !live { try? fm.removeItem(at: ticket) }
    let transcript = file(".voice")
    if paused
      || ((try? transcript.resourceValues(forKeys: [.contentModificationDateKey])
        .contentModificationDate?.timeIntervalSinceNow) ?? -61) < -60
    {
      try? fm.removeItem(at: transcript)
    }
    status.button?.title =
      paused
      ? "MCP ⏸"
      : (recorder != nil
        ? "MCP 🎙" : (live ? "MCP ●" : "MCP") + (activityUntil > Date() ? " " + activity : ""))
    toggle.title = paused ? "Riattiva" : "Pausa tutti i client"
    arm.title =
      live
      ? "Disabilita input · " + String(Int(ceil(until.timeIntervalSinceNow / 60))) + " min"
      : "Abilita input per tutti i client · 15 min"
    arm.isEnabled = !paused
    esc.title = listening ? "Esc × 2 · pausa" : "Abilita Esc × 2 (riapri dopo il permesso)"
    esc.isEnabled = !listening
    voice.title =
      recorder != nil
      ? "Termina registrazione" : (busy ? "Trascrizione…" : "Registra istruzione · 15 s")
    voice.isEnabled = !paused && !busy
  }
  @objc func folder() { NSWorkspace.shared.open(root) }
  @objc func change() {
    do {
      if paused {
        try FileManager.default.removeItem(at: file("PAUSED"))
      } else {
        until = .distantPast
        try Data().write(to: file("PAUSED"))
      }
    } catch { NSAlert(error: error).runModal() }
    update()
  }
  @objc func stop() {
    if !paused { change() }
    if paused { NSApp.terminate(nil) }
  }
}
let app = NSApplication.shared
let delegate = Menu()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
