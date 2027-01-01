import AppKit

// Draws the parchment backdrop used inside the Sisyphus DMG install window.
// Run: swift Tools/make_dmg_background.swift assets/dmg-background.png
// The image is generated at 2x so it stays sharp on Retina displays; the DMG
// window itself is 660x420 points.

let width: CGFloat = 660, height: CGFloat = 420, scale: CGFloat = 2

guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let gfx = NSGraphicsContext(bitmapImageRep: rep) else { fatalError("bitmap context") }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = gfx
let ctx = gfx.cgContext
ctx.scaleBy(x: scale, y: scale)
ctx.setAllowsAntialiasing(true)
ctx.interpolationQuality = .high

let paper = NSColor(srgbRed: 0.936, green: 0.902, blue: 0.824, alpha: 1)
let shade = NSColor(srgbRed: 0.874, green: 0.834, blue: 0.733, alpha: 1)
let ink = NSColor(srgbRed: 0.180, green: 0.251, blue: 0.208, alpha: 1)
let muted = NSColor(srgbRed: 0.420, green: 0.420, blue: 0.369, alpha: 1)

// Parchment paper.
ctx.setFillColor(paper.cgColor)
ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

// Warm glow behind the title, fading to the page colour.
let space = CGColorSpaceCreateDeviceRGB()
let glow = [shade.withAlphaComponent(0.85).cgColor, paper.withAlphaComponent(0).cgColor] as CFArray
if let gradient = CGGradient(colorsSpace: space, colors: glow, locations: [0, 1]) {
    let center = CGPoint(x: width / 2, y: height - 70)
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: 340, options: [])
}

// Hairline frame so the window does not blend into white Finder backgrounds.
ctx.setStrokeColor(shade.withAlphaComponent(0.9).cgColor)
ctx.setLineWidth(1)
ctx.stroke(CGRect(x: 0.5, y: 0.5, width: width - 1, height: height - 1))

func serif(_ size: CGFloat) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: .regular)
    guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

func centered(_ text: String, font: NSFont, color: NSColor, centerY: CGFloat, tracking: CGFloat = 0) {
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: tracking]
    let string = NSAttributedString(string: text, attributes: attributes)
    let size = string.size()
    string.draw(at: NSPoint(x: (width - size.width) / 2, y: centerY - size.height / 2))
}

centered("Sisyphus", font: serif(31), color: ink, centerY: height - 55, tracking: 0.4)
centered("A quiet reader for every book you own", font: .systemFont(ofSize: 13, weight: .regular),
         color: muted, centerY: height - 86)

// The drag gesture: app icon (x ≈ 170) towards Applications (x ≈ 490), both at y ≈ 205.
let accent = NSColor(srgbRed: 0.169, green: 0.290, blue: 0.231, alpha: 0.45)
ctx.setStrokeColor(accent.cgColor)
ctx.setLineWidth(3)
ctx.setLineCap(.round)
ctx.move(to: CGPoint(x: 258, y: 205))
ctx.addCurve(to: CGPoint(x: 400, y: 205), control1: CGPoint(x: 300, y: 238), control2: CGPoint(x: 356, y: 172))
ctx.strokePath()

ctx.move(to: CGPoint(x: 386, y: 219))
ctx.addLine(to: CGPoint(x: 402, y: 205))
ctx.addLine(to: CGPoint(x: 386, y: 191))
ctx.strokePath()

centered("Drag Sisyphus into Applications", font: .systemFont(ofSize: 12.5, weight: .medium),
         color: ink.withAlphaComponent(0.75), centerY: 42)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("png") }
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/dmg-background.png"
try png.write(to: URL(fileURLWithPath: out))
print("Wrote \(out) (\(rep.pixelsWide)x\(rep.pixelsHigh))")
