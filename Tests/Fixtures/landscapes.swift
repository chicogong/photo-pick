import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])
for i in 0..<184 {
    func color(_ hue: Double, _ saturation: Double, _ brightness: Double) -> NSColor {
        NSColor(hue: hue, saturation: saturation, brightness: brightness, alpha: 1)
    }
    let hue = 0.42 + Double(i * 17 % 80) / 220
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240, pixelsHigh: 240,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSGradient(starting: color(0.08, 0.22, 0.98), ending: color(hue, 0.5, 0.7))!
        .draw(in: NSRect(x: 0, y: 0, width: 240, height: 240), angle: 90)
    color(0.12, 0.22, 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: 25 + i * 13 % 155, y: 125 + i % 44, width: 36, height: 36)).fill()
    for layer in 0...3 {
        let ridge = NSBezierPath()
        ridge.move(to: .zero)
        for x in 0...240 {
            let height = 100 - Double(24 * layer) + 27 * sin(Double(x) / 67 + Double(i + layer * 2))
            ridge.line(to: NSPoint(x: Double(x), y: height))
        }
        ridge.line(to: NSPoint(x: 240, y: 0))
        ridge.close()
        color(hue, 0.5, 0.55 - Double(layer) * 0.104).setFill()
        ridge.fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using: .jpeg, properties: [:])!.write(to: directory.appendingPathComponent("\(i).jpg"))
}
