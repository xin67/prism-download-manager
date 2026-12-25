#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: generate_icons.swift <repo_root> <output_icons_dir>\n", stderr)
    exit(1)
}

let repoRoot = URL(fileURLWithPath: CommandLine.arguments[1])
let outDir = URL(fileURLWithPath: CommandLine.arguments[2])
let lightSetDir = outDir.appendingPathComponent("AppIcon.iconset")
let darkSetDir = outDir.appendingPathComponent("AppIcon-Dark.iconset")

try FileManager.default.createDirectory(at: lightSetDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: darkSetDir, withIntermediateDirectories: true)

let sourcesDir = repoRoot.appendingPathComponent("macos/Resources/IconSources")
let lightMasterURL = sourcesDir.appendingPathComponent("AppIcon-Light-1024.png")
let darkMasterURL = sourcesDir.appendingPathComponent("AppIcon-Dark-1024.png")

func loadCGImage(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

guard let lightMaster = loadCGImage(lightMasterURL) else {
    fputs("ERROR: Missing Light master icon at \(lightMasterURL.path)\n", stderr)
    exit(1)
}
guard let darkMaster = loadCGImage(darkMasterURL) else {
    fputs("ERROR: Missing Dark master icon at \(darkMasterURL.path)\n", stderr)
    exit(1)
}

func renderIcon(pixelSize: Int, dark: Bool) -> CGImage? {
    let source = dark ? darkMaster : lightMaster
    if source.width == pixelSize && source.height == pixelSize {
        return source
    }
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    ctx.draw(source, in: CGRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    return ctx.makeImage()
}

func writePNG(_ img: CGImage, to url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw NSError(domain: "IconGen", code: 1)
    }
    CGImageDestinationAddImage(dest, img, nil)
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "IconGen", code: 2)
    }
}

let slots: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func writeICNS(dark: Bool, to url: URL) throws {
    let icnsSizes = [16, 32, 64, 128, 256, 512, 1024]
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL,
        "com.apple.icns" as CFString,
        icnsSizes.count,
        nil
    ) else {
        throw NSError(domain: "IconGen", code: 3)
    }
    for px in icnsSizes {
        if let img = renderIcon(pixelSize: px, dark: dark) {
            let dpi = (px == 32 || px == 64 || px == 256 || px == 512 || px == 1024) ? 144 : 72
            let props: [CFString: Any] = [
                kCGImagePropertyDPIWidth: dpi,
                kCGImagePropertyDPIHeight: dpi,
            ]
            CGImageDestinationAddImage(dest, img, props as CFDictionary)
        }
    }
    if !CGImageDestinationFinalize(dest) {
        throw NSError(domain: "IconGen", code: 4)
    }
}

for slot in slots {
    if let lightImg = renderIcon(pixelSize: slot.px, dark: false) {
        try writePNG(lightImg, to: lightSetDir.appendingPathComponent(slot.name))
    }
    if let darkImg = renderIcon(pixelSize: slot.px, dark: true) {
        try writePNG(darkImg, to: darkSetDir.appendingPathComponent(slot.name))
    }
}

try writeICNS(dark: false, to: outDir.appendingPathComponent("AppIcon.icns"))
try writeICNS(dark: true, to: outDir.appendingPathComponent("AppIcon-Dark.icns"))
print("Generated Light & Dark macOS 26 icons from custom Liquid Glass masters in \(outDir.path)")
