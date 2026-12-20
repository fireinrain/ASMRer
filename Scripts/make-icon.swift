// Draws the Lisentme app icon: a dark rounded square with an ear glyph,
// red sound-wave arcs and a sparkle. Run with `swift Scripts/make-icon.swift`.
import AppKit

let size: CGFloat = 1024
let output = "Sources/Lisentme/Resources/app-icon.png"

func tintedSymbol(_ name: String, pointSize: CGFloat, color: NSColor) -> NSImage? {
    guard
        let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .regular))
    else { return nil }
    let image = NSImage(size: symbol.size)
    image.lockFocus()
    symbol.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
    color.set()
    NSRect(origin: .zero, size: symbol.size).fill(using: .sourceIn)
    image.unlockFocus()
    return image
}

func sparklePath(center: CGPoint, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let waist = radius * 0.22
    path.move(to: CGPoint(x: center.x, y: center.y + radius))
    path.addQuadCurve(
        to: CGPoint(x: center.x + radius, y: center.y),
        control: CGPoint(x: center.x + waist, y: center.y + waist))
    path.addQuadCurve(
        to: CGPoint(x: center.x, y: center.y - radius),
        control: CGPoint(x: center.x + waist, y: center.y - waist))
    path.addQuadCurve(
        to: CGPoint(x: center.x - radius, y: center.y),
        control: CGPoint(x: center.x - waist, y: center.y - waist))
    path.addQuadCurve(
        to: CGPoint(x: center.x, y: center.y + radius),
        control: CGPoint(x: center.x - waist, y: center.y + waist))
    path.closeSubpath()
    return path
}

let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
guard let context = NSGraphicsContext.current?.cgContext else { fatalError("no context") }

let bounds = CGRect(x: 100, y: 100, width: size - 200, height: size - 200)
let plate = CGPath(roundedRect: bounds, cornerWidth: 185, cornerHeight: 185, transform: nil)

// Background: charcoal vertical gradient.
context.saveGState()
context.addPath(plate)
context.clip()
let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(srgbRed: 0.16, green: 0.16, blue: 0.18, alpha: 1).cgColor,
        NSColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 1).cgColor,
    ] as CFArray,
    locations: [0, 1])!
context.drawLinearGradient(
    gradient,
    start: CGPoint(x: size / 2, y: bounds.maxY),
    end: CGPoint(x: size / 2, y: bounds.minY),
    options: [])
// Soft red glow behind the ear.
let glow = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(srgbRed: 0.9, green: 0.28, blue: 0.30, alpha: 0.35).cgColor,
        NSColor(srgbRed: 0.9, green: 0.28, blue: 0.30, alpha: 0).cgColor,
    ] as CFArray,
    locations: [0, 1])!
context.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 470, y: 512), startRadius: 0,
    endCenter: CGPoint(x: 470, y: 512), endRadius: 380,
    options: [])
context.restoreGState()

// Inner rim highlight.
context.addPath(plate)
context.setStrokeColor(NSColor.white.withAlphaComponent(0.10).cgColor)
context.setLineWidth(3)
context.strokePath()

// Ear glyph.
if let ear = tintedSymbol("ear", pointSize: 430, color: NSColor(white: 0.96, alpha: 1)) {
    let width = ear.size.width
    let height = ear.size.height
    ear.draw(
        in: NSRect(x: 430 - width / 2, y: 512 - height / 2, width: width, height: height),
        from: .zero, operation: .sourceOver, fraction: 1)
}

// Sound waves.
let accent = NSColor(srgbRed: 0.90, green: 0.28, blue: 0.30, alpha: 1)
context.setStrokeColor(accent.cgColor)
context.setLineCap(.round)
let waveCenter = CGPoint(x: 545, y: 512)
for (index, radius) in [95.0, 160.0, 225.0].enumerated() {
    context.setLineWidth(index == 0 ? 40 : 34)
    context.addArc(
        center: waveCenter, radius: radius,
        startAngle: -50 * .pi / 180, endAngle: 50 * .pi / 180, clockwise: false)
    context.strokePath()
}

// Sparkle.
context.addPath(sparklePath(center: CGPoint(x: 770, y: 742), radius: 42))
context.setFillColor(accent.cgColor)
context.fillPath()

image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else { fatalError("encode failed") }
try png.write(to: URL(fileURLWithPath: output))
print("wrote \(output)")
