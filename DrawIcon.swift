import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func iconPNG(size: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                            bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    context.scaleBy(x: scale, y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 93, y: 93, width: 838, height: 838),
                      cornerWidth: 188, cornerHeight: 188, transform: nil)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -22 * scale), blur: 35 * scale,
                      color: CGColor(gray: 0, alpha: 0.32))
    context.setFillColor(red: 0.08, green: 0.10, blue: 0.14, alpha: 1)
    context.addPath(tile)
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(tile)
    context.clip()
    let gradient = CGGradient(colorSpace: space, colorComponents: [0.15, 0.22, 0.28, 1, 0.05, 0.07, 0.105, 1],
                              locations: [0, 1], count: 2)!
    context.drawLinearGradient(gradient, start: CGPoint(x: 95, y: 930), end: CGPoint(x: 876, y: 140), options: [])
    context.restoreGState()
    context.setStrokeColor(red: 0.8, green: 0.96, blue: 1, alpha: 0.16)
    context.setLineWidth(5)
    context.addPath(tile)
    context.strokePath()
    context.setStrokeColor(red: 0.50, green: 0.92, blue: 0.80, alpha: 1)
    context.setLineWidth(41)
    context.setLineCap(.round)
    context.strokeEllipse(in: CGRect(x: 313, y: 289, width: 398, height: 398))
    context.move(to: CGPoint(x: 468, y: 752))
    context.addLine(to: CGPoint(x: 556, y: 752))
    context.move(to: CGPoint(x: 512, y: 504))
    context.addLine(to: CGPoint(x: 512, y: 601))
    context.move(to: CGPoint(x: 512, y: 504))
    context.addLine(to: CGPoint(x: 590, y: 458))
    context.strokePath()

    let data = NSMutableData()
    let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, context.makeImage()!, nil)
    guard CGImageDestinationFinalize(destination) else { exit(EXIT_FAILURE) }
    return data as Data
}

func iconChunk(_ type: String, data: Data) -> Data {
    var chunk = Data(type.utf8)
    var length = UInt32(data.count + 8).bigEndian
    withUnsafeBytes(of: &length) { chunk.append(contentsOf: $0) }
    chunk.append(data)
    return chunk
}

let representations = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
                       ("ic08", 256), ("ic09", 512), ("ic10", 1024)]
var chunks = Data()
for (type, size) in representations { chunks.append(iconChunk(type, data: iconPNG(size: size))) }
let output = URL(fileURLWithPath: CommandLine.arguments[1])
try iconChunk("icns", data: chunks).write(to: output)
