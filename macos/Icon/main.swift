import AppKit
func be32(_ n:Int) -> Data { var x = UInt32(n).bigEndian; return withUnsafeBytes(of: &x) { Data($0) } }
var packed = Data()

for (base,ids) in [(16, ["icp4","ic11"]),(32,["icp5","ic12"]),(128,["ic07","ic13"]),(256,["ic08","ic14"]),(512,["ic09","ic10"])] {
    for (index,tag) in ids.enumerated() {
        let dim = base*(index+1)
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:dim,pixelsHigh:dim,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current=ctx
        ctx.cgContext.scaleBy(x:CGFloat(dim)/256,y:CGFloat(dim)/256)
        let bg=NSBezierPath(roundedRect:NSRect(x:17,y:17,width:222,height:222),xRadius:50,yRadius:50)
        // A flat dark ground compresses well at every scale. Keep all Retina sizes.
        NSColor(srgbRed:0.10,green:0.095,blue:0.13,alpha:1).setFill()
        bg.fill()
        Artwork.signature(in:NSRect(x:42,y:95,width:172,height:86),flipped:false,mode:0,ink:.white,accent:.white)
        Artwork.wink(in:NSRect(x:111,y:51,width:34,height:21.25),flipped:false,mode:0,ink:.white,accent:.white)
        ctx.flushGraphics()
        let png=rep.representation(using:.png,properties:[:])!
        packed.append(Data(tag.utf8)); packed.append(be32(png.count+8)); packed.append(png)
    }
}
try (Data("icns".utf8)+be32(packed.count+8)+packed).write(to:URL(fileURLWithPath:"EMI.icns"))

