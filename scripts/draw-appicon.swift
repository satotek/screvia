#!/usr/bin/env swift
//
// Draws Screvia's app icon and writes every file the app needs from it.
//
//   swift scripts/draw-appicon.swift
//
// Writes Assets/AppIcon-master.png, Assets/AppIcon.iconset/, and
// App/AppIcon.icns. Each size is drawn from the vector shapes rather than
// scaled down from the master, so the small sizes stay sharp.
//
// The icon: two overlapping glass sheets on an ink plate, glowing white
// where they meet. The sheets stand for what Screvia keeps on top of other
// windows — pinned captures, a scrolling capture stitched from pieces — and
// the bright overlap is the part being captured. It replaced capture brackets
// around an arrow, which read as any screenshot tool. Marks in the overlap
// were tried and dropped; see drawOverlapGlow.

import AppKit
import CoreGraphics

// Apple's macOS icon grid: the body is 824 of 1024 points, with the rest
// left transparent. Artwork that fills the canvas gets put in a grey
// container by macOS 26 and later.
let canvas: CGFloat = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let cornerRadius: CGFloat = 185

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

// ScreviaTheme.accent, .signal, .mint and .ink.
let accent = rgb(0.26, 0.56, 0.98)
let coral = rgb(1.0, 0.43, 0.28)
let mint = rgb(0.35, 0.84, 0.66)
let ink = rgb(0.075, 0.09, 0.13)

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func gradient(_ colors: [CGColor]) -> CGGradient {
    CGGradient(colorsSpace: sRGB, colors: colors as CFArray, locations: nil)!
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func drawBody(_ c: CGContext) {
    let path = roundedRect(body, cornerRadius)

    // The grid allows for a drop shadow inside the transparent margin.
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.3))
    c.addPath(path)
    c.setFillColor(ink)
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(path)
    c.clip()
    c.drawLinearGradient(
        gradient([rgb(0.16, 0.19, 0.26), ink]),
        start: CGPoint(x: 0, y: body.maxY),
        end: CGPoint(x: 0, y: body.minY),
        options: []
    )
    // A blue glow behind the sheets, so the dark plate is not flat.
    c.drawRadialGradient(
        gradient([rgb(0.26, 0.56, 0.98, 0.32), rgb(0.26, 0.56, 0.98, 0)]),
        startCenter: CGPoint(x: 512, y: 540), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 540), endRadius: 420,
        options: []
    )
    // A faint rim keeps the dark body distinct on a dark Dock.
    c.addPath(path)
    c.setStrokeColor(rgb(1, 1, 1, 0.12))
    c.setLineWidth(4)
    c.strokePath()
    c.restoreGState()
}

let sheetRadius: CGFloat = 84
let backSheet = CGRect(x: 236, y: 418, width: 370, height: 370)
let frontSheet = CGRect(x: 418, y: 236, width: 370, height: 370)

/// One translucent sheet: a tint that lightens toward the top, as glass lit
/// from above does, and a bright rim.
func drawSheet(_ c: CGContext, _ rect: CGRect, top: CGColor, bottom: CGColor) {
    let path = roundedRect(rect, sheetRadius)

    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: rgb(0, 0, 0, 0.35))
    c.addPath(path)
    c.setFillColor(bottom)
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(path)
    c.clip()
    c.clear(rect)
    c.drawLinearGradient(
        gradient([top, bottom]),
        start: CGPoint(x: 0, y: rect.maxY),
        end: CGPoint(x: 0, y: rect.minY),
        options: []
    )
    c.restoreGState()
}

func drawRim(_ c: CGContext, _ rect: CGRect) {
    c.saveGState()
    c.addPath(roundedRect(rect.insetBy(dx: 3, dy: 3), sheetRadius - 3))
    c.setStrokeColor(rgb(1, 1, 1, 0.45))
    c.setLineWidth(6)
    c.strokePath()
    c.restoreGState()
}

func drawSheets(_ c: CGContext) {
    // Drawn into a layer so the front sheet's translucency mixes with the
    // back sheet only, not with the ink plate behind both.
    c.beginTransparencyLayer(auxiliaryInfo: nil)
    drawSheet(c, backSheet, top: rgb(0.45, 0.70, 1.0, 0.95), bottom: rgb(0.20, 0.47, 0.92, 0.95))
    drawSheet(c, frontSheet, top: rgb(0.55, 0.93, 0.78, 0.86), bottom: rgb(0.24, 0.74, 0.56, 0.86))

    // The overlap, frosted brighter than either sheet: the captured area.
    c.saveGState()
    c.addPath(roundedRect(backSheet, sheetRadius))
    c.clip()
    c.addPath(roundedRect(frontSheet, sheetRadius))
    c.clip()
    c.setFillColor(rgb(1, 1, 1, 0.38))
    c.fill(backSheet.intersection(frontSheet))
    c.restoreGState()
    c.endTransparencyLayer()

    drawRim(c, backSheet)
    drawRim(c, frontSheet)
}

/// The overlap glows white, as light through two panes of tinted glass
/// would, with the front sheet's rim lit where it crosses the back one. It
/// is the part being captured, and needs no extra mark: a coral dot read
/// as a record button or a badge, a reticle as fussy, and a coral overlap
/// made no sense as a mix of blue and green.
func drawOverlapGlow(_ c: CGContext) {
    let overlap = backSheet.intersection(frontSheet)

    c.saveGState()
    c.addPath(roundedRect(backSheet, sheetRadius))
    c.clip()
    c.addPath(roundedRect(frontSheet, sheetRadius))
    c.clip()
    c.drawLinearGradient(
        gradient([rgb(1, 1, 1, 0.92), rgb(0.86, 0.97, 1.0, 0.78)]),
        start: CGPoint(x: 0, y: overlap.maxY),
        end: CGPoint(x: 0, y: overlap.minY),
        options: []
    )
    c.restoreGState()

    c.saveGState()
    c.setShadow(offset: .zero, blur: 40, color: rgb(0.7, 0.95, 1.0, 0.9))
    c.addPath(roundedRect(backSheet, sheetRadius))
    c.clip()
    c.addPath(roundedRect(frontSheet.insetBy(dx: 3, dy: 3), sheetRadius - 3))
    c.setStrokeColor(rgb(1, 1, 1, 0.9))
    c.setLineWidth(6)
    c.strokePath()
    c.restoreGState()
}

func render(pixels: Int) -> CGImage {
    let c = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    c.scaleBy(x: CGFloat(pixels) / canvas, y: CGFloat(pixels) / canvas)
    drawBody(c)
    drawSheets(c)
    drawOverlapGlow(c)
    return c.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: url)
}

let repoRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let assets = repoRoot.appending(path: "Assets")
let iconset = assets.appending(path: "AppIcon.iconset")
let icns = repoRoot.appending(path: "App/AppIcon.icns")

do {
    try writePNG(render(pixels: 1024), to: assets.appending(path: "AppIcon-master.png"))

    try? FileManager.default.removeItem(at: iconset)
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try writePNG(render(pixels: points), to: iconset.appending(path: "icon_\(points)x\(points).png"))
        try writePNG(render(pixels: points * 2), to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
    }

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw CocoaError(.fileWriteUnknown)
    }
    print("Wrote \(icns.path)")
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(1)
}
