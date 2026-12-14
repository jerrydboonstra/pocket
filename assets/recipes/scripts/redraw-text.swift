// redraw-text.swift: paint over names in an iPhone capture and write neutral ones in the same system font (SF Pro).
// usage: swift redraw-text.swift <in.png> <out.png> < ops
//        swift redraw-text.swift --width <size> <weight> <text>   (the text's width in pixels, to match a size)
// ops, one a line, in the capture's own pixels from its top left (blank lines and # lines skipped):
//   fill <x> <y> <w> <h> <RRGGBB>
//   text <x> <baseline> <size> <regular|medium|semibold|bold> <RRGGBB> <text>
// The input must already be in sRGB. macOS only.
import AppKit

let weights: [String: NSFont.Weight] = ["regular": .regular, "medium": .medium, "semibold": .semibold, "bold": .bold]

func die(_ message: String) -> Never {
  FileHandle.standardError.write(Data("redraw-text: \(message)\n".utf8))
  exit(1)
}

func colour(_ hex: Substring) -> CGColor {
  guard hex.count == 6, let v = Int(hex, radix: 16) else { die("not a colour: \(hex)") }
  return CGColor(srgbRed: CGFloat(v >> 16) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
}

func line(_ text: String, _ size: Substring, _ weight: Substring, _ ink: CGColor) -> CTLine {
  guard let s = Double(size), let w = weights[String(weight)] else { die("bad size or weight: \(size) \(weight)") }
  let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: CGFloat(s), weight: w),
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): ink,
  ]
  return CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
}

let args = CommandLine.arguments.dropFirst().map { $0 }
if args.count == 4 && args[0] == "--width" {
  let drawn = line(args[3], args[1][...], args[2][...], CGColor(gray: 0, alpha: 1))
  print(Int(CTLineGetTypographicBounds(drawn, nil, nil, nil).rounded()))
  exit(0)
}
guard args.count == 2 else { die("usage: redraw-text.swift <in.png> <out.png> < ops") }
guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: args[0]) as CFURL, nil),
  let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
else { die("cannot read \(args[0])") }
let height = image.height
guard let context = CGContext(
  data: nil, width: image.width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { die("cannot make a drawing surface") }
context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: height))
context.setShouldSmoothFonts(false)

while let op = readLine() {
  if op.isEmpty || op.hasPrefix("#") { continue }
  let kind = op.prefix(while: { $0 != " " })
  if kind == "fill" {
    let f = op.split(separator: " ")
    guard f.count == 6, let x = Int(f[1]), let y = Int(f[2]), let w = Int(f[3]), let h = Int(f[4]) else { die("bad fill: \(op)") }
    context.setFillColor(colour(f[5]))
    context.fill(CGRect(x: x, y: height - y - h, width: w, height: h))
  } else if kind == "text" {
    let f = op.split(separator: " ", maxSplits: 6)
    guard f.count == 7, let x = Int(f[1]), let y = Int(f[2]) else { die("bad text: \(op)") }
    context.textPosition = CGPoint(x: x, y: height - y)
    CTLineDraw(line(String(f[6]), f[3], f[4], colour(f[5])), context)
  } else {
    die("unknown op: \(op)")
  }
}

guard let out = context.makeImage(),
  let target = CGImageDestinationCreateWithURL(URL(fileURLWithPath: args[1]) as CFURL, "public.png" as CFString, 1, nil)
else { die("cannot write \(args[1])") }
CGImageDestinationAddImage(target, out, nil)
if !CGImageDestinationFinalize(target) { die("cannot write \(args[1])") }
