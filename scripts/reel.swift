// Turns a walkthrough's frames (PILOT_SHOTS=dir uni test pilot/menubar.uni writes them to
// dir/reel and dir/reel-new, with frames.tsv: name, pointer x, y, click, window, caption) into
// the frames of a video: each window centred on a dark stage, the pointer drawn where it was,
// a ring where it clicked, and the caption under it. Title cards go between the parts.
//
//   swiftc -O scripts/reel.swift -o /tmp/reel
//   /tmp/reel OUT_DIR "title:Pilot|What it does" dir/reel "title:What's new|…" dir/reel-new
//
// scripts/demo runs all of it and makes the .mp4.
import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let W = 1280, H = 880
let stage = CGRect(x: 0, y: 0, width: W, height: H)
let captionBand: CGFloat = 76

func context() -> CGContext {
    let c = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.interpolationQuality = .high
    return c
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    return CGColor(red: r, green: g, blue: b, alpha: a)
}

func background(_ c: CGContext) {
    let colors = [color(0.075, 0.07, 0.066), color(0.13, 0.105, 0.095)] as CFArray
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    c.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(H)), end: CGPoint(x: CGFloat(W), y: 0), options: [])
}

func text(_ c: CGContext, _ s: String, size: CGFloat, weight: NSFont.Weight, color col: CGColor, centerX: CGFloat, baseline: CGFloat, maxWidth: CGFloat = 1180) {
    var fontSize = size
    var line: CTLine
    repeat {
        let font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: col)!]
        line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
        fontSize -= 1
    } while CTLineGetTypographicBounds(line, nil, nil, nil) > Double(maxWidth) && fontSize > 10
    let w = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    c.textPosition = CGPoint(x: centerX - w / 2, y: baseline)
    CTLineDraw(line, c)
}

func save(_ c: CGContext, _ path: String) {
    let img = c.makeImage()!
    let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}

func load(_ path: String) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

/// The pointer: macOS's arrow, its tip at `p` (y from the top).
func pointer(_ c: CGContext, _ p: CGPoint) {
    let x = p.x, y = CGFloat(H) - p.y
    let path = CGMutablePath()
    path.move(to: CGPoint(x: x, y: y))
    path.addLine(to: CGPoint(x: x, y: y - 19))
    path.addLine(to: CGPoint(x: x + 4.6, y: y - 14.6))
    path.addLine(to: CGPoint(x: x + 8, y: y - 22))
    path.addLine(to: CGPoint(x: x + 11, y: y - 20.6))
    path.addLine(to: CGPoint(x: x + 7.7, y: y - 13.4))
    path.addLine(to: CGPoint(x: x + 13.6, y: y - 13.4))
    path.closeSubpath()
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -1.5), blur: 4, color: color(0, 0, 0, 0.5))
    c.addPath(path)
    c.setFillColor(color(0.07, 0.07, 0.07))
    c.fillPath()
    c.restoreGState()
    c.addPath(path)
    c.setStrokeColor(color(1, 1, 1))
    c.setLineWidth(1.4)
    c.setLineJoin(.round)
    c.strokePath()
}

var out = ""
var n = 0

func emit(_ c: CGContext) {
    save(c, String(format: "%@/v%06d.png", out, n))
    n += 1
}

func titleCard(_ spec: String, frames: Int = 75) {
    let parts = spec.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    for k in 0..<frames {
        let c = context()
        background(c)
        // Fades in over the first third of a second and out over the last.
        let a = min(1, CGFloat(k) / 10, CGFloat(frames - 1 - k) / 10)
        // Pilot's orb.
        let orb = CGRect(x: CGFloat(W) / 2 - 34, y: CGFloat(H) / 2 + 70, width: 68, height: 68)
        let colors = [color(0.93, 0.55, 0.42, a), color(0.72, 0.3, 0.2, a)] as CFArray
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
        c.saveGState()
        c.addEllipse(in: orb)
        c.clip()
        c.drawRadialGradient(g, startCenter: CGPoint(x: orb.midX - 12, y: orb.midY + 14), startRadius: 0, endCenter: CGPoint(x: orb.midX, y: orb.midY), endRadius: 40, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        c.restoreGState()
        text(c, parts[0], size: 54, weight: .bold, color: color(0.96, 0.94, 0.92, a), centerX: CGFloat(W) / 2, baseline: CGFloat(H) / 2 - 10)
        if parts.count > 1 {
            text(c, parts[1], size: 24, weight: .regular, color: color(0.72, 0.68, 0.65, a), centerX: CGFloat(W) / 2, baseline: CGFloat(H) / 2 - 58)
        }
        if parts.count > 2 {
            text(c, parts[2], size: 17, weight: .regular, color: color(0.55, 0.52, 0.5, a), centerX: CGFloat(W) / 2, baseline: CGFloat(H) / 2 - 96)
        }
        emit(c)
    }
}

func reel(_ dir: String) {
    guard let tsv = try? String(contentsOfFile: dir + "/frames.tsv", encoding: .utf8) else {
        FileHandle.standardError.write("no frames.tsv in \(dir)\n".data(using: .utf8)!)
        exit(1)
    }
    var ring = 0
    var ringAt = CGPoint.zero
    for row in tsv.split(separator: "\n") {
        let f = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        if f.count < 4 { continue }
        guard let img = load("\(dir)/\(f[0]).png") else { continue }
        let c = context()
        background(c)
        // The window, at its size or as large as the stage leaves it, on a soft shadow.
        let room = CGRect(x: 20, y: captionBand, width: CGFloat(W) - 40, height: CGFloat(H) - captionBand - 20)
        let scale = min(1, room.width / CGFloat(img.width), room.height / CGFloat(img.height))
        let w = CGFloat(img.width) * scale, h = CGFloat(img.height) * scale
        let at = CGRect(x: room.midX - w / 2, y: room.midY - h / 2, width: w, height: h)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10), blur: 34, color: color(0, 0, 0, 0.55))
        let round = CGPath(roundedRect: at, cornerWidth: 12, cornerHeight: 12, transform: nil)
        c.addPath(round)
        c.setFillColor(color(0.1, 0.1, 0.1))
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(round)
        c.clip()
        c.draw(img, in: at)
        c.restoreGState()
        c.addPath(round)
        c.setStrokeColor(color(1, 1, 1, 0.09))
        c.setLineWidth(1)
        c.strokePath()
        // The pointer, in the window's own points (y from its top).
        let px = at.minX + CGFloat(Double(f[1]) ?? 0) * scale
        let py = (CGFloat(H) - at.maxY) + CGFloat(Double(f[2]) ?? 0) * scale
        if f[3] == "1" {
            ring = 12
            ringAt = CGPoint(x: px, y: py)
        }
        if ring > 0 {
            let t = CGFloat(12 - ring) / 12
            c.setStrokeColor(color(0.95, 0.55, 0.4, 0.9 * (1 - t)))
            c.setLineWidth(2.5)
            let r = 6 + 20 * t
            c.strokeEllipse(in: CGRect(x: ringAt.x - r, y: CGFloat(H) - ringAt.y - r, width: 2 * r, height: 2 * r))
            ring -= 1
        }
        pointer(c, CGPoint(x: px, y: py))
        if f.count > 5 && !f[5].isEmpty {
            text(c, f[5], size: 23, weight: .medium, color: color(0.95, 0.93, 0.91), centerX: CGFloat(W) / 2, baseline: 28)
        }
        emit(c)
    }
}

let args = Array(CommandLine.arguments.dropFirst())
if args.count < 2 {
    print("usage: reel OUT_DIR (title:Text|Line|Line | REEL_DIR)…")
    exit(2)
}
out = args[0]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
for a in args.dropFirst() {
    if a.hasPrefix("title:") {
        titleCard(String(a.dropFirst(6)))
    } else {
        reel(a)
    }
}
print("\(n) frames in \(out)")
