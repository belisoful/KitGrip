// Draws the app icon into App/Assets.xcassets. Run from the repository root: swift Scripts/make-icon.swift
import AppKit

let folder = "App/Assets.xcassets/AppIcon.appiconset"

func draw(_ pixels: Int) -> Data {
	let image = NSBitmapImageRep(
		bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
		hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
	NSGraphicsContext.saveGraphicsState()
	NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
	NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

	func shape(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
		NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
	}
	NSGradient(
		starting: NSColor(red: 0.16, green: 0.19, blue: 0.30, alpha: 1),
		ending: NSColor(red: 0.36, green: 0.42, blue: 0.66, alpha: 1)
	)!.draw(in: shape(100, 100, 824, 824, 185), angle: 90)

	NSColor(red: 1, green: 0.74, blue: 0.25, alpha: 1).setFill()
	shape(392, 610, 64, 170, 26).fill()
	shape(568, 610, 64, 170, 26).fill()
	NSColor.white.setFill()
	shape(312, 560, 400, 84, 30).fill()
	let body = NSBezierPath()
	body.move(to: NSPoint(x: 342, y: 570))
	body.line(to: NSPoint(x: 682, y: 570))
	body.line(to: NSPoint(x: 682, y: 500))
	body.appendArc(withCenter: NSPoint(x: 512, y: 500), radius: 170, startAngle: 0, endAngle: 180, clockwise: true)
	body.close()
	body.fill()
	shape(484, 210, 56, 160, 20).fill()

	NSGraphicsContext.restoreGraphicsState()
	return image.representation(using: .png, properties: [:])!
}

var images: [[String: String]] = []
for size in [16, 32, 128, 256, 512] {
	for scale in [1, 2] {
		let name = "icon-\(size)@\(scale)x.png"
		try draw(size * scale).write(to: URL(fileURLWithPath: "\(folder)/\(name)"))
		images.append(["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x", "filename": name])
	}
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
	.write(to: URL(fileURLWithPath: "\(folder)/Contents.json"))
