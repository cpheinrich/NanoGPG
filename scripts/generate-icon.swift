import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let resources = root.appendingPathComponent("Resources", isDirectory: true)
let iconset = resources.appendingPathComponent("NanoGPG.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> CGColor {
    CGColor(red: red / 255, green: green / 255, blue: blue / 255, alpha: 1)
}

func render(size: Int) throws -> Data {
    let scale = CGFloat(size) / 1024
    let space = CGColorSpaceCreateDeviceRGB()
    guard let context = CGContext(data: nil, width: size, height: size,
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    context.scaleBy(x: scale, y: scale)
    context.setFillColor(color(38, 44, 91))
    context.addPath(CGPath(roundedRect: CGRect(x: 48, y: 48, width: 928, height: 928),
                           cornerWidth: 210, cornerHeight: 210, transform: nil))
    context.fillPath()

    context.setFillColor(color(245, 248, 255))
    context.addPath(CGPath(roundedRect: CGRect(x: 188, y: 302, width: 648, height: 420),
                           cornerWidth: 44, cornerHeight: 44, transform: nil))
    context.fillPath()
    context.setStrokeColor(color(108, 120, 166))
    context.setLineWidth(31)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 213, y: 665))
    context.addLine(to: CGPoint(x: 512, y: 452))
    context.addLine(to: CGPoint(x: 811, y: 665))
    context.strokePath()

    // A small lock makes the encrypted-message purpose clear at Dock size.
    context.setStrokeColor(color(255, 196, 91))
    context.setLineWidth(51)
    context.addPath(CGPath(roundedRect: CGRect(x: 645, y: 327, width: 164, height: 184),
                           cornerWidth: 82, cornerHeight: 82, transform: nil))
    context.strokePath()
    context.setFillColor(color(255, 196, 91))
    context.addPath(CGPath(roundedRect: CGRect(x: 600, y: 260, width: 254, height: 180),
                           cornerWidth: 41, cornerHeight: 41, transform: nil))
    context.fillPath()
    context.setFillColor(color(38, 44, 91))
    context.fillEllipse(in: CGRect(x: 711, y: 321, width: 32, height: 32))

    guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    let data = NSMutableData()
    guard let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(output, image, nil)
    guard CGImageDestinationFinalize(output) else { throw CocoaError(.fileWriteUnknown) }
    return data as Data
}

for pointSize in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let suffix = factor == 2 ? "@2x" : ""
        let name = "icon_\(pointSize)x\(pointSize)\(suffix).png"
        try render(size: pointSize * factor).write(to: iconset.appendingPathComponent(name))
    }
}
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("NanoGPG.icns").path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
try FileManager.default.removeItem(at: iconset)
