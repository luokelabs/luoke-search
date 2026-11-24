// Flat clip-art drawings, the kind of picture a design folder holds (a cartoon bird and the like): what a question
// for a kind of thing ("鸟") should find besides photos. Drawn here, nothing read from anyone's files.
//     swift scripts/testbed/cartoons.swift <folder>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let side = 800

func picture(_ name: String, _ draw: (CGContext) -> Void) {
    let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.setFillColor(CGColor(gray: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    context.setLineWidth(10)
    context.setStrokeColor(CGColor(gray: 0, alpha: 1))
    draw(context)
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/" + name))
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: 1) }

func shape(_ c: CGContext, _ fill: CGColor, _ path: CGPath) {
    c.addPath(path); c.setFillColor(fill); c.fillPath()
    c.addPath(path); c.strokePath()
}

func poly(_ points: [CGPoint]) -> CGPath {
    let p = CGMutablePath(); p.addLines(between: points); p.closeSubpath(); return p
}

/// A standing bird: body, head, beak, eye, wing, two legs.
func bird(_ c: CGContext, body: CGColor, beak: CGColor, facing right: Bool, tail: Bool) {
    let flip: (CGFloat) -> CGFloat = { right ? $0 : CGFloat(side) - $0 }
    for x in [CGFloat(360), 440] {
        c.setStrokeColor(color(0.9, 0.6, 0.1)); c.setLineWidth(14)
        c.move(to: CGPoint(x: flip(x), y: 260)); c.addLine(to: CGPoint(x: flip(x), y: 120)); c.strokePath()
        c.move(to: CGPoint(x: flip(x), y: 120)); c.addLine(to: CGPoint(x: flip(x + 40), y: 110)); c.strokePath()
    }
    c.setStrokeColor(CGColor(gray: 0, alpha: 1)); c.setLineWidth(10)
    if tail { shape(c, body, poly([CGPoint(x: flip(250), y: 380), CGPoint(x: flip(120), y: 300), CGPoint(x: flip(150), y: 420)])) }
    shape(c, body, CGPath(ellipseIn: CGRect(x: right ? 220 : side - 220 - 360, y: 230, width: 360, height: 260), transform: nil))
    shape(c, body, CGPath(ellipseIn: CGRect(x: right ? 470 : side - 470 - 180, y: 430, width: 180, height: 170), transform: nil))
    shape(c, beak, poly([CGPoint(x: flip(640), y: 530), CGPoint(x: flip(760), y: 505), CGPoint(x: flip(640), y: 485)]))
    shape(c, CGColor(gray: 1, alpha: 1), CGPath(ellipseIn: CGRect(x: right ? 570 : side - 570 - 40, y: 520, width: 40, height: 40), transform: nil))
    c.setFillColor(CGColor(gray: 0, alpha: 1))
    c.fillEllipse(in: CGRect(x: right ? 585 : side - 585 - 18, y: 530, width: 18, height: 18))
    shape(c, color(0.0, 0.0, 0.0).copy(alpha: 0.25)!, poly([CGPoint(x: flip(300), y: 420), CGPoint(x: flip(470), y: 380), CGPoint(x: flip(330), y: 300)]))
}

picture("blue-bird.png") { bird($0, body: color(0.15, 0.3, 0.85), beak: color(0.95, 0.75, 0.1), facing: true, tail: true) }
picture("red-bird.png") { bird($0, body: color(0.85, 0.15, 0.15), beak: color(0.95, 0.6, 0.1), facing: false, tail: true) }
picture("white-bird.png") { bird($0, body: color(0.95, 0.95, 0.95), beak: color(0.95, 0.8, 0.1), facing: true, tail: false) }
// Not birds, drawn the same way.
picture("fish.png") { c in
    shape(c, color(0.95, 0.55, 0.1), CGPath(ellipseIn: CGRect(x: 180, y: 280, width: 400, height: 240), transform: nil))
    shape(c, color(0.95, 0.55, 0.1), poly([CGPoint(x: 190, y: 400), CGPoint(x: 70, y: 500), CGPoint(x: 70, y: 300)]))
    c.setFillColor(CGColor(gray: 0, alpha: 1)); c.fillEllipse(in: CGRect(x: 480, y: 420, width: 30, height: 30))
}
picture("car.png") { c in
    shape(c, color(0.2, 0.6, 0.3), CGPath(rect: CGRect(x: 120, y: 260, width: 560, height: 160), transform: nil))
    shape(c, color(0.2, 0.6, 0.3), poly([CGPoint(x: 240, y: 420), CGPoint(x: 300, y: 540), CGPoint(x: 520, y: 540), CGPoint(x: 580, y: 420)]))
    for x in [CGFloat(200), 520] { shape(c, color(0.15, 0.15, 0.15), CGPath(ellipseIn: CGRect(x: x, y: 180, width: 120, height: 120), transform: nil)) }
}
picture("house.png") { c in
    shape(c, color(0.95, 0.85, 0.6), CGPath(rect: CGRect(x: 200, y: 150, width: 400, height: 300), transform: nil))
    shape(c, color(0.75, 0.2, 0.15), poly([CGPoint(x: 170, y: 450), CGPoint(x: 400, y: 650), CGPoint(x: 630, y: 450)]))
    shape(c, color(0.45, 0.3, 0.2), CGPath(rect: CGRect(x: 360, y: 150, width: 90, height: 160), transform: nil))
}
