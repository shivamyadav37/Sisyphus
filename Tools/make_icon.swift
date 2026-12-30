import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Draws the Sisyphus app icon: Sisyphus pushing a boulder up a hill in ancient Greek
// black-figure pottery style (black glaze silhouettes and incised clay lines on terracotta).
// Run: swift Tools/make_icon.swift assets/icon-1024.png

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("context") }
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)
ctx.interpolationQuality = .high

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 255) / 255,
        CGFloat((hex >> 8) & 255) / 255,
        CGFloat(hex & 255) / 255,
        alpha
    ])!
}

func stroke(_ points: [CGPoint], width: CGFloat, color: CGColor) {
    let path = CGMutablePath()
    path.move(to: points[0])
    for point in points.dropFirst() { path.addLine(to: point) }
    ctx.addPath(path)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.strokePath()
}

func arc(center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat, color: CGColor) {
    let path = CGMutablePath()
    path.addArc(center: center, radius: radius, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: false)
    ctx.addPath(path)
    ctx.setStrokeColor(color)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.strokePath()
}

let ink = rgb(0x251C17)
let cream = rgb(0xF2E6CC)
let clay = rgb(0xD08A58)

let tile = CGPath(roundedRect: CGRect(x: 96, y: 96, width: 832, height: 832), cornerWidth: 185, cornerHeight: 185, transform: nil)

// Soft drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -16), blur: 32, color: rgb(0x1B1712, 0.35))
ctx.addPath(tile)
ctx.setFillColor(rgb(0xC47A4A))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tile)
ctx.clip()

// Terracotta clay background.
let gradient = CGGradient(colorsSpace: space, colors: [rgb(0xDDA06A), rgb(0xBC6F41)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 96), end: CGPoint(x: 512, y: 928), options: [])

// Cream sun disc behind the figure.
ctx.setFillColor(cream)
ctx.fillEllipse(in: CGRect(x: 206, y: 220, width: 212, height: 212))
ctx.setStrokeColor(rgb(0xF2E6CC, 0.35))
ctx.setLineWidth(6)
ctx.strokeEllipse(in: CGRect(x: 170, y: 184, width: 284, height: 284))

// Painted banding rules, like the neck of a Greek vase.
stroke([CGPoint(x: 130, y: 150), CGPoint(x: 894, y: 150)], width: 8, color: ink)
stroke([CGPoint(x: 130, y: 172), CGPoint(x: 894, y: 172)], width: 4, color: ink)

// Hill silhouette.
let hill = CGMutablePath()
hill.move(to: CGPoint(x: 96, y: 883))
hill.addLine(to: CGPoint(x: 928, y: 445))
hill.addLine(to: CGPoint(x: 928, y: 928))
hill.addLine(to: CGPoint(x: 96, y: 928))
hill.closeSubpath()
ctx.addPath(hill)
ctx.setFillColor(ink)
ctx.fillPath()

// Sisyphus, black-glaze silhouette pushing uphill to the right.
stroke([CGPoint(x: 335, y: 625), CGPoint(x: 275, y: 715), CGPoint(x: 245, y: 800)], width: 56, color: ink)
stroke([CGPoint(x: 245, y: 800), CGPoint(x: 212, y: 812)], width: 28, color: ink)
stroke([CGPoint(x: 365, y: 628), CGPoint(x: 432, y: 645), CGPoint(x: 448, y: 698)], width: 56, color: ink)
stroke([CGPoint(x: 448, y: 698), CGPoint(x: 482, y: 684)], width: 28, color: ink)

let torso = CGMutablePath()
torso.move(to: CGPoint(x: 352, y: 620))
torso.addQuadCurve(to: CGPoint(x: 443, y: 508), control: CGPoint(x: 422, y: 588))
ctx.addPath(torso)
ctx.setStrokeColor(ink)
ctx.setLineWidth(88)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()

ctx.setFillColor(ink)
ctx.fillEllipse(in: CGRect(x: 490 - 43, y: 446 - 43, width: 86, height: 86))

let beard = CGMutablePath()
beard.move(to: CGPoint(x: 456, y: 466))
beard.addQuadCurve(to: CGPoint(x: 472, y: 524), control: CGPoint(x: 440, y: 505))
beard.addLine(to: CGPoint(x: 500, y: 486))
beard.closeSubpath()
ctx.addPath(beard)
ctx.fillPath()

stroke([CGPoint(x: 448, y: 502), CGPoint(x: 500, y: 508), CGPoint(x: 538, y: 522)], width: 34, color: ink)
stroke([CGPoint(x: 438, y: 532), CGPoint(x: 500, y: 556), CGPoint(x: 572, y: 562)], width: 34, color: ink)

// The boulder.
let boulder = CGRect(x: 520, y: 255, width: 340, height: 340)
ctx.setFillColor(ink)
ctx.fillEllipse(in: boulder)

// Incised shading lines in the clay color, as on black-figure pottery.
arc(center: CGPoint(x: 690, y: 425), radius: 145, from: 15, to: 78, width: 8, color: clay)
arc(center: CGPoint(x: 690, y: 425), radius: 112, from: 25, to: 70, width: 8, color: clay)
arc(center: CGPoint(x: 690, y: 425), radius: 79, from: 32, to: 62, width: 8, color: clay)
arc(center: CGPoint(x: 690, y: 425), radius: 132, from: 200, to: 252, width: 10, color: rgb(0xE9B88C, 0.8))

// Incised ring separating the boulder from the hands and hill.
ctx.setStrokeColor(rgb(0xD2925F))
ctx.setLineWidth(12)
ctx.strokeEllipse(in: CGRect(x: 526, y: 261, width: 328, height: 328))

// Thin cream rule inset from the tile edge, echoing vase banding.
ctx.addPath(CGPath(roundedRect: CGRect(x: 128, y: 128, width: 768, height: 768), cornerWidth: 153, cornerHeight: 153, transform: nil))
ctx.setStrokeColor(rgb(0xF2E6CC, 0.28))
ctx.setLineWidth(5)
ctx.strokePath()

ctx.restoreGState()

guard let image = ctx.makeImage() else { fatalError("image") }
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/icon-1024.png")
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else { fatalError("destination") }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("write") }
print("Wrote \(out.path)")
