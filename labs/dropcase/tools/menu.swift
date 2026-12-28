// Run from the game root with swift tools/menu.swift to bake the shared menu artwork.
import AppKit
typealias Path = NSBezierPath
func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat(rgb >> 8 & 255)/255, blue: CGFloat(rgb & 255)/255, alpha: 1)
}
func draw(_ name: String, _ art: () -> Void) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 384, pixelsHigh: 384, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSGraphicsContext.current!.cgContext.scaleBy(x: 3, y: 3)
    art()
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath:"assets/menu-\(name).png"))
}
func paint(_ path:Path, _ colors:[Int], angle:CGFloat = 90) {
    NSGradient(colors:colors.map(color))!.draw(in:path,angle:angle)
}
func box(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ radius:CGFloat) -> Path {
    Path(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:radius,yRadius:radius)
}
func oval(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ c:Int) {
    color(c).setFill()
    Path(ovalIn:NSRect(x:x,y:y,width:w,height:h)).fill()
}
func sparkle(_ x:Int,_ y:Int,_ size:Int) {
    let p=Path()
    p.move(to:NSPoint(x:x,y:y+size))
    for (dx,dy) in [(size*2/3,0),(0,-size),(-size*2/3,0),(0,size)] {
        p.curve(to:NSPoint(x:x+dx,y:y+dy),controlPoint1:NSPoint(x:x,y:y),controlPoint2:NSPoint(x:x,y:y))
    }
    color(0xff9e18).setFill()
    p.fill()
}
func face(_ y:Int) {
    for x in [47,73] {
        oval(x,y,8,14,0x391d16)
        oval(x+1,y+9,3,4,0xfffef4)
    }
    oval(38,y-5,12,7,0xff923a)
    oval(78,y-5,12,7,0xff923a)
    let smile=Path()
    smile.move(to:NSPoint(x:58,y:y))
    smile.curve(to:NSPoint(x:70,y:y),controlPoint1:NSPoint(x:59,y:y-8),controlPoint2:NSPoint(x:69,y:y-8))
    color(0x391d16).setStroke()
    smile.lineWidth=3.8
    smile.lineCapStyle = .round
    smile.stroke()
}
try draw("star") {
    let p=Path()
    p.move(to:NSPoint(x:54,y:108))
    for (x,y,c,d,e,f) in [(74,108,59,118,69,118),(85,87,79,99,81,95),(110,83,92,86,102,85),(115,64,123,81,124,72),(97,47,108,57,104,54),(101,24,99,37,100,30),(85,13,103,12,94,8),(64,24,78,17,70,21),(43,13,58,21,50,17),(27,24,34,8,25,12),(31,47,28,30,29,37),(13,64,24,54,20,57),(18,83,4,72,5,81),(43,87,26,85,36,86),(54,108,47,95,49,99)] {
        p.curve(to:NSPoint(x:x,y:y),controlPoint1:NSPoint(x:c,y:d),controlPoint2:NSPoint(x:e,y:f))
    }
    color(0xc96b0d).setFill(); p.fill()
    NSGraphicsContext.current!.cgContext.translateBy(x:0,y:5)
    paint(p,[0xff9202,0xffc115,0xffe54f,0xfff99e])
    color(0xfaa020).setStroke();p.lineWidth=1.6;p.stroke()
    oval(17,71,18,6,0xffffde);oval(59,103,10,6,0xfffff5)
    face(51)
    sparkle(25,103,13);sparkle(113,29,12)
}
try draw("cup") {
    let gold=[0xf39511,0xffe442,0xfff596,0xffbf16,0xe57c05]
    for x in [10,78] {
        let ring=box(x,55,40,44,17)
        ring.lineWidth=9
        color(0xeb890c).setStroke();ring.stroke()
        ring.lineWidth=5;color(0xffda40).setStroke();ring.stroke()
    }
    paint(box(56,18,16,37,4),gold,angle:0)
    paint(box(43,18,42,10,5),gold,angle:0)
    paint(box(28,6,72,17,6),[0x180f15,0x473539,0x281c21])
    paint(box(50,10,28,9,2),gold,angle:0)
    paint(box(29,39,70,69,33),gold,angle:0)
    paint(box(29,73,70,31,1),gold,angle:0)
    paint(box(24,98,80,12,6),[0xd27506,0xffdb28,0xfffaa4])
    face(66)
    sparkle(14,114,12);sparkle(113,34,14);sparkle(22,40,8)
}
try draw("gear") {
    let ctx=NSGraphicsContext.current!.cgContext
    ctx.translateBy(x:64,y:64)
    for _ in 0..<8 {
        paint(box(-11,35,22,24,6),[0x323138,0x252326])
        ctx.rotate(by:.pi/4)
    }
    let p=Path(ovalIn:NSRect(x:-47,y:-47,width:94,height:94))
    p.append(Path(ovalIn:NSRect(x:-20,y:-20,width:40,height:40)))
    p.windingRule = .evenOdd
    paint(p,[0x19171a,0x49464d])
}

// The small keys need silhouettes that still read at 24 points.
try draw("help") {
    let bubble = box(9,23,110,85,36)
    let tail = Path()
    tail.move(to: NSPoint(x:29,y:42))
    tail.line(to: NSPoint(x:26,y:7))
    tail.line(to: NSPoint(x:73,y:36))
    tail.close()
    bubble.append(tail)
    color(0xb33016).setFill()
    bubble.fill()
    NSGraphicsContext.current!.cgContext.translateBy(x:0,y:6)
    paint(bubble,[0xe83f19,0xff652a,0xffae63])
    let hook = Path()
    hook.move(to: NSPoint(x:46,y:79))
    hook.curve(to:NSPoint(x:82,y:80),controlPoint1:NSPoint(x:49,y:100),controlPoint2:NSPoint(x:79,y:102))
    hook.curve(to:NSPoint(x:63,y:59),controlPoint1:NSPoint(x:83,y:68),controlPoint2:NSPoint(x:63,y:70))
    hook.lineWidth = 14
    hook.lineCapStyle = .round
    NSColor.white.setStroke()
    hook.stroke()
    oval(55,32,16,16,0xffffff)
    oval(22,87,11,6,0xffd7ad)
    sparkle(111,105,14)
}
try draw("book") {
    paint(box(5,15,118,84,12),[0x135b60,0x2fb9a0])
    paint(box(47,10,34,19,9),[0x145458,0x27ad96])
    paint(box(7,21,114,80,10),[0x20ae92,0x71e5c3])
    let ctx = NSGraphicsContext.current!.cgContext
    for _ in 0...1 {
        let page = Path()
        page.move(to:NSPoint(x:64,y:27))
        page.curve(to:NSPoint(x:16,y:34),controlPoint1:NSPoint(x:50,y:35),controlPoint2:NSPoint(x:30,y:37))
        page.line(to:NSPoint(x:16,y:106))
        page.curve(to:NSPoint(x:64,y:99),controlPoint1:NSPoint(x:30,y:112),controlPoint2:NSPoint(x:51,y:108))
        page.close()
        color(0x15766c).setStroke()
        page.lineWidth = 6
        page.stroke()
        paint(page,[0xfffdf2,0xffefc5,0xe8c088],angle:0)
        for y in [56,71,86] {
            paint(box(23,y,29,5,2.5),[0xb78454,0xd9ad75])
        }
        ctx.translateBy(x:128,y:0)
        ctx.scaleBy(x:-1,y:1)
    }
    let ribbon = Path()
    for (x,y) in [(82,110),(82,64),(91,72),(100,64),(100,110)] {
        if ribbon.isEmpty { ribbon.move(to:NSPoint(x:x,y:y)) }
        else { ribbon.line(to:NSPoint(x:x,y:y)) }
    }
    ribbon.close()
    paint(ribbon,[0xe63713,0xff8056])
}
try draw("info") {
    oval(10,6,108,108,0x2140ad)
    paint(Path(ovalIn:NSRect(x:10,y:13,width:108,height:106)),[0x3058ed,0x399bfc,0x88e8ff])
    oval(54,83,20,20,0xffffff)
    NSColor.white.setFill()
    box(55,34,18,41,7).fill()
    box(45,30,38,12,6).fill()
    box(48,64,23,12,6).fill()
    oval(26,87,12,6,0xd5f6ff)
}
