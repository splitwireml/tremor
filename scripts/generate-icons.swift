import AppKit
import CoreGraphics
import Foundation

struct IconSpec {
    let filename: String
    let pixels: Int
}

let specs: [IconSpec] = [
    IconSpec(filename: "icon_16x16.png", pixels: 16),
    IconSpec(filename: "icon_16x16@2x.png", pixels: 32),
    IconSpec(filename: "icon_32x32.png", pixels: 32),
    IconSpec(filename: "icon_32x32@2x.png", pixels: 64),
    IconSpec(filename: "icon_128x128.png", pixels: 128),
    IconSpec(filename: "icon_128x128@2x.png", pixels: 256),
    IconSpec(filename: "icon_256x256.png", pixels: 256),
    IconSpec(filename: "icon_256x256@2x.png", pixels: 512),
    IconSpec(filename: "icon_512x512.png", pixels: 512),
    IconSpec(filename: "icon_512x512@2x.png", pixels: 1024)
]

func renderIconPNG(pixels: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        throw NSError(domain: "TremorIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed creating bitmap rep"])
    }

    rep.size = NSSize(width: pixels, height: pixels)

    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }

    guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else {
        throw NSError(domain: "TremorIcon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed creating graphics context"])
    }
    NSGraphicsContext.current = nsCtx
    let ctx = nsCtx.cgContext

    let s = CGFloat(pixels) / 512.0
    ctx.scaleBy(x: s, y: s)

    // Flip to SVG top-down 512x512 coordinate space
    ctx.translateBy(x: 0, y: 512)
    ctx.scaleBy(x: 1, y: -1)

    let colorSpace = CGColorSpaceCreateDeviceRGB()

    // Squircle clip path (inset 24px, radius 108px)
    let squircleRect = CGRect(x: 24, y: 24, width: 464, height: 464)
    let squirclePath = CGPath(roundedRect: squircleRect, cornerWidth: 108, cornerHeight: 108, transform: nil)

    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Background obsidian gradient
    let bgColors = [
        CGColor(srgbRed: 0.059, green: 0.090, blue: 0.165, alpha: 1.0), // #0F172A
        CGColor(srgbRed: 0.043, green: 0.071, blue: 0.125, alpha: 1.0), // #0B1220
        CGColor(srgbRed: 0.020, green: 0.031, blue: 0.059, alpha: 1.0)  // #05080F
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: 64, y: 32),
            end: CGPoint(x: 448, y: 480),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Soft emerald-cyan radial ambient glow
    let glowColors = [
        CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 0.24),
        CGColor(srgbRed: 0.024, green: 0.714, blue: 0.831, alpha: 0.07),
        CGColor(srgbRed: 0.059, green: 0.090, blue: 0.165, alpha: 0.0)
    ] as CFArray
    if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.60, 1.0]) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: 264, y: 256),
            startRadius: 0,
            endCenter: CGPoint(x: 264, y: 256),
            endRadius: 215,
            options: []
        )
    }

    // Subtle seismograph reference grid (skip tiny 16px icon for crispness)
    if pixels >= 64 {
        ctx.saveGState()
        ctx.setLineWidth(2.0)
        ctx.setStrokeColor(CGColor(srgbRed: 0.58, green: 0.64, blue: 0.72, alpha: 0.12))
        for y in [152.0, 360.0] {
            ctx.move(to: CGPoint(x: 64, y: y))
            ctx.addLine(to: CGPoint(x: 448, y: y))
        }
        for x in [152.0, 256.0, 360.0] {
            ctx.move(to: CGPoint(x: x, y: 72))
            ctx.addLine(to: CGPoint(x: x, y: 440))
        }
        ctx.strokePath()

        ctx.setStrokeColor(CGColor(srgbRed: 0.58, green: 0.64, blue: 0.72, alpha: 0.22))
        ctx.setLineDash(phase: 0, lengths: [6, 10])
        ctx.move(to: CGPoint(x: 64, y: 256))
        ctx.addLine(to: CGPoint(x: 448, y: 256))
        ctx.strokePath()
        ctx.restoreGState()
    }

    // Seismic pulse path matching Assets/TremorAppIcon.svg
    let wave = CGMutablePath()
    wave.move(to: CGPoint(x: 72, y: 268))
    wave.addLine(to: CGPoint(x: 146, y: 268))
    wave.addLine(to: CGPoint(x: 172, y: 302))
    wave.addLine(to: CGPoint(x: 224, y: 128))
    wave.addLine(to: CGPoint(x: 276, y: 378))
    wave.addLine(to: CGPoint(x: 318, y: 202))
    wave.addLine(to: CGPoint(x: 346, y: 286))
    wave.addLine(to: CGPoint(x: 368, y: 256))
    wave.addLine(to: CGPoint(x: 418, y: 256))

    let strokeWidth: CGFloat = pixels <= 32 ? 28.0 : 19.0

    // Soft underglow
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(strokeWidth * 1.55)
    ctx.setStrokeColor(CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 0.26))
    ctx.addPath(wave)
    ctx.strokePath()
    ctx.restoreGState()

    // Gradient primary stroke
    ctx.saveGState()
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(strokeWidth)
    ctx.addPath(wave)
    ctx.replacePathWithStrokedPath()
    ctx.clip()

    let waveColors = [
        CGColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 0.55), // #34D399
        CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 1.00), // #10B981
        CGColor(srgbRed: 0.133, green: 0.827, blue: 0.933, alpha: 1.00), // #22D3EE
        CGColor(srgbRed: 0.655, green: 0.953, blue: 0.816, alpha: 1.00)  // #A7F3D0
    ] as CFArray
    if let waveGrad = CGGradient(colorsSpace: colorSpace, colors: waveColors, locations: [0.0, 0.45, 0.78, 1.0]) {
        ctx.drawLinearGradient(
            waveGrad,
            start: CGPoint(x: 72, y: 256),
            end: CGPoint(x: 440, y: 256),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }
    ctx.restoreGState()

    // Leading phosphor halo + dot
    ctx.setFillColor(CGColor(srgbRed: 0.204, green: 0.827, blue: 0.600, alpha: 0.28))
    ctx.fillEllipse(in: CGRect(x: 422 - 24, y: 256 - 24, width: 48, height: 48))

    ctx.setFillColor(CGColor(srgbRed: 0.925, green: 0.992, blue: 0.961, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: 422 - 11.5, y: 256 - 11.5, width: 23, height: 23))

    ctx.restoreGState()

    // Subtle glass rim
    ctx.saveGState()
    let rimRect = CGRect(x: 25.5, y: 25.5, width: 461, height: 461)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: 106.5, cornerHeight: 106.5, transform: nil)
    ctx.addPath(rimPath)
    ctx.setLineWidth(3.0)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.strokePath()
    ctx.restoreGState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "TremorIcon", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed encoding PNG"])
    }
    try pngData.write(to: url)
}

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dist/AppIcon.icns"
let outputURL = URL(fileURLWithPath: outputPath)
let fileManager = FileManager.default
try fileManager.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

let iconsetURL = outputURL.deletingLastPathComponent().appendingPathComponent("AppIcon.iconset")
try? fileManager.removeItem(at: iconsetURL)
try fileManager.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

for spec in specs {
    try renderIconPNG(pixels: spec.pixels, to: iconsetURL.appendingPathComponent(spec.filename))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try process.run()
process.waitUntilExit()

if process.terminationStatus != 0 {
    exit(process.terminationStatus)
}

try? fileManager.removeItem(at: iconsetURL)
print("Generated \(outputURL.path)")
