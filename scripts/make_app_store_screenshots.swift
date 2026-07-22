#!/usr/bin/env swift

import AppKit

struct Palette {
    let red: CGFloat
    let green: CGFloat
    let blue: CGFloat

    var color: NSColor {
        NSColor(calibratedRed: red, green: green, blue: blue, alpha: 1)
    }
}

struct ShotCopy {
    let slug: String
    let chapter: String
    let headline: String
    let detail: String
    let accent: Palette
    let lessonStep: Int?
}

struct Shot {
    let source: String
    let output: String
    let copy: ShotCopy
    let width: Int
    let height: Int
    let bandHeight: Int
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let sourceRoot = root.appendingPathComponent("fastlane/screenshot_sources")
let outputRoot = root.appendingPathComponent("fastlane/screenshots/en-US")

/// The set reads as a story in App Store order. The first three images are a
/// miniature tutorial; the remaining four widen the promise of the game.
let shotList = [
    ShotCopy(
        slug: "01-one-tap-flips-the-board",
        chapter: "BUILD",
        headline: "One tap away from 29 bursts",
        detail: "Add dots to your hexes. Reach critical mass.",
        accent: Palette(red: 0.13, green: 0.83, blue: 0.94),
        lessonStep: 0
    ),
    ShotCopy(
        slug: "02-chains-you-can-watch-detonate",
        chapter: "BURST",
        headline: "Then the whole board erupts",
        detail: "A critical hex fires into every neighbor — and can trigger the next.",
        accent: Palette(red: 1.00, green: 0.75, blue: 0.22),
        lessonStep: 1
    ),
    ShotCopy(
        slug: "03-twenty-nine-burst-chain",
        chapter: "CAPTURE",
        headline: "Turn 80–80 into 147–8",
        detail: "A 29-burst chain can flip the match in seconds.",
        accent: Palette(red: 1.00, green: 0.38, blue: 0.50),
        lessonStep: 2
    ),
    ShotCopy(
        slug: "04-five-ways-to-bend-a-turn",
        chapter: "OUTPLAY",
        headline: "Five moves. Endless reversals.",
        detail: "Seed, supercharge, freeze, siphon, or shield.",
        accent: Palette(red: 1.00, green: 0.72, blue: 0.20),
        lessonStep: nil
    ),
    ShotCopy(
        slug: "05-the-board-breaks-as-you-play",
        chapter: "SURVIVE",
        headline: "Cascades can break the map",
        detail: "Cracked hexes collapse into permanent voids.",
        accent: Palette(red: 0.86, green: 0.38, blue: 0.45),
        lessonStep: nil
    ),
    ShotCopy(
        slug: "06-up-to-four-players",
        chapter: "COMPETE",
        headline: "Four colors. One survivor.",
        detail: "Solo, pass-and-play, or Game Center battles.",
        accent: Palette(red: 0.64, green: 0.48, blue: 1.00),
        lessonStep: nil
    ),
    ShotCopy(
        slug: "07-take-the-whole-board",
        chapter: "WIN",
        headline: "Own the last dot standing",
        detail: "Take the board. Replay the winning cascade.",
        accent: Palette(red: 0.13, green: 0.83, blue: 0.94),
        lessonStep: nil
    ),
]

let shots: [Shot] = shotList.flatMap { copy in
    [
        Shot(source: "iphone-\(copy.slug).png", output: "iPhone65_\(copy.slug).png",
             copy: copy, width: 1284, height: 2778, bandHeight: 520),
        Shot(source: "ipad-\(copy.slug).png", output: "iPadPro13_\(copy.slug).png",
             copy: copy, width: 2064, height: 2752, bandHeight: 480),
    ]
}

try FileManager.default.createDirectory(at: outputRoot, withIntermediateDirectories: true)

let background = NSColor(calibratedRed: 0.047, green: 0.050, blue: 0.055, alpha: 1)
let muted = NSColor(calibratedWhite: 0.70, alpha: 1)

func rectFromTop(_ top: CGFloat, height: CGFloat, canvasHeight: Int, margin: CGFloat, width: Int) -> NSRect {
    NSRect(
        x: margin,
        y: CGFloat(canvasHeight) - top - height,
        width: CGFloat(width) - margin * 2,
        height: height
    )
}

func fittedFont(
    text: String,
    initialSize: CGFloat,
    minimumSize: CGFloat,
    weight: NSFont.Weight,
    width: CGFloat,
    height: CGFloat,
    paragraph: NSParagraphStyle
) -> NSFont {
    var size = initialSize
    while size > minimumSize {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        let bounds = NSAttributedString(string: text, attributes: [
            .font: font,
            .paragraphStyle: paragraph,
        ]).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
        if bounds.height <= height { return font }
        size -= 2
    }
    return NSFont.systemFont(ofSize: minimumSize, weight: weight)
}

func drawHex(center: NSPoint, radius: CGFloat, color: NSColor, lineWidth: CGFloat) {
    let path = NSBezierPath()
    for point in 0..<6 {
        let angle = CGFloat(point) * .pi / 3 + .pi / 6
        let vertex = NSPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        point == 0 ? path.move(to: vertex) : path.line(to: vertex)
    }
    path.close()
    color.setStroke()
    path.lineWidth = lineWidth
    path.stroke()
}

func drawChapterPill(for shot: Shot, margin: CGFloat, top: CGFloat, height: CGFloat) {
    let label = "HEXADOT   •   \(shot.copy.chapter)"
    let fontSize = CGFloat(shot.width) * (shot.width > 1500 ? 0.0165 : 0.025)
    let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: shot.copy.accent.color,
        .kern: fontSize * 0.08,
    ]
    let labelSize = (label as NSString).size(withAttributes: attributes)
    let horizontalPadding = fontSize * 0.9
    let pill = NSRect(
        x: margin,
        y: CGFloat(shot.height) - top - height,
        width: labelSize.width + horizontalPadding * 2,
        height: height
    )
    let path = NSBezierPath(roundedRect: pill, xRadius: height / 2, yRadius: height / 2)
    shot.copy.accent.color.withAlphaComponent(0.13).setFill()
    path.fill()
    shot.copy.accent.color.withAlphaComponent(0.55).setStroke()
    path.lineWidth = 2
    path.stroke()
    let textRect = NSRect(
        x: pill.minX + horizontalPadding,
        y: pill.midY - labelSize.height / 2 + fontSize * 0.05,
        width: labelSize.width,
        height: labelSize.height
    )
    (label as NSString).draw(in: textRect, withAttributes: attributes)
}

func drawLessonRail(for shot: Shot, margin: CGFloat, top: CGFloat) {
    let labels = ["1  BUILD", "2  BURST", "3  CAPTURE"]
    let active = shot.copy.lessonStep
    let fontSize = CGFloat(shot.width) * (shot.width > 1500 ? 0.0145 : 0.022)
    let gap = CGFloat(shot.width) * 0.025
    let arrow = "  →  "
    let arrowAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: fontSize, weight: .medium),
        .foregroundColor: NSColor(calibratedWhite: 0.32, alpha: 1),
    ]
    let result = NSMutableAttributedString()
    for (index, label) in labels.enumerated() {
        if index > 0 { result.append(NSAttributedString(string: arrow, attributes: arrowAttributes)) }
        result.append(NSAttributedString(string: label, attributes: [
            .font: NSFont.systemFont(ofSize: fontSize, weight: index == active ? .bold : .semibold),
            .foregroundColor: index == active ? shot.copy.accent.color : NSColor(calibratedWhite: 0.52, alpha: 1),
            .kern: fontSize * 0.04,
        ]))
    }
    let measured = result.size()
    result.draw(in: NSRect(
        x: CGFloat(shot.width) - margin - measured.width,
        y: CGFloat(shot.height) - top - measured.height,
        width: measured.width + gap,
        height: measured.height
    ))
}

func drawMarketingBand(for shot: Shot) {
    let band = NSRect(
        x: 0,
        y: shot.height - shot.bandHeight,
        width: shot.width,
        height: shot.bandHeight
    )
    background.setFill()
    band.fill()

    let glow = NSGradient(colors: [
        shot.copy.accent.color.withAlphaComponent(0.24),
        shot.copy.accent.color.withAlphaComponent(0.045),
        NSColor.clear,
    ])!
    glow.draw(in: band, angle: 0)

    // Quiet board-like texture makes the marketing frame feel like part of the
    // game without competing with the headline at App Store thumbnail size.
    let radius = CGFloat(shot.width) * 0.053
    let hexColor = shot.copy.accent.color.withAlphaComponent(0.07)
    drawHex(center: NSPoint(x: CGFloat(shot.width) * 0.90, y: band.midY + radius * 0.85),
            radius: radius, color: hexColor, lineWidth: 3)
    drawHex(center: NSPoint(x: CGFloat(shot.width) * 0.96, y: band.midY - radius * 0.15),
            radius: radius * 0.72, color: hexColor, lineWidth: 3)

    let isPad = shot.width > 1500
    let margin = CGFloat(shot.width) * (isPad ? 0.055 : 0.060)
    let chapterTop = CGFloat(isPad ? 50 : 56)
    let chapterHeight = CGFloat(isPad ? 48 : 54)
    drawChapterPill(for: shot, margin: margin, top: chapterTop, height: chapterHeight)

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .left
    paragraph.lineBreakMode = .byWordWrapping
    paragraph.lineSpacing = isPad ? -2 : -1

    let headlineTop = CGFloat(isPad ? 118 : 132)
    let headlineHeight = CGFloat(isPad ? 148 : 174)
    let headlineRect = rectFromTop(
        headlineTop,
        height: headlineHeight,
        canvasHeight: shot.height,
        margin: margin,
        width: shot.width
    )
    let headlineFont = fittedFont(
        text: shot.copy.headline,
        initialSize: CGFloat(shot.width) * (isPad ? 0.052 : 0.067),
        minimumSize: CGFloat(shot.width) * (isPad ? 0.041 : 0.052),
        weight: .heavy,
        width: headlineRect.width,
        height: headlineRect.height,
        paragraph: paragraph
    )
    NSAttributedString(string: shot.copy.headline, attributes: [
        .font: headlineFont,
        .foregroundColor: NSColor.white,
        .paragraphStyle: paragraph,
        .kern: -headlineFont.pointSize * 0.025,
    ]).draw(with: headlineRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

    let detailTop = CGFloat(isPad ? 292 : 334)
    let detailHeight = CGFloat(isPad ? 70 : 86)
    let detailRect = rectFromTop(
        detailTop,
        height: detailHeight,
        canvasHeight: shot.height,
        margin: margin,
        width: shot.width
    )
    let detailFont = NSFont.systemFont(
        ofSize: CGFloat(shot.width) * (isPad ? 0.020 : 0.031),
        weight: .medium
    )
    NSAttributedString(string: shot.copy.detail, attributes: [
        .font: detailFont,
        .foregroundColor: muted,
        .paragraphStyle: paragraph,
    ]).draw(with: detailRect, options: [.usesLineFragmentOrigin, .usesFontLeading])

    if shot.copy.lessonStep != nil {
        drawLessonRail(for: shot, margin: margin, top: CGFloat(isPad ? 416 : 462))
    } else {
        let ruleY = CGFloat(shot.height - shot.bandHeight) + CGFloat(isPad ? 42 : 48)
        let rule = NSBezierPath()
        rule.move(to: NSPoint(x: margin, y: ruleY))
        rule.line(to: NSPoint(x: margin + CGFloat(shot.width) * 0.11, y: ruleY))
        shot.copy.accent.color.setStroke()
        rule.lineWidth = isPad ? 5 : 4
        rule.stroke()
    }
}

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
    background.setFill()
    target.fill()

    let sourcePixels = source.representations.first.map {
        NSSize(width: $0.pixelsWide, height: $0.pixelsHigh)
    } ?? source.size

    // The gameplay remains real capture, not a mockup. We crop only the status bar
    // and low-value bottom rules, leaving the full board and live cascade effects.
    let contentHeight = CGFloat(shot.height - shot.bandHeight)
    let statusBar = sourcePixels.height * 0.045
    let keepHeight = min(
        sourcePixels.height - statusBar,
        sourcePixels.width * contentHeight / CGFloat(shot.width)
    )
    let crop = NSRect(
        x: 0,
        y: sourcePixels.height - statusBar - keepHeight,
        width: sourcePixels.width,
        height: keepHeight
    )
    source.draw(
        in: NSRect(x: 0, y: 0, width: CGFloat(shot.width), height: contentHeight),
        from: crop,
        operation: .sourceOver,
        fraction: 1
    )

    drawMarketingBand(for: shot)

    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Unable to encode \(shot.output)")
    }
    try png.write(to: outputURL, options: .atomic)
    print("Wrote \(shot.output) (\(shot.width)x\(shot.height))")
}
