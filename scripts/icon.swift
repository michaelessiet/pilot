// Draws Pilot's app icon, assets/icon.png (1024 by 1024): its orb, as the app draws it
// (orb() in pilot/menubar.uni: terracotta with a soft highlight), on a dark tile in the
// size and shape macOS gives app icons. Run it again after changing the orb:
//
//   swift scripts/icon.swift assets/icon.png
import AppKit

let size = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "assets/icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let cg = NSGraphicsContext.current!.cgContext
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

// The tile: 824 points square on the 1024 canvas, as Apple's icon grid has it, with a
// shadow below, in the dark chat window's colours, a little lighter at the top.
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
cg.saveGState()
cg.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: rgb(0, 0, 0, 0.35))
cg.addPath(shape)
cg.setFillColor(rgb(35, 34, 33))
cg.fillPath()
cg.restoreGState()
cg.saveGState()
cg.addPath(shape)
cg.clip()
let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                       colors: [rgb(52, 50, 48), rgb(26, 25, 24)] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(shade, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
cg.restoreGState()

// The orb: the accent, and a white highlight up and to the left of its middle, as orb()
// draws it (radius 0.42 of the orb's, 0.18 and 0.32 of it from the middle, 0.3 opaque).
// Painter y goes down; Core Graphics y goes up.
let c = CGPoint(x: 512, y: 512)
let r = 236.0
cg.saveGState()
cg.setShadow(offset: .zero, blur: 60, color: rgb(200, 104, 74, 0.45))
cg.setFillColor(rgb(200, 104, 74))
cg.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
cg.restoreGState()
let h = 0.42 * r
let hc = CGPoint(x: c.x - 0.18 * r, y: c.y + 0.32 * r)
cg.setFillColor(rgb(255, 255, 255, 0.3))
cg.fillEllipse(in: CGRect(x: hc.x - h, y: hc.y - h, width: 2 * h, height: 2 * h))

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print(out)
