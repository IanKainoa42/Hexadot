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

/// Slug (set by the UI test) paired with the caption that sells it.
let shotList = [
    ("01-one-tap-flips-the-board", "One tap flips the board"),
    ("02-chains-you-can-watch-detonate", "Chains you can watch detonate"),
    ("03-twenty-nine-burst-chain", "Set off a 29-hex chain"),
    ("04-five-ways-to-bend-a-turn", "Five ways to bend a turn"),
    ("05-the-board-breaks-as-you-play", "The board breaks as you play"),
    ("06-up-to-four-players", "Four colours, one board"),
    ("07-take-the-whole-board", "Take the whole board"),
]

// Each slug already starts with its ordering prefix, which is also what App Store
// Connect sorts on, so it carries straight into the output name.
let shots: [Shot] = shotList.flatMap { slug, caption in
    [
        Shot(source: "iphone-\(slug).png", output: "iPhone65_\(slug).png",
             caption: caption, width: 1284, height: 2778, bandHeight: 430),
        Shot(source: "ipad-\(slug).png", output: "iPadPro13_\(slug).png",
             caption: caption, width: 2064, height: 2752, bandHeight: 390),
    ]
}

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

    // The artwork sits strictly BELOW the caption band rather than full-bleed behind it.
    // Drawing it behind a translucent band let the simulator clock and status bar show
    // through the caption, which is what made the previous shots look unfinished.
    let contentHeight = CGFloat(shot.height - shot.bandHeight)
    let statusBar = sourcePixels.height * 0.045
    // Anchor to the top of the app content and let the bottom fall off the frame: the
    // portrait layout has a lot of empty space under the rules list that nobody needs.
    let keepHeight = min(sourcePixels.height - statusBar,
                         sourcePixels.width * contentHeight / CGFloat(shot.width))
    let crop = NSRect(
        x: 0,
        y: sourcePixels.height - statusBar - keepHeight,
        width: sourcePixels.width,
        height: keepHeight
    )
    let destination = NSRect(x: 0, y: 0, width: CGFloat(shot.width), height: contentHeight)
    source.draw(in: destination, from: crop, operation: .sourceOver, fraction: 1)

    // Solid band — no bleed-through, no gradient hiding a hard edge that isn't visible
    // anyway against the app's near-black background.
    let band = NSRect(x: 0, y: shot.height - shot.bandHeight, width: shot.width, height: shot.bandHeight)
    NSColor(calibratedRed: 0.055, green: 0.058, blue: 0.063, alpha: 1).setFill()
    band.fill()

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
