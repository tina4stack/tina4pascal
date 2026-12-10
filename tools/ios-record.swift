// Tina4 Record (tina4-ios-record): record an iPhone/iPad screen over USB (the route QuickTime
// uses), for iOS versions whose CoreDevice has no screen-record capability.
// Built once by `tina4pascal record ios` into $TINA4_HOME/bin/Tina4Record.app:
// an app bundle, not a bare tool, because macOS asks for Camera permission
// (which covers a USB device's screen) only on behalf of an app that declares
// NSCameraUsageDescription, and a tool inherits whatever launched it.
//
//   tina4-ios-record --out file.mp4 [--duration N] [--stop-file path] [--device id] [--status file]
//   tina4-ios-record --list
//
// The device's screen appears as an external MUXED capture device once
// CoreMediaIO screen-capture devices are allowed. The iPhone's camera
// (Continuity Camera) is also listed, as VIDEO only: picking it records the
// room instead of the screen, so selection requires muxed + "iOS Device".
// Exit codes: 0 saved · 2 no device · 3 camera permission · 4 recording failed
import AVFoundation
import CoreMediaIO
import Foundation

setbuf(stdout, nil); setbuf(stderr, nil)
var out = "", duration = 0.0, stopFile = "", want = "", statusFile = "", list = false
// launched through `open`, the exit code is lost: it is also written to --status
func quit(_ code: Int32) -> Never {
  if !statusFile.isEmpty { try? "\(code)\n".write(toFile: statusFile, atomically: true, encoding: .utf8) }
  exit(code)
}
func fail(_ code: Int32, _ msg: String) -> Never { fputs(msg + "\n", stderr); quit(code) }
var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
  let a = args.removeFirst()
  switch a {
  case "--out": out = args.isEmpty ? "" : args.removeFirst()
  case "--duration": duration = Double(args.isEmpty ? "0" : args.removeFirst()) ?? 0
  case "--stop-file": stopFile = args.isEmpty ? "" : args.removeFirst()
  case "--device": want = args.isEmpty ? "" : args.removeFirst()
  case "--status": statusFile = args.isEmpty ? "" : args.removeFirst()
  case "--list": list = true
  default: fail(1, "unknown argument \(a)")
  }
}

// allow screen-capture devices (an attached iPhone's screen) to be published
var prop = CMIOObjectPropertyAddress(
  mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyAllowScreenCaptureDevices),
  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
var allow: UInt32 = 1
CMIOObjectSetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &prop, 0, nil,
                          UInt32(MemoryLayout<UInt32>.size), &allow)

func screens() -> [AVCaptureDevice] {
  AVCaptureDevice.DiscoverySession(deviceTypes: [.external], mediaType: .muxed, position: .unspecified)
    .devices.filter { $0.modelID == "iOS Device" }
}
func matches(_ d: AVCaptureDevice) -> Bool {
  want.isEmpty || d.uniqueID == want || d.localizedName == want
}

// the device is published asynchronously: give it up to 10 s
var device: AVCaptureDevice?
let deadline = Date().addingTimeInterval(10)
while device == nil && Date() < deadline {
  RunLoop.main.run(until: Date().addingTimeInterval(0.5))
  device = screens().first(where: matches)
}

if list {
  for d in screens() { print("\(d.uniqueID)\t\(d.localizedName)") }
  quit(0)
}
guard !out.isEmpty else { fail(1, "--out file.mp4 is required") }
guard let dev = device else {
  if want.isEmpty { fail(2, "no iPhone/iPad screen found: connect it with a USB cable, unlock it and tap Trust") }
  fail(2, "device '\(want)' not found; attached: " + screens().map { $0.localizedName + " " + $0.uniqueID }.joined(separator: ", "))
}

// recording a device over USB counts as camera access to macOS
switch AVCaptureDevice.authorizationStatus(for: .video) {
case .authorized: break
case .notDetermined:
  let sem = DispatchSemaphore(value: 0); var granted = false
  AVCaptureDevice.requestAccess(for: .video) { granted = $0; sem.signal() }
  while sem.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
  if !granted { fail(3, "camera access denied: allow it in System Settings > Privacy & Security > Camera") }
default:
  fail(3, "camera access denied: allow it in System Settings > Privacy & Security > Camera")
}

let session = AVCaptureSession()
do { session.addInput(try AVCaptureDeviceInput(device: dev)) } catch { fail(4, "cannot open \(dev.localizedName): \(error.localizedDescription)") }
// video frames only: taking the sound makes the phone offer a "headphones?" dialog
let frames = AVCaptureVideoDataOutput()
frames.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
frames.alwaysDiscardsLateVideoFrames = false
guard session.canAddOutput(frames) else { fail(4, "cannot record from \(dev.localizedName)") }
session.addOutput(frames)

let dest = URL(fileURLWithPath: out)
try? FileManager.default.removeItem(at: dest)

// The device sends a frame only when its screen changes. Each frame is written
// with its own time, and the last one is repeated at the stop time, so a still
// screen keeps its full length instead of collapsing to a few frames.
final class Writer: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
  let q = DispatchQueue(label: "tina4.record")
  var writer: AVAssetWriter?, input: AVAssetWriterInput?, adaptor: AVAssetWriterInputPixelBufferAdaptor?
  var startedAt: Date?            // wall time of the first picture: --duration counts from it
  var last: CVPixelBuffer?, first = CMTime.invalid, lastTime = CMTime.invalid, stopping = false, frames = 0
  func captureOutput(_ o: AVCaptureOutput, didOutput sb: CMSampleBuffer, from c: AVCaptureConnection) {
    guard !stopping, let px = CMSampleBufferGetImageBuffer(sb) else { return }
    let t = CMSampleBufferGetPresentationTimeStamp(sb)
    if writer == nil {
      let w = CVPixelBufferGetWidth(px), h = CVPixelBufferGetHeight(px)
      guard let wr = try? AVAssetWriter(outputURL: dest, fileType: .mp4) else { return }
      let inp = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: w, AVVideoHeightKey: h])
      inp.expectsMediaDataInRealTime = true
      let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: inp, sourcePixelBufferAttributes: nil)
      wr.add(inp); wr.startWriting(); wr.startSession(atSourceTime: t)
      writer = wr; input = inp; adaptor = ad; first = t
      DispatchQueue.main.async { self.startedAt = Date() }
    }
    if lastTime.isValid && CMTimeCompare(t, lastTime) <= 0 { return }
    if input?.isReadyForMoreMediaData == true, adaptor?.append(px, withPresentationTime: t) == true {
      last = px; lastTime = t; frames += 1
    }
  }
  // the clock the capture stamps frames with
  func now() -> CMTime { CMClockGetTime(session.synchronizationClock ?? CMClockGetHostTimeClock()) }
  func finish() -> Never {
    let sem = DispatchSemaphore(value: 0)
    q.async {
      self.stopping = true
      guard let wr = self.writer, let inp = self.input else { fail(4, "recording failed: the device sent no picture (is it unlocked?)") }
      var end = self.now()
      if CMTimeCompare(end, self.lastTime) <= 0 { end = CMTimeAdd(self.lastTime, CMTime(value: 1, timescale: 30)) }
      if let px = self.last {
        var tries = 0
        while !inp.isReadyForMoreMediaData && tries < 100 { usleep(10_000); tries += 1 }
        _ = self.adaptor?.append(px, withPresentationTime: end)
      }
      inp.markAsFinished(); wr.endSession(atSourceTime: end)
      wr.finishWriting { sem.signal() }
    }
    sem.wait()
    session.stopRunning()
    guard writer?.status == .completed else {
      try? FileManager.default.removeItem(at: dest)
      fail(4, "recording failed: \(writer?.error?.localizedDescription ?? "unknown")")
    }
    print("saved \(dest.path)")
    quit(0)
  }
}
let rec = Writer()
frames.setSampleBufferDelegate(rec, queue: rec.q)
session.startRunning()
print("recording \(dev.localizedName)" + (duration > 0 ? " for \(Int(duration)) s" : " (stop: Ctrl+C or tina4pascal record stop)"))

// stop on: duration, SIGINT/SIGTERM, or the stop file
var stopRequested = false
func requestStop() {
  guard !stopRequested else { return }
  stopRequested = true
  DispatchQueue.global().async { rec.finish() }
}
signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
var sources: [DispatchSourceSignal] = []
for s in [SIGINT, SIGTERM] {
  let src = DispatchSource.makeSignalSource(signal: s, queue: .main)
  src.setEventHandler { requestStop() }
  src.resume(); sources.append(src)
}
Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
  if duration > 0, let t0 = rec.startedAt, Date().timeIntervalSince(t0) >= duration { requestStop() }
  if !stopFile.isEmpty && FileManager.default.fileExists(atPath: stopFile) { requestStop() }
}
RunLoop.main.run()
