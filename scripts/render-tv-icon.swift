// Renders the spec's app icon (spec/brand/icon.svg) into tvOS's layered app icon and Top Shelf
// images at build time; the spec forbids committing renders (spec/brand/README.md).
// tvOS wants at least two layers for the parallax effect: an opaque back of the tile color and
// the art in front, with transparency. Top Shelf images are the art centred on the tile color.
// https://developer.apple.com/design/human-interface-guidelines/app-icons#tvOS
// Usage: swift scripts/render-tv-icon.swift <icon.svg> <tokens.json> <brandassets dir>
import AppKit
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render-tv-icon: \(message)\n".utf8))
    exit(1)
}

let args = CommandLine.arguments
guard args.count == 4 else { fail("usage: render-tv-icon <icon.svg> <tokens.json> <brandassets dir>") }
var square = NSRect(x: 0, y: 0, width: 1024, height: 1024)
guard let svg = NSImage(contentsOfFile: args[1]), svg.isValid,
      let art = svg.cgImage(forProposedRect: &square, context: nil, hints: nil)
else { fail("can't load \(args[1]) as an image") }

let tokens = (try? JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: args[2])))) as? [String: Any]
let background = ((tokens?["color"] as? [String: Any])?["surface"] as? [String: Any])?["background"] as? [String: Any]
guard let hexString = background?["$value"] as? String, let hex = Int(hexString.dropFirst(), radix: 16)
else { fail("no color.surface.background in \(args[2])") }
let tile = CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                   blue: CGFloat(hex & 0xFF) / 255, alpha: 1)

/// One PNG `width`×`height`: the tile color unless `clear`, and the art centred at `artScale` of the height.
func render(_ path: String, _ width: Int, _ height: Int, fill: Bool, art drawArt: Bool, artScale: CGFloat = 0.8) {
    let info = fill ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)
    else { fail("can't create a bitmap context") }
    if fill {
        ctx.setFillColor(tile)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    if drawArt {
        let side = CGFloat(height) * artScale
        ctx.draw(art, in: CGRect(x: (CGFloat(width) - side) / 2, y: (CGFloat(height) - side) / 2, width: side, height: side))
    }
    let out = URL(fileURLWithPath: args[3]).appendingPathComponent(path)
    try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let image = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("can't write \(path)") }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fail("can't write \(path)") }
}

for (stack, sizes) in [("App Icon", [(400, 240, ""), (800, 480, "@2x")]), ("App Icon - App Store", [(1280, 768, "")])] {
    for (w, h, scale) in sizes {
        render("\(stack).imagestack/Back.imagestacklayer/Content.imageset/back\(scale).png", w, h, fill: true, art: false)
        render("\(stack).imagestack/Front.imagestacklayer/Content.imageset/front\(scale).png", w, h, fill: false, art: true)
    }
}
for (set, w) in [("Top Shelf Image", 1920), ("Top Shelf Image Wide", 2320)] {
    render("\(set).imageset/shelf.png", w, 720, fill: true, art: true, artScale: 0.6)
    render("\(set).imageset/shelf@2x.png", w * 2, 1440, fill: true, art: true, artScale: 0.6)
}
