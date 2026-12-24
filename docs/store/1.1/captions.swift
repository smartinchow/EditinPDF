import AppKit
let a=CommandLine.arguments; let src=a[1], out=a[2]
let caps:[(String,String,String,String)] = [
 ("02-markup","1-markup","Mark up any PDF","Free. No ads. No account."),
 ("04-form","2-form","Fill in forms","Right on your iPhone and iPad"),
 ("05-signature","3-sign","Sign documents","Draw it once, place it anywhere"),
 ("06-organize","4-organize","Organize pages","Reorder, rotate, delete, extract"),
 ("03-comments","5-comments","Every comment in one list","Tap to jump to its page"),
 ("01-hero","6-private","Private by design","Your files stay on your device")]
for dev in ["iphone","ipad"] { for c in caps {
  guard let rep=NSBitmapImageRep(data:try! Data(contentsOf:URL(fileURLWithPath:"\(src)/\(dev)-\(c.0).png"))) else {fatalError(c.0)}
  let w=CGFloat(rep.pixelsWide),h=CGFloat(rep.pixelsHigh)
  let ctx=CGContext(data:nil,width:Int(w),height:Int(h),bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
  let g=NSGraphicsContext(cgContext:ctx,flipped:false); NSGraphicsContext.current=g; g.imageInterpolation = .high
  NSGradient(starting:NSColor(srgbRed:0.184,green:0.416,blue:0.902,alpha:1),ending:NSColor(srgbRed:0.10,green:0.25,blue:0.62,alpha:1))!.draw(in:NSRect(x:0,y:0,width:w,height:h),angle:-90)
  let p=NSMutableParagraphStyle();p.alignment = .center
  func text(_ s:String,_ size:CGFloat,_ weight:NSFont.Weight,_ alpha:CGFloat,_ top:CGFloat){
    var z=size; var t:NSAttributedString
    repeat { t=NSAttributedString(string:s,attributes:[.font:NSFont.systemFont(ofSize:z,weight:weight),.foregroundColor:NSColor(white:1,alpha:alpha),.paragraphStyle:p]); z-=2 } while t.size().width > w*0.9
    t.draw(in:NSRect(x:0,y:h-top-size*1.3,width:w,height:size*1.3)) }
  let ip=dev=="iphone"; let big=ip ? w*0.092 : w*0.068
  text(c.2,big,.bold,1,h*0.045); text(c.3,big*0.52,.medium,0.88,h*0.045+big*1.35)
  let sw=w*(ip ? 0.86 : 0.84),sh=sw*h/w,x=(w-sw)/2,top=h*(ip ? 0.155 : 0.165),r=sw*(ip ? 0.09 : 0.025)
  let box=NSRect(x:x,y:h-top-sh,width:sw,height:sh)
  ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:-14),blur:50,color:NSColor(white:0,alpha:0.4).cgColor);NSColor.white.setFill();NSBezierPath(roundedRect:box,xRadius:r,yRadius:r).fill();ctx.restoreGState()
  ctx.saveGState();NSBezierPath(roundedRect:box,xRadius:r,yRadius:r).addClip();ctx.draw(rep.cgImage!,in:box);ctx.restoreGState()
  try! NSBitmapImageRep(cgImage:ctx.makeImage()!).representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(out)/\(dev)-\(c.1).png"))
}}
// contact sheet
let s=NSImage(size:NSSize(width:1560,height:570));s.lockFocus();for(i,c) in caps.enumerated(){NSImage(contentsOfFile:"\(out)/iphone-\(c.1).png")!.draw(in:NSRect(x:i*260+4,y:0,width:252,height:547))};s.unlockFocus()
try! NSBitmapImageRep(data:s.tiffRepresentation!)!.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(out)/../sheet.png"))
