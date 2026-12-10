// Image checks for the CLI tests (test_icons.sh, test_android_billing.sh).
//   corners <img>        → "<min corner brightness 0-255> <any see-through pixel 0|1>"
//   diff <a> <b>         → mean absolute difference 0-255 at 64x64
//   alpha <img>          → fraction of fully transparent pixels
//   solid <out> r g b    → a 1024² opaque square of one colour
import AppKit
func load(_ p: String) -> CGImage {
  guard let i = NSImage(contentsOfFile: p), let c = i.cgImage(forProposedRect: nil, context: nil, hints: nil)
  else { print("-1 -1"); exit(0) }
  return c
}
func pixels(_ c: CGImage, _ n: Int) -> [UInt8] {
  var px = [UInt8](repeating: 0, count: n * n * 4)
  let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.interpolationQuality = .high
  ctx.draw(c, in: CGRect(x: 0, y: 0, width: n, height: n)); return px
}
let a = CommandLine.arguments
switch a[1] {
case "corners":
  let c = load(a[2]); let n = 100, px = pixels(c, n)
  var mn = 255.0
  for (x0, y0) in [(2, 2), (2, n - 6), (n - 6, 2), (n - 6, n - 6)] {
    var s = 0.0
    for y in y0..<(y0 + 4) { for x in x0..<(x0 + 4) { let i = (y * n + x) * 4
      s += Double(px[i]) + Double(px[i + 1]) + Double(px[i + 2]) } }
    mn = min(mn, s / 48)
  }
  var see = 0; for i in stride(from: 3, to: px.count, by: 4) where px[i] < 250 { see = 1; break }
  print(String(format: "%.0f %d", mn, see))
case "diff":
  let p = pixels(load(a[2]), 64), q = pixels(load(a[3]), 64)
  var s = 0.0; for i in 0..<p.count where i % 4 != 3 { s += abs(Double(p[i]) - Double(q[i])) }
  print(String(format: "%.1f", s / Double(64 * 64 * 3)))
case "alpha":
  let px = pixels(load(a[2]), 100); var t = 0
  for i in stride(from: 3, to: px.count, by: 4) where px[i] == 0 { t += 1 }
  print(String(format: "%.2f", Double(t) / 10000))
case "solid":                                    // solid <out.png> r g b  (1024², opaque)
  let n = 1024; var px = [UInt8](repeating: 255, count: n * n * 4)
  for i in stride(from: 0, to: px.count, by: 4) { px[i] = UInt8(a[3])!; px[i+1] = UInt8(a[4])!; px[i+2] = UInt8(a[5])! }
  let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
    .write(to: URL(fileURLWithPath: a[2]))
default: print("?")
}
