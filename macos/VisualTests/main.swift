import AppKit
import Foundation

let ink = NSColor(srgbRed:0.065,green:0.071,blue:0.086,alpha:1)
let paper = NSColor(srgbRed:0.974,green:0.974,blue:0.965,alpha:1)
let modes:[Signal] = [.normal,.limited,.attention,.critical]
let names=["No open alerts","Limited view","Review","Review now"]

func render(_ w:Int, _ h:Int, _ scale:Int, _ block: ()->Void) -> NSBitmapImageRep {
    let b=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w*scale,pixelsHigh:h*scale,
      bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let ctx=NSGraphicsContext(bitmapImageRep:b)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=ctx
    ctx.cgContext.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
    block()
    ctx.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    return b
}
func text(_ message:String,x:CGFloat,y:CGFloat,sz:CGFloat,ink color:NSColor,weight:NSFont.Weight = .medium,center:Bool=false){
    let attr:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:sz,weight:weight),.foregroundColor:color]
    let t=message as NSString
    t.draw(at:NSPoint(x:x-(center ? t.size(withAttributes:attr).width/2 : 0),y:y),withAttributes:attr)
}
func context(_ x:CGFloat,_ y:CGFloat,_ mode:Signal,_ color:NSColor) {
    // One 32-point slot, next to drawn wireless and battery reference shapes.
    TrayMark.draw(NSRect(x:x+3,y:y-7,width:26,height:14),mode:mode,ink:color)
    color.setStroke();color.setFill()
    for r in [5.0,8.0,11.0] {
        let p=NSBezierPath()
        p.appendArc(withCenter:NSPoint(x:x+45,y:y-6),radius:r,startAngle:48,endAngle:132)
        p.lineWidth=1.48;p.lineCapStyle = .round;p.stroke()
    }
    NSBezierPath(ovalIn:NSRect(x:x+43.5,y:y-6,width:3,height:3)).fill()
    let battery = NSBezierPath(roundedRect:NSRect(x:x+62.5,y:y-4.5,width:19,height:9),xRadius:2,yRadius:2)
    battery.lineWidth=1;battery.stroke()
    NSBezierPath(roundedRect:NSRect(x:x+64,y:y-3,width:13,height:6),xRadius:0.8,yRadius:0.8).fill()
    NSRect(x:x+83,y:y-1.5,width:1,height:3).fill()
    text("11:45",x:x+93,y:y-8,sz:13,ink:color,weight:.medium)
}
for scale in 1...2 {
    for mode in modes {
        for offset in [-1.25,0,1.25] as [CGFloat] {
            let b=render(26,14,scale){
                TrayMark.draw(NSRect(x:0,y:0,width:26,height:14),mode:mode,ink:.black,dx:offset)
            }
            var points = [(Int,Int)]()
            for i in 0..<b.pixelsWide {
                for j in 0..<b.pixelsHigh where b.colorAt(x:i,y:j)!.alphaComponent>0.04 {points.append((i,j))}
            }
            precondition(!points.isEmpty)
            let xs=points.map{$0.0},ys=points.map{$0.1}
            precondition(xs.min()!>0 && xs.max()!<b.pixelsWide-1)
            precondition(ys.min()!>0 && ys.max()!<b.pixelsHigh-1)
            if offset == 0 {print("Scale \(scale) • \(mode) • ink bounds \(xs.max()!-xs.min()!+1) × \(ys.max()!-ys.min()!+1) pixels")}
        }
    }
    for dark in [false,true] {
        let foreground:NSColor = dark ? .white : .black
        func raster(_ state:Signal) -> NSBitmapImageRep {
            render(26,14,scale) {
                TrayMark.draw(NSRect(x:0,y:0,width:26,height:14),mode:state,ink:foreground)
            }
        }
        let plain=raster(.normal)
        for state in [Signal.attention,.critical] {
            let alert=raster(state)
            var coloredRows = Set<Int>()
            for x in 0..<26*scale {
                for y in 0..<14*scale {
                    let c = alert.colorAt(x:x,y:y)!.usingColorSpace(.sRGB)!
                    if x < 21*scale {
                        precondition(alert.colorAt(x:x,y:y)! == plain.colorAt(x:x,y:y)!, "em should never change")
                    }
                    guard c.alphaComponent > 0.3 && (c.redComponent-c.blueComponent) > 0.24 else {continue}
                    precondition(x >= 21*scale && x < 24*scale,"colour must stay inside the i")
                    precondition(state == .attention ? c.greenComponent > 0.40 : c.greenComponent < 0.38, "signal colour")
                    coloredRows.insert(y)
                }
            }
            precondition(coloredRows.contains(2*scale) && coloredRows.contains(11*scale), "stem and dot both lit")
        }
    }
    print("Both themes passed at",scale,"x")
    let b = render(704,254,scale) {
        paper.setFill(); NSRect(x:0,y:0,width:704,height:254).fill()
        text("EMI",x:26,y:208,sz:23,ink:ink,weight:.heavy)
        text("SIGNATURE   /   32 PT    ·    \(scale)×",x:506,y:215,sz:11,ink:ink.withAlphaComponent(0.7),weight:.bold)
        for i in modes.indices {
            let x = CGFloat(103 + 166*i)
            let mode=modes[i]
            let base=mode == .limited ? ink.withAlphaComponent(0.62):ink
            let accent=TrayMark.accent(mode,ink:base)
            Artwork.wink(in:NSRect(x:x-24,y:146,width:48,height:30),flipped:false,mode:mode.rawValue,ink:ink,accent:accent)
            text(names[i],x:x,y:112,sz:14,ink:base,weight:.semibold,center:true)
        }
        for dark in [false,true] {
            let y:CGFloat = dark ? 33 : 76
            (dark ? ink : .white).setFill()
            NSBezierPath(roundedRect:NSRect(x:21,y:y-18,width:662,height:36),xRadius:10,yRadius:10).fill()
            for i in modes.indices {
                context(CGFloat(36+166*i),y,modes[i],dark ? .white : ink)
            }
        }
    }
    try b.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"EMI-Menu-\(scale)x.png"))
}

