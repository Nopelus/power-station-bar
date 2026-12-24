#!/usr/bin/env swift
//
// Builds the app icon from its vector sources.
//
//   swift scripts/make-icon.swift
//
// Reads   Resources/AppIcon.svg     every size from 64 px up
//         Resources/AppIcon-32.svg  32 px, simplified and pixel-aligned
// Writes  Resources/AppIcon.icns    16 to 512 pt; see buildIcon for the two sizes left out
//         docs/images/icon.png      512 px with transparency, for the README
//
// Needs only macOS and the Command Line Tools: AppKit draws the SVG, iconutil packs the .icns.

import AppKit

struct IconError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appendingPathComponent("Resources")

func source(forPixels pixels: Int) -> URL {
    resources.appendingPathComponent(pixels == 32 ? "AppIcon-32.svg" : "AppIcon.svg")
}

/// Draws the matching vector source into a square sRGB bitmap and returns it as PNG data.
func renderPNG(pixels: Int) throws -> Data {
    let url = source(forPixels: pixels)
    guard let image = NSImage(contentsOf: url) else {
        throw IconError("Cannot read \(url.path)")
    }
    guard
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else {
        throw IconError("Cannot create a \(pixels) px bitmap")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.restoreGraphicsState()

    guard
        let bitmap = context.makeImage(),
        let png = NSBitmapImageRep(cgImage: bitmap).representation(using: .png, properties: [:])
    else {
        throw IconError("Cannot encode the \(pixels) px image")
    }
    return png
}

func packIcon(from iconset: URL, to icns: URL) throws {
    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["--convert", "icns", "--output", icns.path, iconset.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw IconError("iconutil failed with status \(iconutil.terminationStatus)")
    }
}

func buildIcon() throws {
    let files = FileManager.default
    let workspace = files.temporaryDirectory.appendingPathComponent("make-icon-\(UUID().uuidString)")
    let iconset = workspace.appendingPathComponent("AppIcon.iconset")
    try files.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: workspace) }

    for points in [16, 32, 128, 256, 512] {
        // macOS 26 puts a grey tile behind 16 and 32 px images on non-Retina displays.
        // Without them it scales a larger image down, which stays clean.
        for scale in points <= 32 ? [2] : [1, 2] {
            let suffix = scale == 1 ? "" : "@\(scale)x"
            let file = iconset.appendingPathComponent("icon_\(points)x\(points)\(suffix).png")
            try renderPNG(pixels: points * scale).write(to: file)
        }
    }

    let icns = resources.appendingPathComponent("AppIcon.icns")
    try packIcon(from: iconset, to: icns)
    print("Wrote \(icns.path)")

    let images = root.appendingPathComponent("docs/images")
    try files.createDirectory(at: images, withIntermediateDirectories: true)
    let readmeIcon = images.appendingPathComponent("icon.png")
    try renderPNG(pixels: 512).write(to: readmeIcon)
    print("Wrote \(readmeIcon.path)")
}

do {
    try buildIcon()
} catch {
    FileHandle.standardError.write(Data("make-icon: \(error.localizedDescription)\n".utf8))
    exit(1)
}
