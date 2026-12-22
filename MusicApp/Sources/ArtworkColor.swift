import SwiftUI
import UIKit

enum ArtworkColor {
    /// Calcula el color promedio de una portada reduciéndola a 8x8 pixeles con CoreGraphics.
    static func averageColor(of image: UIImage) -> UIColor? {
        guard let cgImage = image.cgImage else { return nil }

        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue

        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return false
            }
            context.interpolationQuality = .low
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return nil }

        var red = 0.0
        var green = 0.0
        var blue = 0.0
        var weight = 0.0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255.0
            guard alpha > 0.01 else { continue }
            // El contexto es premultiplicado: sumar los canales tal cual equivale a ponderar por alfa.
            red += Double(pixels[index])
            green += Double(pixels[index + 1])
            blue += Double(pixels[index + 2])
            weight += alpha
        }
        guard weight > 0 else { return nil }

        let divisor = weight * 255.0
        return UIColor(
            red: CGFloat(red / divisor),
            green: CGFloat(green / divisor),
            blue: CGFloat(blue / divisor),
            alpha: 1.0
        )
    }
}
