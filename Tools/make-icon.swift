// SPDX-License-Identifier: GPL-3.0-or-later
// Draws the app icon: a grid of address cells in the app's own colours, on a blue tile.
//
//   swift Tools/make-icon.swift
//
// Writes every size into App/Assets.xcassets/AppIcon.appiconset.
import AppKit

let output = URL(filePath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1]
                 : "App/Assets.xcassets/AppIcon.appiconset")

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

/// Draws the icon at 1024 × 1024 points, scaled into `size` pixels.
func draw(pixels size: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(size) / 1024
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)

    // The tile, inset as macOS icons are, with a soft shadow.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.3)
    shadow.shadowBlurRadius = 24
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    color(0x1F4FBF).setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0x3B7BF2), ending: color(0x1C3F9E))!.draw(in: tilePath, angle: -90)

    // 4 × 4 address cells. Row 0 is the top.
    enum Kind { case listed, dhcp, free, nextFree }
    let layout: [[Kind]] = [
        [.listed, .listed, .free, .listed],
        [.free, .nextFree, .free, .free],
        [.dhcp, .dhcp, .dhcp, .dhcp],
        [.dhcp, .listed, .dhcp, .free],
    ]
    let inset: CGFloat = 92, gap: CGFloat = 30
    let cell = (tile.width - 2 * inset - 3 * gap) / 4
    for (row, kinds) in layout.enumerated() {
        for (column, kind) in kinds.enumerated() {
            let rect = NSRect(x: tile.minX + inset + CGFloat(column) * (cell + gap),
                              y: tile.maxY - inset - cell - CGFloat(row) * (cell + gap),
                              width: cell, height: cell)
            let path = NSBezierPath(roundedRect: rect, xRadius: 34, yRadius: 34)
            switch kind {
            case .listed:
                color(0xFFFFFF).setFill()
                path.fill()
            case .dhcp:
                color(0xFFB36B).setFill()
                path.fill()
            case .free:
                color(0xFFFFFF, 0.22).setFill()
                path.fill()
            case .nextFree:
                color(0x5BD37A).setFill()
                path.fill()
                let ring = NSBezierPath(roundedRect: rect.insetBy(dx: -14, dy: -14), xRadius: 46, yRadius: 46)
                ring.lineWidth = 12
                color(0xFFFFFF).setStroke()
                ring.stroke()
            }
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let sizes: [(points: Int, scale: Int)] = [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
var images: [[String: String]] = []
for (points, scale) in sizes {
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try draw(pixels: points * scale).representation(using: .png, properties: [:])!.write(to: output.appending(path: name))
    images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: output.appending(path: "Contents.json"))
let catalog = output.deletingLastPathComponent().appending(path: "Contents.json")
if !FileManager.default.fileExists(atPath: catalog.path) {
    try Data(#"{"info":{"author":"xcode","version":1}}"#.utf8).write(to: catalog)
}
print("Wrote \(sizes.count) sizes to \(output.path)")
