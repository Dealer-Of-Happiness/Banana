// Draws one line in the Mac's system font, as a window's title bar has
// it, into a PNG with a transparent background: for mac_render.py, which
// rebuilds the title bar of a window the app drew itself (a locked screen
// gives no picture of the real one). The line starts 8 pixels in and its
// baseline is 16 pixels above the bottom edge, whatever it says.
//
//     swiftc -O mac_title.swift -o mac_title
//     ./mac_title <text> <point size> <bold|regular> <r,g,b> <out.png>
import AppKit

let arguments = CommandLine.arguments
let text = arguments[1]
let size = CGFloat(Double(arguments[2]) ?? 13)
let weight: NSFont.Weight = arguments[3] == "bold" ? .bold : .regular
let parts = arguments[4].split(separator: ",").compactMap { Double($0) }
let colour = NSColor(srgbRed: parts[0] / 255, green: parts[1] / 255, blue: parts[2] / 255, alpha: 1)
let scale: CGFloat = 2
let attributes: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: size, weight: weight),
    .foregroundColor: colour,
]
let line = NSAttributedString(string: text, attributes: attributes)
let width = Int(ceil(line.size().width * scale)) + 16
let height = Int(ceil(size * 2 * scale))
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap) else { exit(1) }
NSGraphicsContext.current = context
context.cgContext.scaleBy(x: scale, y: scale)
// The baseline, from the bottom edge, in points.
let typeset = CTLineCreateWithAttributedString(line)
context.cgContext.textPosition = CGPoint(x: 8 / scale, y: 16 / scale)
CTLineDraw(typeset, context.cgContext)
context.flushGraphics()
guard let data = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: arguments[5]))
