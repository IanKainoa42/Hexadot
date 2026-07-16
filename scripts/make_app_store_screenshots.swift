#!/usr/bin/env swift

import AppKit

struct Shot {
    let source: String
    let output: String
    let caption: String
    let width: Int
    let height: Int
    let bandHeight: Int
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let sourceRoot = root.appendingPathComponent("fastlane/screenshot_sources")
let outputRoot = root.appendingPathComponent("fastlane/screenshots/en-US")

let shots = [
    Shot(source: "iphone-board.png", output: "iPhone65_01_board.png", caption: "One move can change everything", width: 1284, height: 2778, bandHeight: 430),
    Shot(source: "iphone-settings.png", output: "iPhone65_02_settings.png", caption: "Make every match your own", width: 1284, height: 2778, bandHeight: 430),
    Shot(source: "iphone-rules.png", output: "iPhone65_03_rules.png", caption: "Simple rules. Deep strategy.", width: 1284, height: 2778, bandHeight: 430),
    Shot(source: "ipad-board.png", output: "iPadPro13_01_board.png", caption: "One move can change everything", width: 2064, height: 2752, bandHeight: 390),
    Shot(source: "ipad-settings.png", output: "iPadPro13_02_settings.png", caption: "Make every match your own", width: 2064, height: 2752, bandHeight: 390),
    Shot(source: "ipad-rules.png", output: "iPadPro13_03_rules.png", caption: "Simple rules. Deep strategy.", width: 2064, height: 2752, bandHeight: 390),
]

try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)

for shot in shots {
    let sourceURL = sourceRoot.appendingPathComponent(shot.source)
    let outputURL = outputRoot.appendingPathComponent(shot.output)
    guard let source = NSImage(contentsOf: sourceURL) else {
        fatalError("Unable to load \(sourceURL.path)")
    }
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: shot.width,
        pixelsHigh: shot.height,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        fatalError("Unable to create bitmap for \(shot.output)")
    }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Unable to create graphics context for \(shot.output)")
    }
    NSGraphicsContext.current = context
    context.imageInterpolation = .high

    let target = NSRect(x: 0, y: 0, width: shot.width, height: shot.height)
    NSColor(calibratedRed: 0.055, green: 0.058, blue: 0.063, alpha: 1).setFill()
    target.fill()

    let sourcePixels = source.representations.first.map {
        NSSize(width: $0.pixelsWide, height: $0.pixelsHigh)
    } ?? source.size
    let sourceAspect = sourcePixels.width / sourcePixels.height
    let targetAspect = CGFloat(shot.width) / CGFloat(shot.height)
    var crop = NSRect(origin: .zero, size: sourcePixels)
    if sourceAspect > targetAspect {
        let cropWidth = sourcePixels.height * targetAspect
        crop.origin.x = (sourcePixels.width - cropWidth) / 2
        crop.size.width = cropWidth
    } else {
        let cropHeight = sourcePixels.width / targetAspect
        crop.origin.y = (sourcePixels.height - cropHeight) / 2
        crop.size.height = cropHeight
    }
    source.draw(in: target, from: crop, operation: .sourceOver, fraction: 1)

    let band = NSRect(x: 0, y: shot.height - shot.bandHeight, width: shot.width, height: shot.bandHeight)
    let gradient = NSGradient(colorsAndLocations:
        (NSColor(calibratedRed: 0.055, green: 0.058, blue: 0.063, alpha: 0.99), 0),
        (NSColor(calibratedRed: 0.072, green: 0.076, blue: 0.083, alpha: 0.96), 0.72),
        (NSColor(calibratedRed: 0.055, green: 0.058, blue: 0.063, alpha: 0), 1)
    )!
    gradient.draw(in: band, angle: -90)

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let kickerSize = CGFloat(shot.width) * 0.026
    let captionSize = CGFloat(shot.width) * (shot.width > 1500 ? 0.055 : 0.060)
    let kicker = NSAttributedString(string: "HEXADOT", attributes: [
        .font: NSFont.systemFont(ofSize: kickerSize, weight: .semibold),
        .foregroundColor: NSColor(calibratedRed: 0.18, green: 0.83, blue: 0.95, alpha: 1),
        .kern: kickerSize * 0.18,
        .paragraphStyle: paragraph,
    ])
    let caption = NSAttributedString(string: shot.caption, attributes: [
        .font: NSFont.systemFont(ofSize: captionSize, weight: .bold),
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph,
    ])
    let bandOriginY = CGFloat(shot.height - shot.bandHeight)
    let kickerRect = NSRect(
        x: 40,
        y: bandOriginY + CGFloat(shot.bandHeight) * 0.62,
        width: CGFloat(shot.width - 80),
        height: kickerSize * 1.5
    )
    let captionRect = NSRect(
        x: 56,
        y: bandOriginY + CGFloat(shot.bandHeight) * 0.25,
        width: CGFloat(shot.width - 112),
        height: captionSize * 1.8
    )
    kicker.draw(in: kickerRect)
    caption.draw(in: captionRect)

    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Unable to encode \(shot.output)")
    }
    try png.write(to: outputURL, options: .atomic)
    print("Wrote \(shot.output) (\(shot.width)x\(shot.height))")
}
