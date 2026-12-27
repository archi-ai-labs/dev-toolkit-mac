import CoreGraphics
import Foundation

/// One pointer as the window server keeps it: its size and hot spot in points, and the same picture in several resolutions.
/// The frames of an animated one stand below each other in every picture. Codable, so an original can be kept on disk.
struct PointerImage: Codable {
    var size: CGSize
    var hot: CGPoint
    var frames = 1
    var seconds: Double = 0   // how long one frame stays
    var pictures: [Picture]

    /// The raw pixels of one resolution, exactly as they were read, so that an original goes back unchanged.
    struct Picture: Codable {
        var width: Int, height: Int, bits: Int, pixelBits: Int, rowBytes: Int
        var info: UInt32
        var colours: Data?   // ICC profile
        var pixels: Data

        init?(_ image: CGImage) {
            guard let data = image.dataProvider?.data as Data? else { return nil }
            width = image.width; height = image.height; bits = image.bitsPerComponent; pixelBits = image.bitsPerPixel
            rowBytes = image.bytesPerRow; info = image.bitmapInfo.rawValue
            colours = image.colorSpace?.copyICCData() as Data?; pixels = data
        }

        var image: CGImage? {
            guard width > 0, height > 0, rowBytes > 0, pixels.count >= rowBytes * (height - 1) + (width * pixelBits + 7) / 8, let provider = CGDataProvider(data: pixels as CFData) else { return nil }
            let space = colours.flatMap { CGColorSpace(iccData: $0 as CFData) } ?? CGColorSpace(name: CGColorSpace.sRGB)!
            return CGImage(width: width, height: height, bitsPerComponent: bits, bitsPerPixel: pixelBits, bytesPerRow: rowBytes, space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }

        /// The pixels in one agreed layout, because the server may hand them back in another.
        var plain: [UInt8]? {
            guard let image else { return nil }
            var out = [UInt8](repeating: 0, count: width * height * 4)
            let done = out.withUnsafeMutableBytes { raw -> Bool in
                guard let c = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                c.setBlendMode(.copy); c.interpolationQuality = .none
                c.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            return done ? out : nil
        }
    }

    init(size: CGSize, hot: CGPoint, frames: Int = 1, seconds: Double = 0, images: [CGImage]) {
        self.size = size; self.hot = hot; self.frames = frames; self.seconds = seconds
        pictures = images.compactMap(Picture.init)
    }

    /// Whether both look the same on the screen. A step or two of colour is rounding by the server, not another picture.
    func matches(_ other: PointerImage, tolerance: Int = 3) -> Bool {
        guard size == other.size, frames == other.frames, abs(seconds - other.seconds) < 0.001,
              abs(hot.x - other.hot.x) < 0.01, abs(hot.y - other.hot.y) < 0.01, !pictures.isEmpty, pictures.count == other.pictures.count else { return false }
        for (a, b) in zip(pictures.sorted { $0.width < $1.width }, other.pictures.sorted { $0.width < $1.width }) {
            guard a.width == b.width, a.height == b.height, let p = a.plain, let q = b.plain else { return false }
            for i in p.indices where abs(Int(p[i]) - Int(q[i])) > tolerance { return false }
        }
        return true
    }
}
