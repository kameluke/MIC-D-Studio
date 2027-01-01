import AppKit
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
let art = NSBitmapImageRep(data:try Data(contentsOf:URL(fileURLWithPath:"Microscope.png")))!.cgImage!
for n in [16,32,128,256,512] {
 for scale in [1,2] {
 let w=n*scale
 let ctx=CGContext(data:nil,width:w,height:w,bitsPerComponent:8,bytesPerRow:4*w,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
 ctx.scaleBy(x:CGFloat(w)/1024,y:CGFloat(w)/1024)
 func col(_ rgb:Int,_ alpha:CGFloat=1)->CGColor{CGColor(red:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:alpha)}
 let base=CGPath(roundedRect:CGRect(x:98,y:98,width:828,height:828),cornerWidth:190,cornerHeight:190,transform:nil)
 ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:-10),blur:18,color:col(0,0.3));ctx.setFillColor(col(0xb0cff8));ctx.addPath(base);ctx.fillPath();ctx.restoreGState()
 ctx.addPath(base);ctx.clip()
 ctx.interpolationQuality = .high
 ctx.draw(art,in:CGRect(x:98,y:98,width:828,height:828))
 ctx.addPath(base);ctx.setStrokeColor(col(0xccffff,0.28));ctx.setLineWidth(6);ctx.strokePath()
 let image=NSBitmapImageRep(cgImage:ctx.makeImage()!)
 let name="icon_\(n)x\(n)"+(scale==2 ? "@2x":"")+".png"
 try image.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
 }
}
func chunk(_ id:String,_ data:Data)->Data {
 var n=UInt32(8+data.count).bigEndian
 return Data(id.utf8)+withUnsafeBytes(of:&n){Data($0)}+data
}
var payload=Data()
for (id,sz) in [("icp4","16x16"),("ic11","16x16@2x"),("icp5","32x32"),("ic12","32x32@2x"),("ic07","128x128"),("ic13","128x128@2x"),("ic08","256x256"),("ic14","256x256@2x"),("ic09","512x512"),("ic10","512x512@2x")] {
 payload+=chunk(id,try Data(contentsOf:dir.appendingPathComponent("icon_\(sz).png")))
}
try chunk("icns",payload).write(to:dir.appendingPathComponent("Studio.icns"))
