import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let args=CommandLine.arguments
let source=URL(fileURLWithPath:args[1])
let output=URL(fileURLWithPath:args[2])
guard let ref=CGImageSourceCreateWithURL(source as CFURL,nil),let image=CGImageSourceCreateImageAtIndex(ref,0,nil),let portrait=image.cropping(to:CGRect(x:365,y:0,width:300,height:300)) else {fatalError("Missing Alice artwork")}
let sizes=[16,32,128,256,512]
for size in sizes {
    for scale in [1,2] {
        let pixels=size*scale
        guard let c=CGContext(data:nil,width:pixels,height:pixels,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {fatalError("Icon context")}
        c.scaleBy(x:CGFloat(pixels)/1024,y:CGFloat(pixels)/1024)
        let rect=CGRect(x:94,y:94,width:836,height:836)
        let shape=CGPath(roundedRect:rect,cornerWidth:190,cornerHeight:190,transform:nil)
        c.addPath(shape);c.clip()
        let space=CGColorSpaceCreateDeviceRGB()
        let colors=[CGColor(red:0.19,green:0.20,blue:0.24,alpha:1),CGColor(red:0.065,green:0.075,blue:0.095,alpha:1)] as CFArray
        let gradient=CGGradient(colorsSpace:space,colors:colors,locations:[0,1])!
        c.drawLinearGradient(gradient,start:CGPoint(x:200,y:900),end:CGPoint(x:850,y:100),options:[])
        c.interpolationQuality = .high
        c.draw(portrait,in:CGRect(x:124,y:53,width:776,height:776))
        c.setStrokeColor(CGColor(red:0.85,green:0.80,blue:0.70,alpha:0.25));c.setLineWidth(8);c.addPath(shape);c.strokePath()
        let name="icon_\(size)x\(size)"+(scale==2 ? "@2x":"")+".png"
        guard let rendered=c.makeImage(),let dest=CGImageDestinationCreateWithURL(output.appendingPathComponent(name) as CFURL,UTType.png.identifier as CFString,1,nil) else {fatalError("Icon destination")}
        CGImageDestinationAddImage(dest,rendered,nil);guard CGImageDestinationFinalize(dest) else {fatalError("Icon write")}
    }
}
