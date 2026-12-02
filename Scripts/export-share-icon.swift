#!/usr/bin/xcrun swift
// Flatten the current visionOS app icon for ShareLink and GroupActivities previews.
// Usage: xcrun swift Scripts/export-share-icon.swift [repository-root]
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("YachtDice/Assets.xcassets")
let stack = assets.appendingPathComponent("AppIcon.solidimagestack")
struct Stack: Decodable {
    struct Layer: Decodable { let filename: String }
    let layers: [Layer]
}
let manifest = try JSONDecoder().decode(Stack.self, from: Data(contentsOf: stack.appendingPathComponent("Contents.json")))
let layers = try manifest.layers.reversed().map { layer -> CGImage in
    let directory = stack.appendingPathComponent(layer.filename).appendingPathComponent("Content.imageset")
    struct Images: Decodable {
        struct Entry: Decodable { let filename: String? }
        let images: [Entry]
    }
    let images = try JSONDecoder().decode(Images.self, from: Data(contentsOf: directory.appendingPathComponent("Contents.json")))
    guard let filename = images.images.compactMap(\.filename).first,
          let source = CGImageSourceCreateWithURL(directory.appendingPathComponent(filename) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fatalError("Cannot read app icon layer: \(layer.filename)")
    }
    return image
}
guard let background = layers.first,
      let context = CGContext(data: nil, width: background.width, height: background.height,
                              bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("Cannot create share icon canvas")
}
let bounds = CGRect(x: 0, y: 0, width: background.width, height: background.height)
for layer in layers { context.draw(layer, in: bounds) }
let output = assets.appendingPathComponent("SharePlayIcon.imageset/SharePlayIcon.png")
guard let image = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Cannot create share icon output")
}
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Cannot save share icon") }
print(output.path)
