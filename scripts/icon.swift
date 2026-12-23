import AppKit
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
for n in [16,32,128,256,512] {
    for scale in 1...2 {
        let pixels = n*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let s = CGFloat(pixels)/1024
        NSGraphicsContext.current!.cgContext.scaleBy(x:s,y:s)
        let box = NSBezierPath(roundedRect:NSRect(x:85,y:85,width:854,height:854),xRadius:196,yRadius:196)
        NSGradient(starting:NSColor(red:0.24,green:0.18,blue:0.84,alpha:1),ending:NSColor(red:0.57,green:0.48,blue:1,alpha:1))!.draw(in:box,angle:65)
        NSColor.white.setStroke()
        let path = NSBezierPath()
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = 76
        path.move(to:NSPoint(x:435,y:720))
        path.line(to:NSPoint(x:312,y:720))
        path.curve(to:NSPoint(x:280,y:668),controlPoint1:NSPoint(x:280,y:720),controlPoint2:NSPoint(x:280,y:710))
        path.line(to:NSPoint(x:280,y:365))
        path.curve(to:NSPoint(x:355,y:290),controlPoint1:NSPoint(x:280,y:317),controlPoint2:NSPoint(x:307,y:290))
        path.line(to:NSPoint(x:665,y:290))
        path.curve(to:NSPoint(x:730,y:355),controlPoint1:NSPoint(x:710,y:290),controlPoint2:NSPoint(x:730,y:315))
        path.line(to:NSPoint(x:730,y:426))
        path.stroke()
        NSColor(red:0.53,green:1,blue:0.91,alpha:1).setStroke()
        let arrow = NSBezierPath()
        arrow.lineWidth = 82
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        arrow.move(to:NSPoint(x:482,y:502))
        arrow.line(to:NSPoint(x:755,y:775))
        arrow.move(to:NSPoint(x:595,y:775))
        arrow.line(to:NSPoint(x:755,y:775))
        arrow.line(to:NSPoint(x:755,y:615))
        arrow.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
    }
}
