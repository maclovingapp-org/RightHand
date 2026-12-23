// Draws RightHand's app icon: a canvas tool roll laid open on workshop denim, four tools in their pockets and a
// tan leather strap. Original vector artwork, drawn with Core Graphics.
//
//   swift script/make-icon.swift            writes RightHand/Resources/AppIcon.icon/Assets/artwork.png
//   swift script/make-icon.swift out.png    writes a 1024 px PNG elsewhere (for docs)
import AppKit
import CoreGraphics

let size: CGFloat = 1024
func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let denim = rgb(0x2B4769), denimLight = rgb(0x36557C), denimDeep = rgb(0x1F3653)
let canvas = rgb(0xF2ECDF), canvasShade = rgb(0xE3D7C1), canvasEdge = rgb(0xD2C3A8)
let tan = rgb(0xC79A6B), tanDeep = rgb(0x9E7146), tanStitch = rgb(0xB68A5B)
let thread = rgb(0xE6DAC0)
let steel = rgb(0xD5DCE5), steelShade = rgb(0xA9B4C2)
let ink = rgb(0x1D2530)

let context = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Work top-down like a drawing: y grows downwards.
context.translateBy(x: 0, y: size)
context.scaleBy(x: 1, y: -1)

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fill(_ path: CGPath, _ color: CGColor) { context.addPath(path); context.setFillColor(color); context.fillPath() }

func stitch(_ path: CGPath, _ color: CGColor, width: CGFloat = 7, dash: [CGFloat] = [22, 16]) {
    context.saveGState()
    context.addPath(path)
    context.setStrokeColor(color)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineDash(phase: 0, lengths: dash)
    context.strokePath()
    context.restoreGState()
}

// Denim, with a fine diagonal twill.
fill(CGPath(rect: CGRect(x: 0, y: 0, width: size, height: size), transform: nil), denim)
context.saveGState()
context.setStrokeColor(denimLight)
context.setLineWidth(4)
var offset: CGFloat = -size
while offset < size * 2 {
    context.move(to: CGPoint(x: offset, y: 0))
    context.addLine(to: CGPoint(x: offset + size, y: size))
    offset += 18
}
context.setAlpha(0.45)
context.strokePath()
context.restoreGState()

// Stitched hem around the denim.
stitch(rounded(CGRect(x: 86, y: 86, width: 852, height: 852), 170), thread, width: 9, dash: [26, 18])

// Tools, drawn first so the pockets cover their lower ends.
// 1. Screwdriver: tan handle, steel shaft.
fill(rounded(CGRect(x: 297, y: 330, width: 22, height: 250), 8), steel)
fill(rounded(CGRect(x: 270, y: 196, width: 76, height: 160), 34), tan)
fill(rounded(CGRect(x: 270, y: 330, width: 76, height: 26), 10), tanDeep)
for x in [288.0, 308.0, 328.0] { fill(rounded(CGRect(x: x - 3, y: 222, width: 6, height: 96), 3), tanDeep) }

// 2. Pencil: tan body, canvas wood, ink point.
let pencil = CGMutablePath()
pencil.addRect(CGRect(x: 418, y: 250, width: 64, height: 330))
fill(pencil, tan)
fill(CGPath(rect: CGRect(x: 418, y: 250, width: 21, height: 330), transform: nil), tanDeep)
let wood = CGMutablePath()
wood.move(to: CGPoint(x: 418, y: 250)); wood.addLine(to: CGPoint(x: 450, y: 178)); wood.addLine(to: CGPoint(x: 482, y: 250)); wood.closeSubpath()
fill(wood, canvas)
let point = CGMutablePath()
point.move(to: CGPoint(x: 438, y: 205)); point.addLine(to: CGPoint(x: 450, y: 178)); point.addLine(to: CGPoint(x: 462, y: 205)); point.closeSubpath()
fill(point, ink)

// 3. Wrench: steel, open jaw at the top.
fill(rounded(CGRect(x: 553, y: 300, width: 54, height: 290), 26), steel)
let jaw = CGMutablePath()
jaw.addEllipse(in: CGRect(x: 520, y: 196, width: 120, height: 120))
fill(jaw, steel)
let mouth = CGMutablePath()
mouth.addRect(CGRect(x: 563, y: 180, width: 34, height: 74))
fill(mouth, denim)
fill(rounded(CGRect(x: 553, y: 330, width: 18, height: 220), 9), steelShade)

// 4. Folding rule: tan, with ink ticks.
fill(rounded(CGRect(x: 676, y: 236, width: 64, height: 350), 10), canvas)
for (index, y) in stride(from: 256.0, to: 460.0, by: 26).enumerated() {
    fill(CGPath(rect: CGRect(x: 676, y: y, width: index.isMultiple(of: 2) ? 30 : 18, height: 6), transform: nil), ink)
}
fill(rounded(CGRect(x: 676, y: 236, width: 64, height: 18), 8), tanDeep)

// The canvas roll, laid open.
let roll = CGRect(x: 196, y: 420, width: 632, height: 400)
fill(rounded(roll.offsetBy(dx: 0, dy: 14), 48), denimDeep)
fill(rounded(roll, 48), canvas)
stitch(rounded(roll.insetBy(dx: 22, dy: 22), 30), tanStitch, width: 7)

// Four pockets across the front, each with a stitched opening.
let pocketTop: CGFloat = 470
for index in 0..<4 {
    let x = 228 + CGFloat(index) * 145
    let pocket = rounded(CGRect(x: x, y: pocketTop, width: 133, height: 318), 18)
    fill(pocket, canvasShade)
    stitch(rounded(CGRect(x: x + 12, y: pocketTop + 14, width: 109, height: 290), 12), tanStitch, width: 6, dash: [18, 13])
    fill(CGPath(rect: CGRect(x: x, y: pocketTop, width: 133, height: 8), transform: nil), canvasEdge)
}

// The tan strap with a steel buckle, tied around the right edge.
fill(rounded(CGRect(x: 748, y: 584, width: 180, height: 74), 14), tan)
stitch(rounded(CGRect(x: 760, y: 596, width: 156, height: 50), 8), tanDeep, width: 5, dash: [14, 10])
context.saveGState()
context.addPath(rounded(CGRect(x: 816, y: 566, width: 62, height: 110), 18))
context.setStrokeColor(steel)
context.setLineWidth(15)
context.strokePath()
context.restoreGState()

let image = context.makeImage()!
let output: URL = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RightHand/Resources/AppIcon.icon/Assets/artwork.png")
try FileManager.default.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
let rep = NSBitmapImageRep(cgImage: image)
try rep.representation(using: .png, properties: [:])!.write(to: output)
print("Wrote \(output.path)")
