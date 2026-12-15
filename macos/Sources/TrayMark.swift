import AppKit

// Optical-size master for the menu bar only. The large signature and WINK stay independent.
enum TrayMark {
    static let itemWidth: CGFloat = 32
    static let imageSize = NSSize(width:26, height:14)
    static let travel:CGFloat = 1.25
    // Give yellow enough contrast on a pale menu bar. Only the i changes colour.
    static func accent(_ mode: Signal, ink: NSColor) -> NSColor {
        let lightInk = (ink.usingColorSpace(.sRGB)?.redComponent ?? 0) > 0.5
        switch mode {
        case .attention: return lightInk ?
            NSColor(srgbRed:1,green:0.85,blue:0.12,alpha:1) :
            NSColor(srgbRed:0.68,green:0.52,blue:0.00,alpha:1)
        case .critical: return lightInk ?
            NSColor(srgbRed:1,green:0.27,blue:0.29,alpha:1) :
            NSColor(srgbRed:0.86,green:0.06,blue:0.12,alpha:1)
        default: return ink
        }
    }
    static func image(_ mode: Signal, dark: Bool, offset:CGFloat) -> NSImage {
        let template = mode == .normal || mode == .limited
        let ink: NSColor = template || !dark ? .black : .white
        let glyph = NSImage(size:imageSize,flipped:false) { rect in
            draw(rect,mode:mode,ink:ink,dx:offset)
            return true
        }
        glyph.isTemplate = template
        return glyph
    }
    static func draw(_ rect:NSRect,mode:Signal,ink:NSColor,dx:CGFloat=0) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var a = AffineTransform()
        let movement: CGFloat = (mode == .attention || mode == .critical) ? max(-travel,min(dx,travel)) : 0
        a.translate(x:rect.midX-(mode == .limited ? 11.25 : 10.5)+movement, y:rect.midY+5.75)
        a.scale(x:1,y:-1)
        (a as NSAffineTransform).concat()
        let letter = mode == .limited ? ink.withAlphaComponent(0.65) : ink
        let p=NSBezierPath()
        p.lineWidth=1.48
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        func pt(_ x:CGFloat,_ y:CGFloat)->NSPoint{NSPoint(x:x,y:y)}
        p.move(to:pt(1.0,8.35))
        p.line(to:pt(6.11,6.42))
        p.curve(to:pt(3.57,4.24),controlPoint1:pt(5.87,5.08),controlPoint2:pt(4.95,4.24))
        p.curve(to:pt(0.77,7.53),controlPoint1:pt(1.86,4.24),controlPoint2:pt(0.77,5.59))
        p.curve(to:pt(4.06,10.64),controlPoint1:pt(0.77,9.40),controlPoint2:pt(2.06,10.64))
        p.curve(to:pt(7.46,7.22),controlPoint1:pt(6.34,10.64),controlPoint2:pt(7.46,9.48))
        p.curve(to:pt(9.80,4.24),controlPoint1:pt(7.46,5.47),controlPoint2:pt(8.30,4.24))
        p.curve(to:pt(12.16,7.05),controlPoint1:pt(11.37,4.24),controlPoint2:pt(12.16,5.30))
        p.line(to:pt(12.16,10.63))
        p.move(to:pt(12.16,7.05))
        p.curve(to:pt(14.55,4.24),controlPoint1:pt(12.16,5.4),controlPoint2:pt(13.13,4.24))
        p.curve(to:pt(16.93,7.05),controlPoint1:pt(16.12,4.24),controlPoint2:pt(16.93,5.25))
        p.line(to:pt(16.93,10.63))
        letter.setStroke()
        p.stroke()
        func pill(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat){
            NSBezierPath(roundedRect:NSRect(x:x-w/2,y:y,width:w,height:h),xRadius:w/2,yRadius:w/2).fill()
        }
        switch mode {
        case .normal, .attention, .critical:
            accent(mode, ink: ink).setFill()
            // Keep the dot above the stem even at 1x. The panel and VoiceOver
            // also describe the state for users who cannot distinguish colours.
            let weight: CGFloat = mode == .normal ? 0 : 0.42
            pill(20.02,0.10,1.96 + weight,1.96 + weight)
            pill(20.02,3.54,1.54 + weight,7.85)
        case .limited:
            let q=NSBezierPath()
            q.move(to:pt(18.47,2.1))
            q.curve(to:pt(22,2.40),controlPoint1:pt(18.86,0.27),controlPoint2:pt(22,0.29))
            q.curve(to:pt(20.05,7.16),controlPoint1:pt(22,4.9),controlPoint2:pt(20.05,4.73))
            q.lineWidth=1.43; q.lineCapStyle = .round
            ink.withAlphaComponent(0.85).setStroke(); q.stroke()
            ink.withAlphaComponent(0.85).setFill();pill(20.05,9.31,2,2)
        }
    }
}
