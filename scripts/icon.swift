import AppKit

// Draw the same dash and K for the launcher and notebook header.
let assets = URL(fileURLWithPath: "Knots/Assets.xcassets")
let icons = assets.appendingPathComponent("AppIcon.appiconset")
try FileManager.default.createDirectory(at: icons, withIntermediateDirectories: true)
let info: [String: Any] = ["version": 1, "author": "xcode"]
func write(_ json: [String: Any], to folder: URL) throws {
    try JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted, .sortedKeys]).write(
        to: folder.appendingPathComponent("Contents.json"))
}
try write(["info": info], to: assets)
var images = [[String: String]]()
func icon(_ pixels: Int, mac: Bool) throws -> String {
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: mac ? 4 : 3, hasAlpha: mac, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: pixels * 4, bitsPerPixel: 32)!
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    ctx.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    ctx.cgContext.translateBy(x: 512, y: 512)
    if mac { ctx.cgContext.scaleBy(x: 0.83, y: 0.83) }
    let r: CGFloat = mac ? 220 : 0
    let shape = NSBezierPath(
        roundedRect: NSRect(x: -512, y: -512, width: 1024, height: 1024), xRadius: r, yRadius: r)
    NSColor.black.setFill()
    shape.fill()
    NSColor.white.setFill()
    let dash = NSBezierPath(
        roundedRect: NSRect(x: -362, y: -49, width: 184, height: 98), xRadius: 21, yRadius: 21)
    dash.fill()
    let letter = NSBezierPath()
    letter.move(to: NSPoint(x: -111, y: -282))
    for (x, y) in [
        (-111, 282), (7, 282), (7, 45), (206, 282), (353, 282), (126, 18), (365, -282), (211, -282),
        (49, -66), (7, -111), (7, -282),
    ] {
        letter.line(to: NSPoint(x: x, y: y))
    }
    letter.close()
    letter.fill()
    NSGraphicsContext.restoreGraphicsState()
    let filename = (mac ? "mac-" : "ios-") + String(pixels) + ".png"
    try bitmap.representation(using: .png, properties: [:])!.write(to: icons.appendingPathComponent(filename))
    return filename
}
images.append([
    "idiom": "universal", "platform": "ios", "size": "1024x1024", "filename": try icon(1024, mac: false),
])
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let file = try icon(size * scale, mac: true)
        images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": file])
    }
}
try write(["images": images, "info": info], to: icons)

let mark = assets.appendingPathComponent("Mark.imageset")
try FileManager.default.createDirectory(at: mark, withIntermediateDirectories: true)
let png = try icon(192, mac: false)
let markURL = mark.appendingPathComponent("mark.png")
try Data(contentsOf: icons.appendingPathComponent(png)).write(to: markURL)
try FileManager.default.removeItem(at: icons.appendingPathComponent(png))
try write(
    ["images": [["idiom": "universal", "filename": "mark.png", "scale": "1x"]], "info": info], to: mark)
