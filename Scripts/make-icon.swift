import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let width = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let canvas = CGContext(data: nil, width: width, height: width, bitsPerComponent: 8,
                       bytesPerRow: 0, space: colorSpace,
                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ rgb: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((rgb >> 16) & 255) / 255,
            green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func roundRect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
               _ height: CGFloat, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: CGRect(x: x, y: y, width: width, height: height),
           cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func housing(_ rect: CGRect, leftRadius: CGFloat, rightRadius: CGFloat) -> CGPath {
    let lowerLeft = CGPoint(x: rect.minX, y: rect.minY)
    let lowerRight = CGPoint(x: rect.maxX, y: rect.minY)
    let upperRight = CGPoint(x: rect.maxX, y: rect.maxY)
    let upperLeft = CGPoint(x: rect.minX, y: rect.maxY)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: rect.minX + leftRadius, y: rect.minY))
    path.addArc(tangent1End: lowerRight, tangent2End: upperRight, radius: rightRadius)
    path.addArc(tangent1End: upperRight, tangent2End: upperLeft, radius: rightRadius)
    path.addArc(tangent1End: upperLeft, tangent2End: lowerLeft, radius: leftRadius)
    path.addArc(tangent1End: lowerLeft, tangent2End: lowerRight, radius: leftRadius)
    path.closeSubpath()
    return path
}

func fill(_ path: CGPath, _ ink: CGColor) {
    canvas.addPath(path)
    canvas.setFillColor(ink)
    canvas.fillPath()
}

func stroke(_ path: CGPath, _ ink: CGColor, width: CGFloat) {
    canvas.addPath(path)
    canvas.setStrokeColor(ink)
    canvas.setLineWidth(width)
    canvas.setLineCap(.round)
    canvas.setLineJoin(.round)
    canvas.strokePath()
}

func gradient(_ path: CGPath, _ colors: [UInt32], from start: CGPoint, to end: CGPoint) {
    canvas.saveGState()
    canvas.addPath(path)
    canvas.clip()
    let gradient = CGGradient(colorsSpace: colorSpace, colors: colors.map { color($0) } as CFArray,
                              locations: nil)!
    canvas.drawLinearGradient(gradient, start: start, end: end,
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.restoreGState()
}

func shadow(under path: CGPath, offset: CGFloat, blur: CGFloat) {
    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: offset), blur: blur, color: color(0x000000, 0.60))
    fill(path, color(0x11151B))
    canvas.restoreGState()
}

// Machined graphite and copper, lit from the same upper-left edge.
let tile = roundRect(60, 60, 904, 904, 210)
shadow(under: tile, offset: -11, blur: 20)
gradient(tile, [0x3B4651, 0x242B34, 0x101419],
         from: CGPoint(x: 160, y: 960), to: CGPoint(x: 900, y: 105))
stroke(roundRect(64, 64, 896, 896, 206), color(0xADB7C0, 0.23), width: 3)

let bodyRect = CGRect(x: 119, y: 303, width: 619, height: 400)
let body = housing(bodyRect, leftRadius: 105, rightRadius: 27)
shadow(under: body, offset: -25, blur: 28)
gradient(body, [0x9AA7B2, 0x657480, 0x3D4953],
         from: CGPoint(x: 230, y: 711), to: CGPoint(x: 572, y: 297))
canvas.saveGState()
canvas.clip(to: CGRect(x: 119, y: 303, width: 128, height: 400))
gradient(body, [0xB0BAC3, 0x82909C, 0x4D5C69],
         from: CGPoint(x: 147, y: 710), to: CGPoint(x: 248, y: 300))
canvas.restoreGState()
stroke(housing(bodyRect.insetBy(dx: 3, dy: 3), leftRadius: 102, rightRadius: 24),
       color(0xD5DFE7, 0.52), width: 5)

// The left controller stays clipped in, with the edge of its rail still visible.
canvas.saveGState()
canvas.addPath(body)
canvas.clip()
fill(roundRect(239, 300, 14, 406, 3), color(0x25313B))
fill(roundRect(252, 300, 4, 406, 2), color(0xD6DFE5, 0.43))
fill(roundRect(716, 352, 30, 302, 8), color(0x202830))
fill(roundRect(713, 357, 5, 292, 2.5), color(0xBCC8D1, 0.55))
canvas.restoreGState()

let bezel = roundRect(263, 339, 435, 328, 59)
fill(bezel, color(0x272F38))
let glass = roundRect(275, 351, 411, 304, 49)
gradient(glass, [0x35424D, 0x1D252D, 0x141A21],
         from: CGPoint(x: 285, y: 662), to: CGPoint(x: 672, y: 365))
stroke(glass, color(0xAFBDC8, 0.35), width: 3)

// The inlay uses the same angled terminal on both arms of the F.
let mark = CGMutablePath()
mark.addLines(between: [
    CGPoint(x: 429, y: 428), CGPoint(x: 468, y: 428),
    CGPoint(x: 468, y: 487), CGPoint(x: 517, y: 487),
    CGPoint(x: 534, y: 519), CGPoint(x: 468, y: 519),
    CGPoint(x: 468, y: 545), CGPoint(x: 543, y: 545),
    CGPoint(x: 562, y: 579), CGPoint(x: 429, y: 579)
])
mark.closeSubpath()
gradient(mark, [0xF2C5A3, 0xB77550],
         from: CGPoint(x: 437, y: 577), to: CGPoint(x: 555, y: 441))

fill(roundRect(148, 488, 82, 24, 10), color(0x242F3A))
fill(roundRect(177, 459, 24, 82, 10), color(0x242F3A))

let moduleRect = CGRect(x: 790, y: 303, width: 118, height: 400)
let module = housing(moduleRect, leftRadius: 24, rightRadius: 53)
let tongue = roundRect(767, 360, 48, 286, 8)
shadow(under: tongue, offset: -10, blur: 15)
gradient(tongue, [0xBAA492, 0x756655],
         from: CGPoint(x: 768, y: 640), to: CGPoint(x: 787, y: 361))
shadow(under: module, offset: -22, blur: 24)
gradient(module, [0xF4CAA9, 0xCA916C, 0x8E523D],
         from: CGPoint(x: 795, y: 730), to: CGPoint(x: 906, y: 316))
stroke(housing(moduleRect.insetBy(dx: 3, dy: 3), leftRadius: 21, rightRadius: 50),
       color(0xFFE0C3, 0.49), width: 5)

canvas.setFillColor(color(0x493027))
for center in [CGPoint(x: 849, y: 592), CGPoint(x: 874, y: 567),
               CGPoint(x: 849, y: 542), CGPoint(x: 824, y: 567)] {
    canvas.fillEllipse(in: CGRect(x: center.x - 10, y: center.y - 10, width: 20, height: 20))
}

guard CommandLine.arguments.count == 2,
      let bitmap = canvas.makeImage(),
      let output = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL,
                                                   UTType.png.identifier as CFString, 1, nil) else {
    fatalError("The icon could not be created.")
}
CGImageDestinationAddImage(output, bitmap, nil)
if !CGImageDestinationFinalize(output) { fatalError("The icon could not be written.") }
