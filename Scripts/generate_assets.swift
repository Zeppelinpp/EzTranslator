#!/usr/bin/env swift

import AppKit
import ImageIO
import UniformTypeIdentifiers

let projectDirectory = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
let brandingDirectory = projectDirectory.appendingPathComponent("docs/branding")
let outputDirectory = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "GeneratedAssets")
try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

struct AssetRenderError: LocalizedError {
    let file: URL

    var errorDescription: String? {
        "Could not render \(file.path)"
    }
}

func renderPNG(named name: String, to filename: String, scale: Int = 1) throws {
    let source = brandingDirectory.appendingPathComponent(name)
    let destination = outputDirectory.appendingPathComponent(filename)
    guard let image = NSImage(contentsOf: source) else {
        throw AssetRenderError(file: source)
    }

    let width = Int(image.size.width) * scale
    let height = Int(image.size.height) * scale
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          ) else {
        throw AssetRenderError(file: source)
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()

    guard let rendered = context.makeImage(),
          let png = CGImageDestinationCreateWithURL(destination as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw AssetRenderError(file: destination)
    }
    CGImageDestinationAddImage(png, rendered, nil)
    guard CGImageDestinationFinalize(png) else {
        throw AssetRenderError(file: destination)
    }
}

try renderPNG(named: "eztranslator-logo.svg", to: "AppIcon-1024.png")
try renderPNG(named: "eztranslator-logo.svg", to: "AppIcon-2048.png", scale: 2)
try renderPNG(named: "eztranslator-logo.svg", to: "AppIcon-4096.png", scale: 4)
try renderPNG(named: "eztranslator-menu-bar.svg", to: "StatusBarIconTemplate.png", scale: 2)
