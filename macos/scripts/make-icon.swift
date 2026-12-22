import AppKit

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let size: CGFloat = 1024

let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let inset: CGFloat = 80
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let path = NSBezierPath(roundedRect: rect, xRadius: 200, yRadius: 200)

    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 1.0, green: 0.35, blue: 0.30, alpha: 1),
        NSColor(calibratedRed: 0.80, green: 0.10, blue: 0.35, alpha: 1)
    ])!
    gradient.draw(in: path, angle: -90)

    let center = NSPoint(x: size / 2, y: size / 2)

    let ringRadius: CGFloat = 232
    let ring = NSBezierPath(ovalIn: NSRect(
        x: center.x - ringRadius, y: center.y - ringRadius,
        width: ringRadius * 2, height: ringRadius * 2
    ))
    ring.lineWidth = 46
    NSColor.white.setStroke()
    ring.stroke()

    let dotRadius: CGFloat = 118
    let dot = NSBezierPath(ovalIn: NSRect(
        x: center.x - dotRadius, y: center.y - dotRadius,
        width: dotRadius * 2, height: dotRadius * 2
    ))
    NSColor.white.setFill()
    dot.fill()

    return true
}

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fputs("failed to render icon\n", stderr)
    exit(1)
}
try! png.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
