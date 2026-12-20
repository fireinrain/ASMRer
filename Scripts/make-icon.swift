// Draws the ASMRer app icon: a warm coral-to-plum rounded square with a
// white sound-wave mark and soft ASMR ripples. Run with
// `swift Scripts/make-icon.swift`.
import AppKit

let size: CGFloat = 1024
let output = "Sources/ASMRer/Resources/app-icon.png"

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else { fatalError("no context") }

let bounds = CGRect(x: 100, y: 100, width: size - 200, height: size - 200)
let plate = CGPath(roundedRect: bounds, cornerWidth: 185, cornerHeight: 185, transform: nil)

// MARK: Background

context.saveGState()
context.addPath(plate)
context.clip()

let background = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(srgbRed: 0.98, green: 0.30, blue: 0.42, alpha: 1).cgColor,
        NSColor(srgbRed: 0.74, green: 0.13, blue: 0.45, alpha: 1).cgColor,
        NSColor(srgbRed: 0.24, green: 0.05, blue: 0.31, alpha: 1).cgColor,
    ] as CFArray,
    locations: [0, 0.52, 1])!
context.drawLinearGradient(
    background,
    start: CGPoint(x: bounds.minX, y: bounds.maxY),
    end: CGPoint(x: bounds.maxX, y: bounds.minY),
    options: [])

// Warm glow behind the mark.
let glow = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(srgbRed: 1.0, green: 0.55, blue: 0.55, alpha: 0.34).cgColor,
        NSColor(srgbRed: 1.0, green: 0.55, blue: 0.55, alpha: 0).cgColor,
    ] as CFArray,
    locations: [0, 1])!
context.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 512, y: 545), startRadius: 0,
    endCenter: CGPoint(x: 512, y: 545), endRadius: 430,
    options: [])

// Soft ripples: the ASMR "tingle" radiating outwards.
context.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
context.setLineWidth(2.5)
for radius in [318.0, 372.0] {
    context.addEllipse(in: CGRect(
        x: 512 - radius, y: 512 - radius, width: radius * 2, height: radius * 2))
    context.strokePath()
}
context.restoreGState()

// Inner rim highlight.
context.addPath(plate)
context.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
context.setLineWidth(3)
context.strokePath()

// MARK: Sound-wave mark

let heights: [CGFloat] = [128, 224, 332, 430, 332, 224, 128]
let barWidth: CGFloat = 56
let gap: CGFloat = 36
let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
let startX = (size - totalWidth) / 2
let centerY: CGFloat = 512

context.saveGState()
context.setShadow(
    offset: CGSize(width: 0, height: -8),
    blur: 28,
    color: NSColor.black.withAlphaComponent(0.30).cgColor)
context.setFillColor(NSColor.white.withAlphaComponent(0.97).cgColor)

for (index, height) in heights.enumerated() {
    let x = startX + CGFloat(index) * (barWidth + gap)
    let rect = CGRect(x: x, y: centerY - height / 2, width: barWidth, height: height)
    let bar = CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
    context.addPath(bar)
}
context.fillPath()
context.restoreGState()

image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else { fatalError("encode failed") }
try png.write(to: URL(fileURLWithPath: output))
print("wrote \(output)")
