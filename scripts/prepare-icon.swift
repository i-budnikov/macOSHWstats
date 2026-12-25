#!/usr/bin/env swift
// Makes the full-bleed icon layer from the source picture: crops to its rounded square and
// replaces the checkerboard left in the corners with the mirrored navy texture.
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let source = root.appending(path: "Resources/AppIconSource.jpg")
let output = root.appending(path: "Resources/AppIcon.icon/Assets/artwork.png")
// The rounded square spans x 47...977, y 41...981 of the 1024 px source.
let crop = CGRect(x: 42, y: 41, width: 940, height: 940)
let fringe = 5

let image = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(source as CFURL, nil)!, 0, nil)!
let side = Int(crop.width)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func context(_ side: Int) -> CGContext {
    CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
}
let canvas = context(side)
canvas.draw(image.cropping(to: crop)!, in: CGRect(x: 0, y: 0, width: side, height: side))
let pixels = canvas.data!.bindMemory(to: UInt8.self, capacity: side * side * 4)

// The background is whatever is light and connected to the border.
var background = [Bool](repeating: false, count: side * side)
var queue = (0..<side).flatMap { [($0, 0), ($0, side - 1), (0, $0), (side - 1, $0)] }
while let (x, y) = queue.popLast() {
    guard (0..<side).contains(x), (0..<side).contains(y), !background[y * side + x] else { continue }
    let p = (y * side + x) * 4
    guard Int(pixels[p]) + Int(pixels[p + 1]) + Int(pixels[p + 2]) > 3 * 128 else { continue }
    background[y * side + x] = true
    queue += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
}
// Grow it over the antialiased edge.
for _ in 0..<fringe {
    let previous = background
    for y in 0..<side {
        for x in 0..<side where !previous[y * side + x] {
            background[y * side + x] = (x > 0 && previous[y * side + x - 1]) || (x < side - 1 && previous[y * side + x + 1])
                || (y > 0 && previous[(y - 1) * side + x]) || (y < side - 1 && previous[(y + 1) * side + x])
        }
    }
}

let center = Double(side - 1) / 2
for y in 0..<side {
    for x in 0..<side where background[y * side + x] {
        let distance = hypot(center - Double(x), center - Double(y))
        let step = ((center - Double(x)) / distance, (center - Double(y)) / distance)
        func index(_ t: Double) -> Int {
            let px = min(max(Int((Double(x) + step.0 * t).rounded()), 0), side - 1)
            let py = min(max(Int((Double(y) + step.1 * t).rounded()), 0), side - 1)
            return py * side + px
        }
        var edge = 0.0
        while background[index(edge)] { edge += 1 }
        var sample = index(2 * edge + 2)
        if background[sample] { sample = index(edge + 2) }
        for channel in 0..<3 { pixels[(y * side + x) * 4 + channel] = pixels[sample * 4 + channel] }
    }
}

let full = context(1024)
full.interpolationQuality = .high
full.draw(canvas.makeImage()!, in: CGRect(x: 0, y: 0, width: 1024, height: 1024))
let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, full.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("cannot write \(output.path)") }
