// Run from labs/dropcase with swift tools/relief.swift.
// Rasterize the drafting plate once for all three renderers.
import AppKit
let w = 432, h = 864, density = 3
let ctx = CGContext(data: nil, width: w*density, height: h*density, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.scaleBy(x: 3, y: -3)
ctx.translateBy(x: 0, y: -864)
let ink = NSColor(srgbRed: 0.17, green: 0.27, blue: 0.36, alpha: 1)
let mint = NSColor(srgbRed: 0.12, green: 0.55, blue: 0.55, alpha: 1)
let coral = NSColor(srgbRed: 0.86, green: 0.28, blue: 0.19, alpha: 1)
func line(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat, _ width: CGFloat,
          _ alpha: CGFloat, _ color: NSColor = ink) {
    ctx.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
    ctx.setLineWidth(width)
    ctx.move(to: CGPoint(x: x,y: y))
    ctx.addLine(to: CGPoint(x: x+dx,y: y+dy))
    ctx.strokePath()
}
ctx.setFillColor(NSColor(srgbRed: 229/255, green: 233/255, blue: 237/255, alpha: 1).cgColor)
ctx.fill(CGRect(x:0,y:0,width:w,height:h))
let wash = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors:
    [NSColor.white.withAlphaComponent(0.62).cgColor,NSColor.white.withAlphaComponent(0).cgColor] as CFArray,locations:nil)!
ctx.drawRadialGradient(wash,startCenter:CGPoint(x:340,y:108),startRadius:0,
                       endCenter:CGPoint(x:340,y:108),endRadius:510,options:[])
for i in 0...6 { line(CGFloat(i*72),0,0,864,0.5,0.14) }
for i in 0...12 { line(0,CGFloat(i*72),432,0,0.5,0.14) }
for x in stride(from: 9, to: 432, by: 18) {
    for y in stride(from: 9, to: 864, by: 18) {
        ctx.setFillColor(ink.withAlphaComponent(0.30).cgColor)
        ctx.fillEllipse(in:CGRect(x:CGFloat(x)-0.6,y:CGFloat(y)-0.6,width:1.2,height:1.2))
    }
}
func hatch(_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat,_ direction:CGFloat) {
    ctx.saveGState()
    ctx.clip(to:CGRect(x:x,y:y,width:width,height:height))
    for offset in stride(from:-height,through:width+height,by:9) {
        line(x+offset,y,direction*height,height,0.55,0.19)
    }
    ctx.restoreGState()
}
hatch(0,144,144,72,-1)
hatch(144,144,72,72,1)
hatch(360,288,72,144,1)
hatch(288,648,144,72,-1)
hatch(0,576,72,144,1)
for (x,y) in [(72,144),(216,216),(360,288),(72,576),(288,648),(360,720)] {
    line(CGFloat(x-5),CGFloat(y),10,0,0.8,0.52)
    line(CGFloat(x),CGFloat(y-5),0,10,0.8,0.52)
}
for i in 0..<36 {
    let length: CGFloat = i%6 == 0 ? 9 : 3
    line(0,288+CGFloat(i*6),length,0,0.65,0.37)
    line(432,432+CGFloat(i*6),-length,0,0.65,0.37)
}
line(72,144,31,0,1.6,0.65,mint)
line(360,720,-24,0,1.6,0.65,mint)
line(360,296,0,10,1.5,0.68,coral)
line(72,566,0,-10,1.5,0.68,coral)
let png = NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!
try png.write(to:URL(fileURLWithPath:"assets/relief-grid.png"))
