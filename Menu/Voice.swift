import AVFoundation
import AppKit

extension Menu: AVAudioRecorderDelegate {
  func notice(_ title: String) {
    let a = NSAlert()
    a.messageText = title
    a.runModal()
  }
  @objc func record() {
    guard !paused, !busy else { return }
    if let recorder {
      recorder.stop()
      return
    }
    guard FileManager.default.isExecutableFile(atPath: file(".refs/voice/.venv/bin/python").path)
    else {
      notice("Installa Cohere con voice/install.sh")
      return
    }
    generation = UUID()
    let token = generation
    AVCaptureDevice.requestAccess(for: .audio) { ok in
      DispatchQueue.main.async {
        guard token == self.generation, !self.paused else { return }
        guard ok else {
          self.notice("Microfono non autorizzato")
          return
        }
        do {
          let url = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString + ".wav")
          let r = try AVAudioRecorder(
            url: url,
            settings: [
              AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
              AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            ])
          r.delegate = self
          guard r.record(forDuration: 15) else {
            r.deleteRecording()
            self.notice("Microfono non disponibile")
            return
          }
          self.recorder = r
          self.update()
        } catch { NSAlert(error: error).runModal() }
      }
    }
  }
  func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully ok: Bool) {
    let url = r.url
    guard r === recorder, ok, !paused else {
      try? FileManager.default.removeItem(at: url)
      if r === recorder { recorder = nil }
      return
    }
    recorder = nil
    busy = true
    update()
    let token = generation
    let process = Process()
    let pipe = Pipe()
    process.executableURL = file(".refs/voice/.venv/bin/python")
    process.arguments = [file("voice/transcribe.py").path, url.path, "it"]
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    DispatchQueue.global().async {
      var result = ""
      do {
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if process.terminationStatus == 0 {
          result = String(decoding: data, as: UTF8.self).trimmingCharacters(
            in: .whitespacesAndNewlines)
        }
      } catch {}
      try? FileManager.default.removeItem(at: url)
      let text = result
      DispatchQueue.main.async {
        defer {
          self.busy = false
          self.update()
        }
        guard token == self.generation, !self.paused else { return }
        guard !text.isEmpty else {
          self.notice("Trascrizione non riuscita")
          return
        }
        let a = NSAlert()
        a.messageText = "Condividere con il primo client MCP locale che la richiede entro 60 s?"
        a.informativeText = text + "\n\nIl client potrebbe inviarla al suo modello online."
        a.addButton(withTitle: "Annulla")
        a.addButton(withTitle: "Condividi")
        guard a.runModal() == .alertSecondButtonReturn, token == self.generation, !self.paused
        else { return }
        let temp = self.file(".voice-" + UUID().uuidString)
        guard
          FileManager.default.createFile(
            atPath: temp.path, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600]),
          rename(temp.path, self.file(".voice").path) == 0
        else {
          try? FileManager.default.removeItem(at: temp)
          self.notice("Condivisione non riuscita")
          return
        }
      }
    }
  }
}
