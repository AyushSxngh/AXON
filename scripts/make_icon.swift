import AppKit
let output = CommandLine.arguments[1]
let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()
let base = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 190, yRadius: 190)
NSGradient(starting: NSColor(calibratedRed: 0.13, green: 0.20, blue: 0.27, alpha: 1), ending: NSColor(calibratedRed: 0.04, green: 0.08, blue: 0.14, alpha: 1))!.draw(in: base, angle: -90)
NSColor.white.withAlphaComponent(0.17).setStroke(); base.lineWidth = 3; base.stroke()
let waveform = NSBezierPath()
let points: [(CGFloat, CGFloat)] = [(236,512),(330,512),(372,628),(420,362),(476,724),(536,300),(592,642),(644,416),(684,512),(788,512)]
waveform.move(to: NSPoint(x: points[0].0, y: points[0].1))
for (x,y) in points.dropFirst() { waveform.line(to: NSPoint(x:x,y:y)) }
waveform.lineWidth = 25; waveform.lineCapStyle = .round; waveform.lineJoinStyle = .round
NSColor(calibratedRed: 0.24, green: 0.72, blue: 1, alpha: 1).setStroke(); waveform.stroke()
image.unlockFocus()
let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
