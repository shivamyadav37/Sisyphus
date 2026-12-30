import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Draws the transparent Sisyphus emblem used in the app UI (template image, tinted by theme accent).
// Run: swift Tools/make_logo.swift assets/logo.png

let size = 512
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { fatalError("context") }
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)
ctx.interpolationQuality = .high

let ink = CGColor(colorSpace: space, components: [0, 0, 0, 1])!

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

func eraseArc(center: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat, width: CGFloat) {
    let path = CGMutablePath()
    path.addArc(center: center, radius: radius, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: false)
    ctx.saveGState()
    ctx.setBlendMode(.clear)
    ctx.addPath(path)
    ctx.setStrokeColor(ink)
    ctx.setLineWidth(width)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()
}

// Hill silhouette.
let hill = CGMutablePath()
hill.move(to: CGPoint(x: 6, y: 492))
hill.addLine(to: CGPoint(x: 506, y: 250))
hill.addLine(to: CGPoint(x: 506, y: 506))
hill.addLine(to: CGPoint(x: 6, y: 506))
hill.closeSubpath()
ctx.addPath(hill)
ctx.setFillColor(ink)
ctx.fillPath()

// Sisyphus silhouette.
stroke([CGPoint(x: 133, y: 336), CGPoint(x: 84, y: 396), CGPoint(x: 65, y: 449)], width: 36, color: ink)
stroke([CGPoint(x: 65, y: 449), CGPoint(x: 44, y: 457)], width: 18, color: ink)
stroke([CGPoint(x: 140, y: 341), CGPoint(x: 182, y: 352), CGPoint(x: 192, y: 385)], width: 36, color: ink)
stroke([CGPoint(x: 192, y: 385), CGPoint(x: 214, y: 376)], width: 18, color: ink)

let torso = CGMutablePath()
torso.move(to: CGPoint(x: 133, y: 336))
torso.addQuadCurve(to: CGPoint(x: 191, y: 265), control: CGPoint(x: 178, y: 316))
ctx.addPath(torso)
ctx.setStrokeColor(ink)
ctx.setLineWidth(56)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()

ctx.setFillColor(ink)
ctx.fillEllipse(in: CGRect(x: 221 - 27, y: 225 - 27, width: 54, height: 54))

let beard = CGMutablePath()
beard.move(to: CGPoint(x: 199, y: 238))
beard.addQuadCurve(to: CGPoint(x: 210, y: 275), control: CGPoint(x: 189, y: 263))
beard.addLine(to: CGPoint(x: 227, y: 251))
beard.closeSubpath()
ctx.addPath(beard)
ctx.fillPath()

stroke([CGPoint(x: 193, y: 261), CGPoint(x: 226, y: 265), CGPoint(x: 250, y: 274)], width: 22, color: ink)
stroke([CGPoint(x: 187, y: 280), CGPoint(x: 226, y: 295), CGPoint(x: 272, y: 299)], width: 22, color: ink)

// Boulder with transparent incised lines, for a single-color template mark.
let boulder = CGRect(x: 348 - 108, y: 212 - 108, width: 216, height: 216)
ctx.setFillColor(ink)
ctx.fillEllipse(in: boulder)
eraseArc(center: CGPoint(x: 348, y: 212), radius: 94, from: 15, to: 78, width: 7)
eraseArc(center: CGPoint(x: 348, y: 212), radius: 72, from: 25, to: 70, width: 7)
eraseArc(center: CGPoint(x: 348, y: 212), radius: 50, from: 32, to: 62, width: 7)
eraseArc(center: CGPoint(x: 348, y: 212), radius: 110, from: 0, to: 360, width: 10)

guard let image = ctx.makeImage() else { fatalError("image") }
let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/logo.png")
try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
guard let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil) else { fatalError("destination") }
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("write") }
print("Wrote \(out.path)")
