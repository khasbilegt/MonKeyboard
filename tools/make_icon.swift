// Generates the app icon: a keycap with Ө — the most Mongolian of letters —
// on a deep blue gradient. Run: swift tools/make_icon.swift
import AppKit

let size = CGSize(width: 1024, height: 1024)
let image = NSImage(size: size)
image.lockFocus()

guard let context = NSGraphicsContext.current?.cgContext else { fatalError() }

// Background: deep Mongolian-sky blue gradient.
let colors = [
    NSColor(calibratedRed: 0.04, green: 0.23, blue: 0.55, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.10, green: 0.45, blue: 0.85, alpha: 1).cgColor,
]
let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: colors as CFArray,
    locations: [0, 1]
)!
context.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: size.height),
    end: CGPoint(x: 0, y: 0),
    options: []
)

// Keycap: white rounded rect with a subtle bottom shadow, like a keyboard key.
let keyRect = CGRect(x: 212, y: 232, width: 600, height: 560)
context.setShadow(offset: CGSize(width: 0, height: -14), blur: 36,
                  color: NSColor.black.withAlphaComponent(0.35).cgColor)
let keyPath = CGPath(roundedRect: keyRect, cornerWidth: 96, cornerHeight: 96, transform: nil)
context.addPath(keyPath)
context.setFillColor(NSColor.white.cgColor)
context.fillPath()
context.setShadow(offset: .zero, blur: 0, color: nil)

// Ө glyph centered on the keycap.
let paragraph = NSMutableParagraphStyle()
paragraph.alignment = .center
let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 430, weight: .semibold),
    .foregroundColor: NSColor(calibratedRed: 0.05, green: 0.27, blue: 0.62, alpha: 1),
    .paragraphStyle: paragraph,
]
let glyph = NSAttributedString(string: "Ө", attributes: attributes)
let glyphSize = glyph.size()
glyph.draw(in: CGRect(
    x: keyRect.minX,
    y: keyRect.midY - glyphSize.height / 2 - 10,
    width: keyRect.width,
    height: glyphSize.height
))

image.unlockFocus()

let output = URL(fileURLWithPath: "App/Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let sourceCG = bitmap.cgImage else { fatalError() }
// App Store Connect rejects marketing icons with an alpha channel — flatten to RGB.
let opaqueContext = CGContext(
    data: nil, width: Int(size.width), height: Int(size.height),
    bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
opaqueContext.draw(sourceCG, in: CGRect(origin: .zero, size: size))
guard let flattened = opaqueContext.makeImage(),
      let png = NSBitmapImageRep(cgImage: flattened)
        .representation(using: .png, properties: [:]) else { fatalError() }
try! png.write(to: output)
print("wrote \(output.path)")
