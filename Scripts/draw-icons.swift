// Draws the app icon, the document icons and the status bar's symbols at every size.
//
// Usage: Scripts/draw-icons.sh (which compiles and runs this)
//
// The document icons follow the originals by James "Kibo" Parry and Adam Betts, kept in Artwork/.
import AppKit

let arguments = CommandLine.arguments
let catalog = arguments[1], work = arguments[2], artwork = arguments[3]
let appicon = "\(catalog)/Xee.appiconset"

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
	return CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}
func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
	return CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
}

// Everything is drawn in a 512 x 512 space with the origin at the top left.
func render(_ pixels: Int, _ draw: (CGContext) -> Void) -> Data {
	let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
					  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
	let scale = CGFloat(pixels) / 512
	c.translateBy(x: 0, y: CGFloat(pixels))
	c.scaleBy(x: scale, y: -scale)
	c.interpolationQuality = .high
	draw(c)
	return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

// Shadow sizes are in pixels, whatever the transformation.
func shadow(_ c: CGContext, _ dx: CGFloat, _ dy: CGFloat, _ blur: CGFloat, _ color: CGColor) {
	let s = abs(c.ctm.a)
	c.setShadow(offset: CGSize(width: dx * s, height: -dy * s), blur: blur * s, color: color)
}

// The app: a purple C around a green cat's eye.
func drawApp(_ c: CGContext) {
	let everywhere: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
	// A shape with a shadow, shaded from its top to its bottom (or between the points given).
	func fill(_ path: CGPath, _ top: CGColor, _ bottom: CGColor, _ shade: CGColor, from: CGPoint? = nil, to: CGPoint? = nil) {
		let box = path.boundingBoxOfPath
		c.saveGState()
		shadow(c, 0, 5, 12, shade)
		c.setFillColor(bottom); c.addPath(path); c.fillPath()
		c.restoreGState()
		c.saveGState()
		c.addPath(path); c.clip()
		c.drawLinearGradient(gradient([(0, top), (1, bottom)]), start: from ?? CGPoint(x: box.midX, y: box.minY),
							 end: to ?? CGPoint(x: box.midX, y: box.maxY), options: everywhere)
		c.restoreGState()
	}

	let tile = CGPath(roundedRect: CGRect(x: 50, y: 50, width: 412, height: 412), cornerWidth: 93, cornerHeight: 93, transform: nil)
	fill(tile, rgb(255, 255, 255), rgb(226, 218, 244), rgb(0, 0, 0, 0.35), from: CGPoint(x: 160, y: 50), to: CGPoint(x: 352, y: 462))

	let arc = CGMutablePath(), gap: CGFloat = 0.75
	arc.addArc(center: CGPoint(x: 256, y: 256), radius: 135, startAngle: gap, endAngle: 2 * .pi - gap, clockwise: false)
	fill(arc.copy(strokingWithWidth: 54, lineCap: .round, lineJoin: .round, miterLimit: 1),
		 rgb(168, 85, 247), rgb(98, 30, 190), rgb(30, 0, 60, 0.35))

	let middle = CGPoint(x: 262, y: 256), lid = CGMutablePath()
	lid.move(to: CGPoint(x: 176, y: 256))
	lid.addCurve(to: CGPoint(x: 348, y: 256), control1: CGPoint(x: 224, y: 169), control2: CGPoint(x: 300, y: 169))
	lid.addCurve(to: CGPoint(x: 176, y: 256), control1: CGPoint(x: 300, y: 343), control2: CGPoint(x: 224, y: 343))
	lid.closeSubpath()
	fill(lid, rgb(20, 150, 70), rgb(20, 150, 70), rgb(0, 40, 20, 0.45))
	c.saveGState()
	c.addPath(lid); c.clip()
	c.drawRadialGradient(gradient([(0, rgb(200, 255, 110)), (0.5, rgb(80, 215, 80)), (1, rgb(8, 130, 70))]),
						 startCenter: middle, startRadius: 0, endCenter: middle, endRadius: 86, options: everywhere)
	c.setFillColor(rgb(16, 20, 34)); c.fillEllipse(in: CGRect(x: 243, y: 201, width: 38, height: 110))
	c.restoreGState()
	c.setFillColor(rgb(255, 255, 255)); c.fillEllipse(in: CGRect(x: 230, y: 221, width: 22, height: 22))
}

// The app's icon in the corner of a document.
func drawBadge(_ c: CGContext) {
	c.saveGState()
	c.translateBy(x: 266, y: 262)
	c.scaleBy(x: 0.5, y: 0.5)
	drawApp(c)
	c.restoreGState()
}

// Status bar symbols, in one color: macOS tints them. Drawn in an 18 x 18 space.
func drawSymbol(_ c: CGContext, _ name: String) {
	c.scaleBy(x: 512 / 18, y: 512 / 18)
	c.setStrokeColor(rgb(0, 0, 0)); c.setFillColor(rgb(0, 0, 0))
	c.setLineWidth(1.5); c.setLineCap(.round); c.setLineJoin(.round)
	func lines(_ points: [(CGFloat, CGFloat)], closed: Bool = false) {
		c.addLines(between: points.map { CGPoint(x: $0.0, y: $0.1) })
		if closed { c.closePath() }
	}
	switch name {
	case "zoom":
		c.strokeEllipse(in: CGRect(x: 6.25, y: 2.25, width: 9, height: 9))
		c.setLineWidth(2.2); lines([(7.3, 10.2), (2.8, 14.9)]); c.strokePath()
	case "filesize":
		lines([(10.25, 1.75), (3.75, 1.75), (3.75, 16.25), (14.25, 16.25), (14.25, 5.75)], closed: true); c.strokePath()
		lines([(10.25, 1.75), (10.25, 5.75), (14.25, 5.75)]); c.strokePath()
	case "frames":
		c.addPath(CGPath(roundedRect: CGRect(x: 2.75, y: 1.75, width: 12.5, height: 14.5), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)); c.strokePath()
		c.setLineWidth(1); lines([(5.5, 2), (5.5, 16)]); c.strokePath(); lines([(12.5, 2), (12.5, 16)]); c.strokePath()
		lines([(5.5, 9), (12.5, 9)]); c.strokePath()
		for y: CGFloat in [4.3, 7.4, 10.6, 13.7] { lines([(3.2, y), (5.2, y)]); c.strokePath(); lines([(12.8, y), (14.8, y)]); c.strokePath() }
	default: // size
		for (x, y) in [(2.25, 2.25), (15.75, 2.25), (2.25, 15.75), (15.75, 15.75)] as [(CGFloat, CGFloat)] {
			let dx: CGFloat = x < 9 ? 3.2 : -3.2, dy: CGFloat = y < 9 ? 3.2 : -3.2
			lines([(x + dx, y), (x, y), (x, y + dy)]); c.strokePath()
		}
		for (dx, dy) in [(0, -1), (0, 1), (-1, 0), (1, 0)] as [(CGFloat, CGFloat)] {
			lines([(9 + dx * 5.6, 9 + dy * 5.6), (9 + dx * 2.8 + dy * 2.4, 9 + dy * 2.8 + dx * 2.4), (9 + dx * 2.8 - dy * 2.4, 9 + dy * 2.8 - dx * 2.4)], closed: true); c.fillPath()
		}
	}
}

func drawText(_ c: CGContext, _ text: String, in box: CGRect) {
	let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
		.font: NSFont(name: "HelveticaNeue-Bold", size: 100)!, .foregroundColor: NSColor.white]))
	let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
	let sy = box.height / bounds.height, sx = min(box.width / bounds.width, sy * 1.25)
	c.saveGState()
	c.translateBy(x: box.midX - bounds.midX * sx, y: box.maxY + bounds.minY * sy)
	c.scaleBy(x: sx, y: -sy)
	c.textPosition = .zero
	CTLineDraw(line, c)
	c.restoreGState()
}

func drawPicture(_ c: CGContext, _ label: String, _ color: CGColor) {
	let frame = CGRect(x: 18, y: 66, width: 476, height: 356), picture = CGRect(x: 48, y: 96, width: 416, height: 296)
	c.saveGState()
	shadow(c, 0, 5, 14, rgb(0, 0, 0, 0.45))
	c.setFillColor(rgb(255, 255, 255)); c.fill(frame)
	c.restoreGState()
	c.setStrokeColor(rgb(165, 165, 165)); c.setLineWidth(5); c.stroke(frame.insetBy(dx: 2.5, dy: 2.5))

	c.saveGState()
	c.clip(to: picture)
	if label == "ILBM" { drawBall(c, picture) } else {
		let middle = CGPoint(x: 256, y: 250)
		c.drawRadialGradient(gradient([(0, rgb(222, 222, 222)), (1, rgb(166, 166, 166))]), startCenter: middle, startRadius: 0,
							 endCenter: middle, endRadius: 250, options: .drawsAfterEndLocation)
	}
	c.restoreGState()
	c.setStrokeColor(rgb(150, 150, 150)); c.setLineWidth(2); c.stroke(picture)

	let tag = CGRect(x: 76, y: 28, width: 280, height: 112)
	c.saveGState()
	shadow(c, 0, 5, 12, rgb(0, 0, 0, 0.5))
	c.setFillColor(color); c.fill(tag)
	c.restoreGState()
	drawText(c, label, in: tag.insetBy(dx: 18, dy: 19))
	drawBadge(c)
}

// The Amiga's bouncing ball, for its picture format.
func drawBall(_ c: CGContext, _ r: CGRect) {
	c.setFillColor(rgb(178, 178, 178)); c.fill(r)
	c.setStrokeColor(rgb(170, 60, 170)); c.setLineWidth(3)
	for x in stride(from: r.minX + 18, to: r.maxX, by: 36) { c.strokeLineSegments(between: [CGPoint(x: x, y: r.minY), CGPoint(x: x, y: r.maxY)]) }
	for y in stride(from: r.minY + 18, to: r.maxY, by: 36) { c.strokeLineSegments(between: [CGPoint(x: r.minX, y: y), CGPoint(x: r.maxX, y: y)]) }
	let m = CGPoint(x: 150, y: 290), radius: CGFloat = 138
	c.setFillColor(rgb(80, 80, 80, 0.55)); c.fillEllipse(in: CGRect(x: m.x - radius + 45, y: m.y - radius, width: 2 * radius, height: 2 * radius))
	func at(_ u: Double, _ v: Double) -> CGPoint { // u around, v from pole to pole; tilted
		let x = sin(v) * sin(u), y = -cos(v), t = 0.28
		return CGPoint(x: m.x + radius * CGFloat(x * cos(t) - y * sin(t)), y: m.y + radius * CGFloat(x * sin(t) + y * cos(t)))
	}
	let n = 8
	for i in 0..<n { for j in 0..<n {
		let u0 = -Double.pi / 2 + Double.pi * Double(i) / Double(n), v0 = Double.pi * Double(j) / Double(n), step = Double.pi / Double(n)
		let path = CGMutablePath()
		var points: [CGPoint] = []
		for k in 0...8 { points.append(at(u0 + step * Double(k) / 8, v0)) }
		for k in 0...8 { points.append(at(u0 + step, v0 + step * Double(k) / 8)) }
		for k in 0...8 { points.append(at(u0 + step * Double(8 - k) / 8, v0 + step)) }
		for k in 0...8 { points.append(at(u0, v0 + step * Double(8 - k) / 8)) }
		path.addLines(between: points); path.closeSubpath()
		c.addPath(path); c.setFillColor((i + j) % 2 == 0 ? rgb(226, 104, 104) : rgb(245, 245, 245)); c.fillPath()
	} }
}

func drawBox(_ c: CGContext, _ label: String?) {
	let box = CGRect(x: 66, y: 12, width: 376, height: 474)
	let outline = CGPath(roundedRect: box, cornerWidth: 16, cornerHeight: 16, transform: nil)
	c.saveGState()
	shadow(c, 0, 6, 14, rgb(0, 0, 0, 0.5))
	c.setFillColor(rgb(150, 95, 40)); c.addPath(outline); c.fillPath()
	c.restoreGState()
	c.saveGState()
	c.addPath(outline); c.clip()
	c.drawLinearGradient(gradient([(0, rgb(222, 178, 92)), (0.5, rgb(196, 146, 66)), (0.56, rgb(172, 112, 46)), (1, rgb(132, 74, 28))]),
						 start: CGPoint(x: 0, y: box.minY), end: CGPoint(x: 0, y: box.maxY), options: [])
	c.setStrokeColor(rgb(90, 50, 10, 0.10)); c.setLineWidth(2)
	for x in stride(from: box.minX + 6, to: box.maxX, by: 9) { c.strokeLineSegments(between: [CGPoint(x: x, y: box.minY), CGPoint(x: x, y: box.maxY)]) }
	c.restoreGState()
	c.addPath(outline); c.setStrokeColor(rgb(98, 58, 20)); c.setLineWidth(3); c.strokePath()

	let tape = CGRect(x: 60, y: 218, width: 388, height: 66)
	c.saveGState()
	shadow(c, 0, 2, 5, rgb(0, 0, 0, 0.35))
	c.setFillColor(rgb(226, 200, 160)); c.fill(tape)
	c.restoreGState()
	c.saveGState()
	c.clip(to: tape)
	c.drawLinearGradient(gradient([(0, rgb(255, 246, 228, 0.75)), (0.45, rgb(255, 246, 228, 0.1)), (1, rgb(170, 125, 80, 0.45))]),
						 start: CGPoint(x: 0, y: tape.minY), end: CGPoint(x: 0, y: tape.maxY), options: [])
	c.restoreGState()

	let paper = CGRect(x: 100, y: 40, width: 152, height: 134)
	c.saveGState()
	shadow(c, 0, 3, 6, rgb(0, 0, 0, 0.4))
	c.setFillColor(rgb(250, 250, 248)); c.addPath(CGPath(roundedRect: paper, cornerWidth: 9, cornerHeight: 9, transform: nil)); c.fillPath()
	c.restoreGState()
	c.setFillColor(rgb(60, 60, 60))
	c.fill(CGRect(x: 112, y: 52, width: 62, height: 10))
	c.setFillColor(rgb(185, 185, 185))
	for (i, w) in [104, 88, 118, 70].enumerated() { c.fill(CGRect(x: 112, y: 72 + i * 11, width: w, height: 4)) }
	c.setFillColor(rgb(40, 40, 40))
	var x: CGFloat = 124
	for (i, w) in [4, 2, 6, 3, 2, 5, 2, 4, 6, 2, 3, 5, 2, 4, 2, 6].enumerated() { // bar code
		c.fill(CGRect(x: x, y: 126, width: CGFloat(w), height: 34)); x += CGFloat(w) + (i % 3 == 0 ? 4 : 3)
	}

	let mark = CGRect(x: 354, y: 46, width: 54, height: 62)
	c.setStrokeColor(rgb(100, 68, 26)); c.setLineWidth(6)
	c.addPath(CGPath(roundedRect: mark, cornerWidth: 9, cornerHeight: 9, transform: nil)); c.strokePath()
	c.setFillColor(rgb(100, 68, 26))
	c.fill(CGRect(x: 374, y: 58, width: 14, height: 20))
	c.addLines(between: [CGPoint(x: 364, y: 76), CGPoint(x: 398, y: 76), CGPoint(x: 381, y: 97)]); c.fillPath()

	if let label = label {
		c.saveGState()
		shadow(c, 0, 2, 5, rgb(0, 0, 0, 0.5))
		drawText(c, label, in: CGRect(x: 86, y: 380, width: 186, height: 66))
		c.restoreGState()
	}
	drawBadge(c)
}

func write(_ data: Data, _ path: String) { try! data.write(to: URL(fileURLWithPath: path)) }

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
	write(render(points * scale, drawApp), "\(appicon)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")
}

let brown = rgb(153, 102, 51)
let colors: [String: CGColor] = ["bmp": rgb(0, 153, 255), "gif": rgb(0, 0, 255), "icns": rgb(230, 214, 0), "ico": rgb(230, 214, 0), "jp2": rgb(255, 0, 153),
								 "jpeg": rgb(204, 0, 0), "pict": rgb(153, 204, 0), "png": rgb(0, 153, 0), "psd": rgb(153, 0, 204), "tiff": rgb(255, 153, 0)]
let names = ["archive", "bmp", "cbr", "cbz", "dng", "exr", "fax", "fpx", "gif", "icns", "ico", "ilbm", "jp2", "jpeg", "pcx", "pic", "pict",
			 "png", "pntg", "psd", "qtif", "raw", "sgi", "tga", "tiff", "xbm"]
for name in names {
	let out = "\(work)/\(name).iconset"
	try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
	func draw(_ c: CGContext) {
		switch name {
		case "archive": drawBox(c, nil)
		case "cbr", "cbz": drawBox(c, name.uppercased())
		default: drawPicture(c, name.uppercased(), colors[name] ?? brown)
		}
	}
	// Nothing drawn beats the hand-made original at 16 pixels.
	try! FileManager.default.copyItem(atPath: "\(artwork)/\(name).iconset/icon_16x16.png", toPath: "\(out)/icon_16x16.png")
	for (points, scale) in [(16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2)] {
		write(render(points * scale, draw), "\(out)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")
	}
}

for name in ["filesize", "frames", "size", "zoom"] {
	for (pixels, suffix) in [(18, ""), (36, "@2x")] {
		write(render(pixels) { drawSymbol($0, name) }, "\(catalog)/\(name).imageset/\(name)\(suffix).png")
	}
}
