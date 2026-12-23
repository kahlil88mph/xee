// Draws the app icon and the document icons at every size, from shapes.
//
// Usage: Scripts/draw-icons.sh (which compiles and runs this)
//
// The original artwork by James "Kibo" Parry and Adam Betts stops at 128 pixels. This
// redraws it. Its hand-made 16 and 32 pixel document icons, in Artwork/, are used as they are.
import AppKit

let arguments = CommandLine.arguments
let artwork = arguments[1], appicon = arguments[2], work = arguments[3]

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

// The green X with an eye.
let eye = CGRect(x: 158, y: 38, width: 160, height: 160)
func arms() -> [CGPath] {
	let a = CGMutablePath()
	a.move(to: CGPoint(x: 135, y: 138))
	a.addCurve(to: CGPoint(x: 235, y: 272), control1: CGPoint(x: 142, y: 190), control2: CGPoint(x: 185, y: 222))
	a.addCurve(to: CGPoint(x: 338, y: 468), control1: CGPoint(x: 295, y: 335), control2: CGPoint(x: 328, y: 395))
	let b = CGMutablePath()
	b.move(to: CGPoint(x: 333, y: 188))
	b.addCurve(to: CGPoint(x: 235, y: 272), control1: CGPoint(x: 333, y: 232), control2: CGPoint(x: 290, y: 248))
	b.addCurve(to: CGPoint(x: 132, y: 416), control1: CGPoint(x: 165, y: 302), control2: CGPoint(x: 130, y: 335))
	return [b, a]
}

func drawFigure(_ c: CGContext) {
	// The shadow it casts, leaning to the right.
	c.saveGState()
	let away: CGFloat = 4000
	shadow(c, away, 0, 30, rgb(0, 0, 0, 0.42))
	c.concatenate(CGAffineTransform(a: 1, b: 0, c: -0.42, d: 0.81, tx: 0.42 * 470 - away, ty: 470 * 0.19))
	let silhouette = CGMutablePath()
	for arm in arms() { silhouette.addPath(arm.copy(strokingWithWidth: 54, lineCap: .round, lineJoin: .round, miterLimit: 1)) }
	c.beginTransparencyLayer(auxiliaryInfo: nil)
	c.setFillColor(rgb(0, 0, 0))
	c.addPath(silhouette); c.fillPath()
	c.fillEllipse(in: eye)
	c.endTransparencyLayer()
	c.restoreGState()

	c.setLineCap(.round)
	for arm in arms() {
		let layers: [(CGFloat, CGColor)] = [(60, rgb(0, 70, 0)), (53, rgb(0, 86, 0)), (46, rgb(8, 99, 0)), (38, rgb(28, 107, 0)),
											(31, rgb(48, 113, 0)), (24, rgb(64, 119, 0)), (17, rgb(56, 127, 0)), (12, rgb(30, 150, 0)), (6, rgb(0, 205, 0))]
		for (width, color) in layers {
			c.addPath(arm); c.setLineWidth(width); c.setStrokeColor(color); c.strokePath()
		}
	}
	for p in [CGPoint(x: 133, y: 134), CGPoint(x: 319, y: 184), CGPoint(x: 235, y: 271), CGPoint(x: 152, y: 327)] {
		c.drawRadialGradient(gradient([(0, rgb(235, 255, 235)), (0.4, rgb(170, 240, 170, 0.8)), (1, rgb(60, 200, 60, 0))]),
							 startCenter: p, startRadius: 0, endCenter: p, endRadius: 13, options: [])
	}

	// The eye, glowing.
	c.saveGState()
	shadow(c, 0, 0, 34, rgb(200, 255, 40))
	c.setFillColor(rgb(220, 255, 80)); c.fillEllipse(in: eye)
	c.restoreGState()
	c.saveGState()
	c.addEllipse(in: eye); c.clip()
	c.drawLinearGradient(gradient([(0, rgb(196, 246, 0)), (0.18, rgb(214, 250, 70)), (0.36, rgb(255, 255, 255)), (0.62, rgb(255, 255, 255)), (1, rgb(150, 214, 110))]),
						 start: CGPoint(x: 178, y: 62), end: CGPoint(x: 300, y: 178), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
	c.restoreGState()
	c.setStrokeColor(rgb(110, 180, 50)); c.setLineWidth(4); c.strokeEllipse(in: eye.insetBy(dx: 2, dy: 2))

	func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor) {
		c.setFillColor(color); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
	}
	disc(216, 93, 35, rgb(58, 128, 40))
	disc(216, 93, 28, rgb(100, 176, 72))
	disc(215, 92, 19, rgb(0, 0, 0))
	disc(206, 81, 6, rgb(255, 255, 255))
}

func drawSmallFigure(_ c: CGContext, raisedBy up: CGFloat = 0) {
	c.saveGState()
	c.translateBy(x: 244, y: 258 - up)
	c.scaleBy(x: 0.505, y: 0.505)
	drawFigure(c)
	c.restoreGState()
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
	drawSmallFigure(c)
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
		drawText(c, label, in: CGRect(x: 100, y: 376, width: 190, height: 72))
		c.restoreGState()
	}
	drawSmallFigure(c, raisedBy: 22)
}

func write(_ data: Data, _ path: String) { try! data.write(to: URL(fileURLWithPath: path)) }

for (points, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
	write(render(points * scale, drawFigure), "\(appicon)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")
}

let brown = rgb(153, 102, 51)
let colors: [String: CGColor] = ["bmp": rgb(0, 153, 255), "gif": rgb(0, 0, 255), "icns": rgb(230, 214, 0), "ico": rgb(230, 214, 0), "jp2": rgb(255, 0, 153),
								 "jpeg": rgb(204, 0, 0), "pict": rgb(153, 204, 0), "png": rgb(0, 153, 0), "psd": rgb(153, 0, 204), "tiff": rgb(255, 153, 0)]
let names = try! FileManager.default.contentsOfDirectory(atPath: artwork).filter { $0.hasSuffix(".iconset") }.sorted()
for file in names {
	let name = String(file.dropLast(8)), out = "\(work)/\(file)"
	try! FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
	func draw(_ c: CGContext) {
		switch name {
		case "archive": drawBox(c, nil)
		case "cbr", "cbz": drawBox(c, name.uppercased())
		default: drawPicture(c, name.uppercased(), colors[name] ?? brown)
		}
	}
	// The hand-made small sizes, and drawn ones up to 512 pixels.
	for (from, to) in [("16x16", "16x16"), ("32x32", "16x16@2x"), ("32x32", "32x32")] {
		try! FileManager.default.copyItem(atPath: "\(artwork)/\(file)/icon_\(from).png", toPath: "\(out)/icon_\(to).png")
	}
	for (points, scale) in [(32, 2), (128, 1), (128, 2), (256, 1), (256, 2)] {
		write(render(points * scale, draw), "\(out)/icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png")
	}
}
