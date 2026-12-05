import AppKit
import ImageIO

enum ArtworkPalette {
    /// Up to three vivid RGB colours that dominate a cover, or white for a colourless one.
    static func colors(from data: Data) -> [SIMD3<Double>] {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))

        let binCount = 18
        var weights = [Double](repeating: 0, count: binCount)
        var sums = [SIMD3<Double>](repeating: .zero, count: binCount)
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let rgb = SIMD3(Double(pixels[i]), Double(pixels[i + 1]), Double(pixels[i + 2])) / 255
            let color = NSColor(srgbRed: rgb.x, green: rgb.y, blue: rgb.z, alpha: 1)
            let weight = Double(color.saturationComponent * color.saturationComponent * color.brightnessComponent)
            guard weight > 0.05 else { continue }
            let bin = min(binCount - 1, Int(color.hueComponent * Double(binCount)))
            weights[bin] += weight
            sums[bin] += rgb * weight
        }

        var picked: [Int] = []
        let strongest = weights.max() ?? 0
        for bin in weights.indices.sorted(by: { weights[$0] > weights[$1] }) where picked.count < 3 {
            guard strongest > 3, weights[bin] > strongest * 0.2 else { break }
            if picked.allSatisfy({ min(abs($0 - bin), binCount - abs($0 - bin)) > 1 }) { picked.append(bin) }
        }
        guard !picked.isEmpty else { return [SIMD3(1, 1, 1)] }

        return picked.map { bin in
            let average = sums[bin] / weights[bin]
            let color = NSColor(srgbRed: average.x, green: average.y, blue: average.z, alpha: 1)
            let vivid = NSColor(colorSpace: .sRGB, hue: color.hueComponent, saturation: max(0.85, color.saturationComponent), brightness: 1, alpha: 1)
            return SIMD3(vivid.redComponent, vivid.greenComponent, vivid.blueComponent)
        }
    }
}
