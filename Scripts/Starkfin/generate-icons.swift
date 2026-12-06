//
// Starkfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Starkfin contributors
//

// Regenerates Starkfin's tvOS icon layers and Top Shelf images in place, keeping each PNG's pixel size.
// Usage: swift Scripts/Starkfin/generate-icons.swift "Swiftfin tvOS/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets" [Design]
//        swift Scripts/Starkfin/generate-icons.swift --ios Swiftfin/Resources/Assets.xcassets Design
// With a design folder, its logo-mark.png (transparent), wordmark.png (transparent), icon-background.png and
// topshelf-background.png replace the drawn artwork; any that are missing fall back to the drawn version.

import AppKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

let backgroundTop = rgb(0x1D2635)
let backgroundBottom = rgb(0x111827)
let accent = rgb(0x5D55E7)
let accentLight = rgb(0x8B85FF)

enum Role { case back, front, shelf }

func pixelSize(of url: URL) -> (width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int
    else { return nil }

    return (width, height)
}

func colorContext(_ width: Int, _ height: Int) -> CGContext {
    CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
}

func drawBackground(_ context: CGContext, width: CGFloat, height: CGFloat) {
    // CoreGraphics origin is bottom-left: dark until 35% up, then lighten towards the top.
    let linear = CGGradient(
        colorsSpace: sRGB,
        colors: [backgroundBottom, backgroundBottom, backgroundTop] as CFArray,
        locations: [0, 0.35, 1]
    )!
    context.drawLinearGradient(linear, start: .zero, end: CGPoint(x: 0, y: height), options: [])

    let glow = CGGradient(colorsSpace: sRGB, colors: [rgb(0x5D55E7, 0.45), rgb(0x5D55E7, 0)] as CFArray, locations: [0, 1])!
    let center = CGPoint(x: width / 2, y: height / 2)
    context.drawRadialGradient(
        glow,
        startCenter: center,
        startRadius: 0,
        endCenter: center,
        endRadius: max(width, height) * 0.45,
        options: []
    )
}

/// A DeviceGray mask (white text on black) suitable for `CGContext.clip(to:mask:)`.
func textMask(_ text: String, pointSize: CGFloat, width: Int, height: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
    )!
    context.setFillColor(gray: 0, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    var font = NSFont.systemFont(ofSize: pointSize, weight: .black)
    if let rounded = font.fontDescriptor.withDesign(.rounded) {
        font = NSFont(descriptor: rounded, size: pointSize) ?? font
    }
    let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor.white])
    let size = string.size()
    string.draw(at: NSPoint(x: (CGFloat(width) - size.width) / 2, y: (CGFloat(height) - size.height) / 2))
    NSGraphicsContext.restoreGraphicsState()

    return context.makeImage()!
}

func fillText(_ context: CGContext, _ text: String, pointSize: CGFloat, width: Int, height: Int, fill: (CGContext) -> Void) {
    let mask = textMask(text, pointSize: pointSize, width: width, height: height)
    context.saveGState()
    context.clip(to: CGRect(x: 0, y: 0, width: width, height: height), mask: mask)
    fill(context)
    context.restoreGState()
}

func loadImage(_ url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }

    return CGImageSourceCreateImageAtIndex(source, 0, nil)
}

/// Crops away the fully transparent border, so the mark's visible edges decide its placement.
func trimTransparent(_ image: CGImage) -> CGImage {
    let width = image.width, height = image.height
    let context = colorContext(width, height)
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return image }

    let bytesPerRow = context.bytesPerRow
    var minX = width, minY = height, maxX = -1, maxY = -1
    for y in 0 ..< height {
        for x in 0 ..< width where data[y * bytesPerRow + x * 4 + 3] > 8 {
            minX = min(minX, x)
            maxX = max(maxX, x)
            minY = min(minY, y)
            maxY = max(maxY, y)
        }
    }
    guard maxX >= minX else { return image }

    // The bitmap's rows run top-down, matching CGImage cropping coordinates.
    return image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) ?? image
}

func draw(_ image: CGImage, in context: CGContext, rect: CGRect, fill: Bool) {
    let imageWidth = CGFloat(image.width), imageHeight = CGFloat(image.height)
    let scale = fill
        ? max(rect.width / imageWidth, rect.height / imageHeight)
        : min(rect.width / imageWidth, rect.height / imageHeight)
    let size = CGSize(width: imageWidth * scale, height: imageHeight * scale)
    context.saveGState()
    context.clip(to: rect)
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
    context.restoreGState()
}

/// The lockup's proportions, relative to the mark's height: the gap after the mark and the wordmark's height.
let lockupGap: CGFloat = 0.3
let lockupWordmarkHeight: CGFloat = 0.55

/// The lockup's width for a mark `markHeight` tall: the mark, the gap, then the wordmark image.
func lockupWidth(mark: CGImage, wordmark: CGImage, markHeight: CGFloat) -> CGFloat {
    let markWidth = markHeight * CGFloat(mark.width) / CGFloat(mark.height)
    let wordmarkWidth = markHeight * lockupWordmarkHeight * CGFloat(wordmark.width) / CGFloat(wordmark.height)
    return markWidth + markHeight * lockupGap + wordmarkWidth
}

/// Draws the mark beside the "Starkfin" wordmark, centred as one group with the mark `markHeight` tall.
/// Without a wordmark image, the name is set in SF Pro Expanded Semibold.
func drawLockup(_ context: CGContext, mark: CGImage, wordmark: CGImage?, markHeight: CGFloat, center: CGPoint) {
    let markWidth = markHeight * CGFloat(mark.width) / CGFloat(mark.height)

    guard let wordmark else {
        let gap = markHeight * 0.2
        let font = NSFont.systemFont(ofSize: markHeight * 0.67, weight: .semibold, width: .expanded)
        let string = NSAttributedString(string: "Starkfin", attributes: [.font: font, .foregroundColor: NSColor.white])
        let textSize = string.size()

        let left = center.x - (markWidth + gap + textSize.width) / 2
        draw(mark, in: context, rect: CGRect(x: left, y: center.y - markHeight / 2, width: markWidth, height: markHeight), fill: false)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        string.draw(at: NSPoint(x: left + markWidth + gap, y: center.y - textSize.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        return
    }

    let wordmarkHeight = markHeight * lockupWordmarkHeight
    let wordmarkWidth = wordmarkHeight * CGFloat(wordmark.width) / CGFloat(wordmark.height)
    let left = center.x - lockupWidth(mark: mark, wordmark: wordmark, markHeight: markHeight) / 2
    draw(mark, in: context, rect: CGRect(x: left, y: center.y - markHeight / 2, width: markWidth, height: markHeight), fill: false)
    draw(
        wordmark,
        in: context,
        rect: CGRect(
            x: left + markWidth + markHeight * lockupGap,
            y: center.y - wordmarkHeight / 2,
            width: wordmarkWidth,
            height: wordmarkHeight
        ),
        fill: false
    )
}

func writePNG(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination), "failed to write \(url.path)")
}

/// Starkfin for iOS (iOS foundation plan, Task 2): the iOS app icon and the in-app images, from the design
/// folder, into the iOS asset catalog. The tvOS brand assets are not touched.
/// - `StarkfinAppIcon`: one opaque 1024 px square (Xcode makes every size from it): the icon background with the
///   mark at 60%.
/// - `StarkfinMark` (96 pt), `StarkfinWordmark` (54 pt) and `StarkfinLogo` (the 400 pt lockup), at 1x, 2x and 3x,
///   for `StarkfinWordmark` and `ImageResource.formLogo`, as on tvOS.
func generateIOS(catalog: URL, design: URL) throws {
    guard let mark = loadImage(design.appendingPathComponent("logo-mark.png")).map(trimTransparent),
          let background = loadImage(design.appendingPathComponent("icon-background.png"))
    else {
        fatalError("the design folder needs logo-mark.png and icon-background.png")
    }

    let wordmark = loadImage(design.appendingPathComponent("wordmark.png")).map(trimTransparent)

    func folder(_ name: String) throws -> URL {
        let url = catalog.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func writeContents(_ entries: [String], to folder: URL) throws {
        let contents = """
        {
          "images" : [
        \(entries.joined(separator: ",\n"))
          ],
          "info" : { "author" : "xcode", "version" : 1 }
        }

        """
        try contents.write(to: folder.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    }

    func scaled(_ source: CGImage, height: Int) -> CGImage {
        let width = Int((CGFloat(height) * CGFloat(source.width) / CGFloat(source.height)).rounded())
        let context = colorContext(width, height)
        draw(source, in: context, rect: CGRect(x: 0, y: 0, width: width, height: height), fill: false)
        return context.makeImage()!
    }

    func imageset(_ name: String, image: (Int) -> CGImage) throws {
        let setFolder = try folder("\(name).imageset")
        var entries: [String] = []
        for scale in 1 ... 3 {
            let file = scale == 1 ? "\(name).png" : "\(name)@\(scale)x.png"
            let picture = image(scale)
            writePNG(picture, to: setFolder.appendingPathComponent(file))
            entries.append(#"    { "filename" : "\#(file)", "idiom" : "universal", "scale" : "\#(scale)x" }"#)
            print("\(name) \(picture.width)x\(picture.height) \(file)")
        }
        try writeContents(entries, to: setFolder)
    }

    // The app icon has no alpha channel: App Store Connect refuses a transparent one.
    let side = 1024
    let icon = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    let canvas = CGRect(x: 0, y: 0, width: side, height: side)
    draw(background, in: icon, rect: canvas, fill: true)
    draw(mark, in: icon, rect: canvas.insetBy(dx: CGFloat(side) * 0.2, dy: CGFloat(side) * 0.2), fill: false)
    let iconFolder = try folder("StarkfinAppIcon.appiconset")
    writePNG(icon.makeImage()!, to: iconFolder.appendingPathComponent("icon-1024.png"))
    try writeContents(
        [#"    { "filename" : "icon-1024.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" }"#],
        to: iconFolder
    )
    print("StarkfinAppIcon 1024x1024 icon-1024.png")

    try imageset("StarkfinMark") { scaled(mark, height: 96 * $0) }

    if let wordmark {
        try imageset("StarkfinWordmark") { scaled(wordmark, height: 54 * $0) }
        try imageset("StarkfinLogo") { scale in
            let width = 400 * CGFloat(scale)
            let markHeight = width / lockupWidth(mark: mark, wordmark: wordmark, markHeight: 1)
            let context = colorContext(Int(width), Int(markHeight.rounded()))
            drawLockup(
                context,
                mark: mark,
                wordmark: wordmark,
                markHeight: markHeight,
                center: CGPoint(x: width / 2, y: markHeight / 2)
            )
            return context.makeImage()!
        }
    } else {
        try imageset("StarkfinLogo") { scaled(mark, height: 400 * $0) }
    }
}

if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--ios" {
    try generateIOS(
        catalog: URL(fileURLWithPath: CommandLine.arguments[2]),
        design: URL(fileURLWithPath: CommandLine.arguments[3])
    )
    exit(0)
}

guard (2 ... 3).contains(CommandLine.arguments.count) else {
    fatalError("usage: generate-icons.swift <path to .brandassets> [design folder]")
}

let root = URL(fileURLWithPath: CommandLine.arguments[1])
let design = CommandLine.arguments.count == 3 ? URL(fileURLWithPath: CommandLine.arguments[2]) : nil
let logoMark = design.flatMap { loadImage($0.appendingPathComponent("logo-mark.png")) }.map(trimTransparent)
let wordmark = design.flatMap { loadImage($0.appendingPathComponent("wordmark.png")) }.map(trimTransparent)
let iconBackground = design.flatMap { loadImage($0.appendingPathComponent("icon-background.png")) }
let shelfBackground = design.flatMap { loadImage($0.appendingPathComponent("topshelf-background.png")) }
let pngs = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
    .compactMap { $0 as? URL }
    .filter { $0.pathExtension == "png" }

precondition(!pngs.isEmpty, "no PNGs found under \(root.path)")

for url in pngs {
    let path = url.path
    // Match on the path below the root, since the root's own name contains "Top Shelf".
    let relative = String(path.dropFirst(root.path.count))
    let role: Role = relative.contains("Top Shelf") ? .shelf : relative.contains("Back.imagestacklayer") ? .back : .front
    guard let (width, height) = pixelSize(of: url) else { fatalError("unreadable \(path)") }

    let context = colorContext(width, height)
    let w = CGFloat(width), h = CGFloat(height)

    let canvas = CGRect(x: 0, y: 0, width: w, height: h)

    switch role {
    case .back:
        if let iconBackground {
            draw(iconBackground, in: context, rect: canvas, fill: true)
        } else {
            drawBackground(context, width: w, height: h)
        }

    case .front:
        if let logoMark {
            draw(logoMark, in: context, rect: canvas.insetBy(dx: w * 0.08, dy: h * 0.08), fill: false)
        } else {
            fillText(context, "S", pointSize: h * 0.85, width: width, height: height) { context in
                let gradient = CGGradient(colorsSpace: sRGB, colors: [accentLight, accent] as CFArray, locations: [0, 1])!
                context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: h), end: .zero, options: [])
            }
        }

    case .shelf:
        if let shelfBackground {
            draw(shelfBackground, in: context, rect: canvas, fill: true)
        } else {
            drawBackground(context, width: w, height: h)
        }
        if let logoMark {
            drawLockup(context, mark: logoMark, wordmark: wordmark, markHeight: h * 0.3, center: CGPoint(x: w / 2, y: h / 2))
        } else {
            fillText(context, "Starkfin", pointSize: h * 0.2, width: width, height: height) { context in
                context.setFillColor(rgb(0xFFFFFF))
                context.fill(canvas)
            }
        }
    }

    writePNG(context.makeImage()!, to: url)
    print("\(role) \(width)x\(height) \(url.lastPathComponent)")
}

func writeImageset(_ name: String, sizes: [(scale: Int, file: String, image: CGImage)]) throws {
    let imageset = root.deletingLastPathComponent().appendingPathComponent("\(name).imageset")
    try FileManager.default.createDirectory(at: imageset, withIntermediateDirectories: true)

    for size in sizes {
        writePNG(size.image, to: imageset.appendingPathComponent(size.file))
        print("\(name) \(size.image.width)x\(size.image.height) \(size.file)")
    }

    let images = sizes.map { #"    { "filename" : "\#($0.file)", "idiom" : "tv", "scale" : "\#($0.scale)x" }"# }
    let contents = """
    {
      "images" : [
    \(images.joined(separator: ",\n"))
      ],
      "info" : { "author" : "xcode", "version" : 1 }
    }

    """
    try contents.write(to: imageset.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
}

/// `image` scaled to `height` pixels tall, on a transparent canvas.
func resized(_ image: CGImage, height: Int) -> CGImage {
    let width = Int((CGFloat(height) * CGFloat(image.width) / CGFloat(image.height)).rounded())
    let context = colorContext(width, height)
    draw(image, in: context, rect: CGRect(x: 0, y: 0, width: width, height: height), fill: false)
    return context.makeImage()!
}

// In-app images beside the brand assets, at 1x and 2x so the small ones stay cheap to decode:
// - `StarkfinMark`: the mark for `StarkfinWordmark` (up to 96 pt tall).
// - `StarkfinWordmark`: the wordmark image for `StarkfinWordmark` (up to 54 pt tall, 0.55 of the mark).
// - `StarkfinLogo`: the settings pages' side image (400 pt wide): the lockup, or the mark alone without a wordmark.
if let logoMark {
    try writeImageset(
        "StarkfinMark",
        sizes: [1, 2].map { (scale: $0, file: $0 == 1 ? "mark.png" : "mark@2x.png", image: resized(logoMark, height: 96 * $0)) }
    )

    if let wordmark {
        try writeImageset(
            "StarkfinWordmark",
            sizes: [1, 2].map { (scale: $0, file: $0 == 1 ? "wordmark.png" : "wordmark@2x.png", image: resized(wordmark, height: 54 * $0)) }
        )

        try writeImageset("StarkfinLogo", sizes: [1, 2].map { scale in
            let width = 400 * CGFloat(scale)
            let markHeight = width / lockupWidth(mark: logoMark, wordmark: wordmark, markHeight: 1)
            let context = colorContext(Int(width), Int(markHeight.rounded()))
            drawLockup(
                context,
                mark: logoMark,
                wordmark: wordmark,
                markHeight: markHeight,
                center: CGPoint(x: width / 2, y: markHeight / 2)
            )
            return (scale: scale, file: scale == 1 ? "logo.png" : "logo@2x.png", image: context.makeImage()!)
        })
    } else {
        try writeImageset(
            "StarkfinLogo",
            sizes: [1, 2].map { (scale: $0, file: $0 == 1 ? "mark.png" : "mark@2x.png", image: resized(logoMark, height: 400 * $0)) }
        )
    }
}
