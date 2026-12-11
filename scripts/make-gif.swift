// EpsonOs Print - Copyright (c) 2026 CDAV.IO - https://github.com/CDAVIO/EpsonOs-Print
// Free. Not for sale and not for commercial use. License: PolyForm Noncommercial 1.0.0 (see LICENSE).

// Joins screenshots into one small animated GIF for the README.
// Usage: swift scripts/make-gif.swift <output.gif> <seconds per picture> <picture.png> ...
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let arguments = CommandLine.arguments
guard arguments.count >= 4, let seconds = Double(arguments[2]) else {
    print("usage: make-gif.swift <output.gif> <seconds> <picture.png> ...")
    exit(1)
}
let output = URL(fileURLWithPath: arguments[1])
let pictures = arguments.dropFirst(3).map { URL(fileURLWithPath: $0) }
let width = 940

guard let destination = CGImageDestinationCreateWithURL(
    output as CFURL, UTType.gif.identifier as CFString, pictures.count, nil
) else {
    print("cannot create \(output.path)")
    exit(1)
}
CGImageDestinationSetProperties(destination, [
    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
] as CFDictionary)

for picture in pictures {
    guard let source = CGImageSourceCreateWithURL(picture as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        print("cannot read \(picture.path)")
        exit(1)
    }
    let height = image.height * width / image.width
    let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    CGImageDestinationAddImage(destination, context.makeImage()!, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: seconds],
    ] as CFDictionary)
}
print(CGImageDestinationFinalize(destination) ? output.path : "failed")
