import AppKit

// The two marks are drawn in points. Coordinates below are top-left based.
enum Artwork {
    private static func draw(in rect: NSRect, size: NSSize, flipped: Bool, work: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var a = AffineTransform()
        a.translate(x: rect.minX, y: flipped ? rect.minY : rect.maxY)
        a.scale(x: rect.width / size.width, y: (flipped ? 1 : -1) * rect.height / size.height)
        (a as NSAffineTransform).concat()
        work()
    }
    static let brandSize = NSSize(width: 32, height: 16)
    static func signature(in rect: NSRect, flipped: Bool, mode: Int, ink: NSColor, accent: NSColor) {
        draw(in: rect, size: brandSize, flipped: flipped) {
            let p = NSBezierPath()
            p.lineWidth = 2.85
            p.lineCapStyle = .round
            p.lineJoinStyle = .round
            // A sloping crossbar and a single contour from the e into the m.
            p.move(to: NSPoint(x:1.9, y:11.05))
            p.line(to: NSPoint(x:9.33, y:8.75))
            p.curve(to: NSPoint(x:5.6, y:5.89), controlPoint1:NSPoint(x:8.95,y:7.01), controlPoint2:NSPoint(x:7.63,y:5.89))
            p.curve(to: NSPoint(x:1.5, y:10.14), controlPoint1:NSPoint(x:3.27,y:5.89), controlPoint2:NSPoint(x:1.5,y:7.73))
            p.curve(to: NSPoint(x:6.42, y:14.40), controlPoint1:NSPoint(x:1.5,y:12.96), controlPoint2:NSPoint(x:3.51,y:14.40))
            p.curve(to: NSPoint(x:11.29, y:9.95), controlPoint1:NSPoint(x:9.94,y:14.40), controlPoint2:NSPoint(x:11.29,y:12.67))
            p.curve(to: NSPoint(x:14.92,y:5.91), controlPoint1:NSPoint(x:11.29,y:7.48), controlPoint2:NSPoint(x:12.54,y:5.91))
            p.curve(to: NSPoint(x:18.58,y:9.74), controlPoint1:NSPoint(x:17.19,y:5.91), controlPoint2:NSPoint(x:18.58,y:7.40))
            p.line(to:NSPoint(x:18.58,y:14.39))
            p.move(to:NSPoint(x:18.58,y:9.74))
            p.curve(to:NSPoint(x:22.19,y:5.91), controlPoint1:NSPoint(x:18.58,y:7.46),controlPoint2:NSPoint(x:19.90,y:5.91))
            p.curve(to:NSPoint(x:25.85,y:9.74), controlPoint1:NSPoint(x:24.48,y:5.91), controlPoint2:NSPoint(x:25.85,y:7.46))
            p.line(to:NSPoint(x:25.85,y:14.39))
            ink.setStroke()
            p.stroke()
            let x:CGFloat = 30.15
            accent.setFill()
            if mode == 0 {
                NSBezierPath(roundedRect:NSRect(x:x-1.48,y:4.7,width:2.96,height:11.15),xRadius:1.48,yRadius:1.48).fill()
                NSBezierPath(ovalIn:NSRect(x:x-1.70,y:0.03,width:3.4,height:3.4)).fill()
            } else {
                if mode == 1 {
                    let q = NSBezierPath()
                    q.move(to:NSPoint(x:27.5,y:3.12))
                    q.curve(to:NSPoint(x:32.95,y:3.79),controlPoint1:NSPoint(x:28.2,y:0.16), controlPoint2:NSPoint(x:32.95,y:0.79))
                    q.curve(to:NSPoint(x:30.09,y:9.37),controlPoint1:NSPoint(x:32.95,y:6.63),controlPoint2:NSPoint(x:30.09,y:6.15))
                    q.lineCapStyle = .round
                    q.lineWidth = 2.35
                    accent.setStroke()
                    q.stroke()
                } else {
                    let ex = NSBezierPath()
                    ex.move(to:NSPoint(x:x-1.16,y:9.55))
                    ex.line(to:NSPoint(x:x-1.83,y:2.31))
                    ex.curve(to:NSPoint(x:x+1.83,y:2.31),controlPoint1:NSPoint(x:x-2.02,y:-0.49),controlPoint2:NSPoint(x:x+2.02,y:-0.49))
                    ex.line(to:NSPoint(x:x+1.16,y:9.55))
                    ex.curve(to:NSPoint(x:x-1.16,y:9.55),controlPoint1:NSPoint(x:x+1,y:11.20),controlPoint2:NSPoint(x:x-1,y:11.20))
                    ex.close()
                    ex.fill()
                }
                NSBezierPath(ovalIn:NSRect(x:x-1.77,y:12.28,width:3.54,height:3.54)).fill()
            }
        }
    }

    static func wink(in rect:NSRect, flipped:Bool, mode:Int, ink:NSColor, accent:NSColor) {
        draw(in:rect,size:NSSize(width:48,height:30),flipped:flipped) {
            let p = NSBezierPath()
            for (edge,inset) in [(2.4,8.4),(45.6,39.6)] {
                p.move(to:NSPoint(x:inset,y:2.4)); p.line(to:NSPoint(x:edge,y:2.4))
                p.line(to:NSPoint(x:edge,y:27.6)); p.line(to:NSPoint(x:inset,y:27.6))
            }
            p.lineWidth=4.25; p.lineCapStyle = .round; p.lineJoinStyle = .round
            ink.setStroke(); p.stroke()
            accent.setFill()
            func capsule(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat) {
                let r = min(w,h)/2
                NSBezierPath(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:r,yRadius:r).fill()
            }
            switch mode {
            case 0: capsule(12.3,9.3,5.1,11.4); capsule(24.2,13.4,11.5,5)
            case 1: capsule(11.9,12.7,9,4.6); capsule(27.1,12.7,9,4.6)
            case 4: capsule(9.8,13.4,10.7,5); capsule(24.2,13.4,11.5,5)
            default: capsule(21.3,4,5.4,13.8); capsule(21.3,20.55,5.4,5.4)
            }
        }
    }
}

