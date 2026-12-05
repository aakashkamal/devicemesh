// Renders the edit's static graphics (plates, masks, captions, cards) from a
// JSON spec: [{"file", "w", "h", "bg"?, "items": [...]}]. Coordinates are
// top-left based, in pixels.
import AppKit
import CoreText
import Foundation

let args = CommandLine.arguments
let specURL = URL(fileURLWithPath: args[1])
let fontDir = URL(fileURLWithPath: args[2])
for f in (try? FileManager.default.contentsOfDirectory(at: fontDir, includingPropertiesForKeys: nil)) ?? []
where f.pathExtension == "ttf" {
  CTFontManagerRegisterFontsForURL(f as CFURL, .process, nil)
}

func color(_ hex: String) -> NSColor {
  var s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
  var a: CGFloat = 1
  if s.count == 8 { a = CGFloat(Int(s.suffix(2), radix: 16)!) / 255; s = String(s.prefix(6)) }
  let v = Int(s, radix: 16)!
  return NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                 blue: CGFloat(v & 255) / 255, alpha: a)
}

func font(_ name: String, _ size: CGFloat) -> NSFont {
  // name like "InterTight-800" -> family + weight
  let parts = name.split(separator: "-")
  let family = parts[0] == "InterTight" ? "Inter Tight" : "Inter"
  let w = Int(parts[1]) ?? 400
  let weight: NSFont.Weight = w >= 800 ? .heavy : w >= 600 ? .semibold : w >= 500 ? .medium : .regular
  let d = NSFontDescriptor(fontAttributes: [.family: family])
    .addingAttributes([.traits: [NSFontDescriptor.TraitKey.weight: weight]])
  return NSFont(descriptor: d, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
}

let data = try Data(contentsOf: specURL)
let spec = try JSONSerialization.jsonObject(with: data) as! [[String: Any]]

for img in spec {
  let w = img["w"] as! Int, h = img["h"] as! Int
  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.saveGraphicsState()
  let ctx = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.current = ctx
  // Flip to top-left origin.
  let cg = ctx.cgContext
  cg.translateBy(x: 0, y: CGFloat(h))
  cg.scaleBy(x: 1, y: -1)
  let flipped = NSGraphicsContext(cgContext: cg, flipped: true)
  NSGraphicsContext.current = flipped
  if let bg = img["bg"] as? String {
    color(bg).setFill()
    NSRect(x: 0, y: 0, width: w, height: h).fill()
  }
  for it in img["items"] as? [[String: Any]] ?? [] {
    let x = CGFloat((it["x"] as? NSNumber)?.doubleValue ?? 0)
    let y = CGFloat((it["y"] as? NSNumber)?.doubleValue ?? 0)
    switch it["type"] as! String {
    case "rect":
      let rw = CGFloat((it["w"] as! NSNumber).doubleValue), rh = CGFloat((it["h"] as! NSNumber).doubleValue)
      let r = CGFloat((it["r"] as? NSNumber)?.doubleValue ?? 0)
      let path = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: rw, height: rh), xRadius: r, yRadius: r)
      if it["clear"] as? Bool == true {
        NSGraphicsContext.current?.compositingOperation = .clear
        NSColor.black.setFill(); path.fill()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
      }
      if let f = it["fill"] as? String { color(f).setFill(); path.fill() }
      if let s = it["stroke"] as? String {
        color(s).setStroke()
        path.lineWidth = CGFloat((it["sw"] as? NSNumber)?.doubleValue ?? 1)
        path.stroke()
      }
    case "text":
      let size = CGFloat((it["size"] as! NSNumber).doubleValue)
      let tw = CGFloat((it["w"] as? NSNumber)?.doubleValue ?? Double(w))
      let para = NSMutableParagraphStyle()
      para.lineHeightMultiple = CGFloat((it["lh"] as? NSNumber)?.doubleValue ?? 1.2)
      switch it["align"] as? String {
      case "center": para.alignment = .center
      case "right": para.alignment = .right
      default: para.alignment = .left
      }
      let attrs: [NSAttributedString.Key: Any] = [
        .font: font(it["font"] as! String, size),
        .foregroundColor: color(it["color"] as! String),
        .kern: CGFloat((it["kern"] as? NSNumber)?.doubleValue ?? 0),
        .paragraphStyle: para,
      ]
      let s = NSAttributedString(string: it["text"] as! String, attributes: attrs)
      s.draw(with: NSRect(x: x, y: y, width: tw, height: CGFloat(h) - y),
             options: [.usesLineFragmentOrigin, .usesFontLeading])
    default: break
    }
  }
  NSGraphicsContext.restoreGraphicsState()
  let png = rep.representation(using: .png, properties: [:])!
  try png.write(to: URL(fileURLWithPath: img["file"] as! String))
}
print("rendered \(spec.count)")
