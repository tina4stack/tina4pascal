// tina4-icon-tool: app-icon images for every platform, with macOS's own
// frameworks (no ImageMagick). Built once by the CLI into $TINA4_HOME/bin, and
// compiled on the fly by branding/make-icon.sh.
//
//   square <src> <out.png> <crop%> <size>   centre-crop, resize, flatten onto white (opaque)
//   round  <src> <out.png> <size>           circle-masked (Android round launcher)
//   mac    <src> <out.png>                  macOS shape: art in a rounded square with
//                                           a transparent margin (Big Sur grid, 824/1024)
//   icns   <src> <out.icns>                 .icns at every size; an opaque square source
//                                           gets the macOS shape first, a shaped one is kept
//   ico    <src> <out.ico>                  Windows .ico, 256 down to 16
//   diff   <a> <b>                          mean colour difference 0-255 at 64² (release check)
import AppKit
import ImageIO
import UniformTypeIdentifiers

func die(_ m: String) -> Never { fputs("icon-tool: \(m)\n", stderr); exit(1) }
func load(_ p: String) -> CGImage {
  guard let i = NSImage(contentsOfFile: p), let c = i.cgImage(forProposedRect: nil, context: nil, hints: nil)
  else { die("cannot read \(p)") }
  return c
}
func canvas(_ n: Int, opaque: Bool = false) -> CGContext {
  let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)!
  c.interpolationQuality = .high
  return c
}
func save(_ img: CGImage, _ p: String) {
  guard let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: p) as CFURL, UTType.png.identifier as CFString, 1, nil)
  else { die("cannot write \(p)") }
  CGImageDestinationAddImage(d, img, nil); if !CGImageDestinationFinalize(d) { die("cannot write \(p)") }
}
func scaled(_ img: CGImage, _ n: Int) -> CGImage {
  let c = canvas(n); c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n)); return c.makeImage()!
}
// any pixel see-through → the source is already shaped (keep its shape)
func hasTransparency(_ img: CGImage) -> Bool {
  let n = 128, c = canvas(n); c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
  let px = c.data!.bindMemory(to: UInt8.self, capacity: c.bytesPerRow * n)
  for y in 0..<n { for x in 0..<n where px[y * c.bytesPerRow + x * 4 + 3] < 250 { return true } }
  return false
}
func macShape(_ img: CGImage) -> CGImage {
  let n = 1024, inset: CGFloat = 100, side: CGFloat = 824, r: CGFloat = 185
  let c = canvas(n)
  let rect = CGRect(x: inset, y: inset, width: side, height: side)
  c.saveGState()
  c.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: CGColor(gray: 0, alpha: 0.30))
  c.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
  c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fillPath()
  c.restoreGState()
  c.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)); c.clip()
  c.draw(img, in: rect)
  return c.makeImage()!
}

let a = CommandLine.arguments
guard a.count >= 4 else { die("usage: square|round|mac|icns|ico <src> <out> …") }
let src = load(a[2]), out = a[3]
switch a[1] {
case "square":
  guard a.count >= 6, let pct = Double(a[4]), let n = Int(a[5]) else { die("square <src> <out> <crop%> <size>") }
  let w = Double(src.width) * pct / 100, h = Double(src.height) * pct / 100
  guard let crop = src.cropping(to: CGRect(x: (Double(src.width) - w) / 2, y: (Double(src.height) - h) / 2,
                                           width: w, height: h)) else { die("crop failed") }
  let c = canvas(n, opaque: true)
  c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
  c.draw(crop, in: CGRect(x: 0, y: 0, width: n, height: n)); save(c.makeImage()!, out)
case "round":
  let n = a.count >= 5 ? Int(a[4]) ?? 1024 : 1024, c = canvas(n)
  c.addEllipse(in: CGRect(x: 0, y: 0, width: n, height: n)); c.clip()
  c.draw(src, in: CGRect(x: 0, y: 0, width: n, height: n)); save(c.makeImage()!, out)
case "mac":
  save(hasTransparency(src) ? scaled(src, 1024) : macShape(src), out)
case "icns":
  let art = hasTransparency(src) ? scaled(src, 1024) : macShape(src)
  let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("tina4-\(getpid()).iconset")
  try? FileManager.default.removeItem(at: set)
  try! FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
  for s in [16, 32, 128, 256, 512] {
    save(scaled(art, s), set.appendingPathComponent("icon_\(s)x\(s).png").path)
    save(scaled(art, s * 2), set.appendingPathComponent("icon_\(s)x\(s)@2x.png").path)
  }
  let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
  p.arguments = ["-c", "icns", set.path, "-o", out]
  try! p.run(); p.waitUntilExit(); try? FileManager.default.removeItem(at: set)
  if p.terminationStatus != 0 { die("iconutil failed") }
case "ico":
  let sizes = [256, 128, 64, 48, 32, 16]
  guard let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: out) as CFURL,
                                                "com.microsoft.ico" as CFString, sizes.count, nil)
  else { die("cannot write \(out)") }
  for s in sizes { CGImageDestinationAddImage(d, scaled(src, s), nil) }
  if !CGImageDestinationFinalize(d) { die("cannot write \(out)") }
case "diff":                                     // diff <a> <b> → mean |a-b| 0-255 at 64², RGB on white
  func px(_ img: CGImage) -> [UInt8] {
    let n = 64, c = canvas(n, opaque: true)
    c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
    c.draw(img, in: CGRect(x: 0, y: 0, width: n, height: n))
    let p = c.data!.bindMemory(to: UInt8.self, capacity: c.bytesPerRow * n)
    var o = [UInt8](); for y in 0..<n { for x in 0..<n { for k in 0..<3 { o.append(p[y * c.bytesPerRow + x * 4 + k]) } } }
    return o
  }
  let p = px(src), q = px(load(out)); var s = 0.0
  for i in 0..<p.count { s += abs(Double(p[i]) - Double(q[i])) }
  print(String(format: "%.1f", s / Double(p.count)))
default: die("unknown mode \(a[1])")
}
