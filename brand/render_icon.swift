import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// 1564 Studio — Pure Vector-Ink William Shakespeare Icon Renderer (White & Black Editions)
// Zero text, zero "1564", zero tacked-on dots/bars — pure editorial ink portrait with
// integral #EA7600 / #268E49 / #FF2D78 attire & earring accents inside Apple HIG squircles.

func rgb(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [r, g, b, alpha])!
}

func loadImage(_ url: URL) -> CGImage? {
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, nil)
}

func renderSquirclePNG(
    portrait: CGImage,
    pixelSize: Int,
    dpi: Int,
    isDarkTile: Bool,
    fullBleed: Bool
) -> Data? {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
        return nil
    }

    let size = CGFloat(pixelSize)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

    let tileRatio: CGFloat = fullBleed ? 1.0 : (840.0 / 1024.0)
    let tileSize = size * tileRatio
    let margin = (size - tileSize) / 2.0
    let tileRect = CGRect(x: margin, y: margin, width: tileSize, height: tileSize)
    let cornerRadius = tileSize * 0.2237
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // 1. Squircle Base + subtle native macOS Dock shadow
    ctx.saveGState()
    if !fullBleed {
        ctx.setShadow(
            offset: CGSize(width: 0, height: -size * 0.013),
            blur: size * 0.025,
            color: CGColor(colorSpace: cs, components: [0, 0, 0, isDarkTile ? 0.34 : 0.24])!
        )
    }
    ctx.setFillColor(rgb(isDarkTile ? 0x0B0B0D : 0xF5F5F7))
    ctx.addPath(tilePath)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip & draw full-confidence Shakespeare vector-ink portrait anchored cleanly at bottom edge
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    // Subtle 1% bleed avoids any hairline edge seam around the source image
    let bleed = tileSize * 0.012
    let drawRect = CGRect(
        x: margin - bleed,
        y: margin - bleed,
        width: tileSize + bleed * 2.0,
        height: tileSize + bleed * 2.0
    )
    ctx.draw(portrait, in: drawRect)
    ctx.restoreGState()

    // 3. Subtle precision hairline rim on dark tile so it separates crisply on dark surfaces
    if isDarkTile {
        let rimWidth = max(1.0, tileSize * (fullBleed ? 0.012 : 0.0034))
        let rimInset = rimWidth / 2.0
        let rimRect = tileRect.insetBy(dx: rimInset, dy: rimInset)
        let rimPath = CGPath(
            roundedRect: rimRect,
            cornerWidth: max(0, cornerRadius - rimInset),
            cornerHeight: max(0, cornerRadius - rimInset),
            transform: nil
        )
        ctx.setStrokeColor(rgb(0xF5F5F7, alpha: 0.16))
        ctx.setLineWidth(rimWidth)
        ctx.addPath(rimPath)
        ctx.strokePath()
    }

    guard let image = ctx.makeImage() else { return nil }
    let outData = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(outData, UTType.png.identifier as CFString, 1, nil) else {
        return nil
    }
    let props: [CFString: Any] = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
    ]
    CGImageDestinationAddImage(dest, image, props as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { return nil }
    return outData as Data
}

func appendUInt32BE(_ data: inout Data, _ value: UInt32) {
    var be = value.bigEndian
    withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
}

func writeICNS(portrait: CGImage, isDarkTile: Bool, to url: URL, previewURL: URL? = nil) throws {
    let entries: [(String, Int, Int)] = [
        ("icp4", 16, 72),
        ("icp5", 32, 72),
        ("icp6", 64, 72),
        ("ic07", 128, 72),
        ("ic08", 256, 72),
        ("ic09", 512, 72),
        ("ic10", 1024, 144),
        ("ic11", 32, 144),
        ("ic12", 64, 144),
        ("ic13", 256, 144),
        ("ic14", 512, 144),
    ]
    var chunks = Data()
    var preview1024: Data?

    for (ostype, px, dpi) in entries {
        guard let png = renderSquirclePNG(portrait: portrait, pixelSize: px, dpi: dpi, isDarkTile: isDarkTile, fullBleed: false) else {
            throw NSError(domain: "RenderIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to render \(ostype)"])
        }
        if ostype == "ic10" { preview1024 = png }
        chunks.append(contentsOf: ostype.utf8)
        appendUInt32BE(&chunks, UInt32(8 + png.count))
        chunks.append(png)
    }

    var icns = Data()
    icns.append(contentsOf: "icns".utf8)
    appendUInt32BE(&icns, UInt32(8 + chunks.count))
    icns.append(chunks)

    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try icns.write(to: url)

    if let pURL = previewURL, let pData = preview1024 {
        try pData.write(to: pURL)
    }
}

func writeSVGWrapper(pngData: Data, to svgURL: URL) throws {
    let b64 = pngData.base64EncodedString()
    let svg = """
    <svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 512 512">
      <image href="data:image/png;base64,\(b64)" width="512" height="512" preserveAspectRatio="xMidYMid meet"/>
    </svg>
    """
    try svg.write(to: svgURL, atomically: true, encoding: .utf8)
}

guard CommandLine.arguments.count >= 6 else {
    fputs("Usage: render_icon <white_src.png> <black_src.png> <out_white.icns> <out_black.icns> <public_dir> [preview_dir]\n", stderr)
    exit(1)
}

let whiteSrcURL = URL(fileURLWithPath: CommandLine.arguments[1])
let blackSrcURL = URL(fileURLWithPath: CommandLine.arguments[2])
let whiteIcnsURL = URL(fileURLWithPath: CommandLine.arguments[3])
let blackIcnsURL = URL(fileURLWithPath: CommandLine.arguments[4])
let publicDir = URL(fileURLWithPath: CommandLine.arguments[5], isDirectory: true)
let previewDir = CommandLine.arguments.count >= 7 ? URL(fileURLWithPath: CommandLine.arguments[6], isDirectory: true) : nil

guard let whiteImg = loadImage(whiteSrcURL), let blackImg = loadImage(blackSrcURL) else {
    fputs("Failed to load Shakespeare white/black source images.\n", stderr)
    exit(1)
}

if let pDir = previewDir {
    try FileManager.default.createDirectory(at: pDir, withIntermediateDirectories: true)
}

try writeICNS(
    portrait: whiteImg,
    isDarkTile: false,
    to: whiteIcnsURL,
    previewURL: previewDir?.appendingPathComponent("appicon_white_1024.png")
)
try writeICNS(
    portrait: blackImg,
    isDarkTile: true,
    to: blackIcnsURL,
    previewURL: previewDir?.appendingPathComponent("appicon_black_1024.png")
)

guard let whiteUI = renderSquirclePNG(portrait: whiteImg, pixelSize: 512, dpi: 144, isDarkTile: false, fullBleed: true),
      let blackUI = renderSquirclePNG(portrait: blackImg, pixelSize: 512, dpi: 144, isDarkTile: true, fullBleed: true) else {
    fputs("Failed to render UI PNGs.\n", stderr)
    exit(1)
}

try FileManager.default.createDirectory(at: publicDir, withIntermediateDirectories: true)
try whiteUI.write(to: publicDir.appendingPathComponent("logo-shakespeare-white.png"))
try blackUI.write(to: publicDir.appendingPathComponent("logo-shakespeare-black.png"))

print("Generated White & Black Shakespeare Retina ICNS + UI PNG assets (zero 1564 numeric logos).")
