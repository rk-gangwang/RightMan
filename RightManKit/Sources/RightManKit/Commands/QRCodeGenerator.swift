import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum QRCodeGenerationError: LocalizedError, Equatable, Sendable {
    case emptyText
    case generationFailed
    case pngEncodingFailed

    public var errorDescription: String? {
        switch self {
        case .emptyText:
            return L10n.string(.serviceNoText)
        case .generationFailed, .pngEncodingFailed:
            return L10n.string(.serviceQRGenerationFailed)
        }
    }
}

/// Generates a crisp, quiet-zone-padded QR PNG with Core Image. The generated
/// image is only ever written to the general pasteboard as PNG data by the
/// service handler; the source text is never added to that pasteboard.
public enum QRCodeGenerator {
    public static let minimumSide = 300
    private static let context = CIContext()

    public static func pngData(for text: String) -> Result<Data, QRCodeGenerationError> {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return .failure(.emptyText)
        }

        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else {
            return .failure(.generationFailed)
        }
        let extent = output.extent.integral
        let sourceWidth = Int(extent.width)
        let sourceHeight = Int(extent.height)
        guard sourceWidth > 0, sourceHeight > 0,
              let qrImage = context.createCGImage(output, from: extent) else {
            return .failure(.generationFailed)
        }

        // Integral nearest-neighbour scaling keeps every module crisp. The
        // extra margin is at least four modules (and at least 24 px), beyond
        // the QR filter's own light border, so every scanner has a clear quiet
        // zone. The canvas is white and always at least 300 x 300 pixels.
        let scale = max(1, Int(ceil(Double(minimumSide) / Double(max(sourceWidth, sourceHeight)))))
        let padding = max(24, scale * 4)
        let contentWidth = sourceWidth * scale
        let contentHeight = sourceHeight * scale
        let side = max(minimumSide, min(contentWidth, contentHeight) + padding * 2)

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: side, height: side,
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: colorSpace,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            return .failure(.generationFailed)
        }
        canvas.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        canvas.fill(CGRect(x: 0, y: 0, width: side, height: side))
        canvas.interpolationQuality = .none
        canvas.setShouldAntialias(false)
        let drawRect = CGRect(x: (side - contentWidth) / 2,
                              y: (side - contentHeight) / 2,
                              width: contentWidth, height: contentHeight)
        canvas.draw(qrImage, in: drawRect)
        guard let finalImage = canvas.makeImage() else {
            return .failure(.generationFailed)
        }

        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil
        ) else {
            return .failure(.pngEncodingFailed)
        }
        CGImageDestinationAddImage(destination, finalImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return .failure(.pngEncodingFailed)
        }
        return .success(data as Data)
    }
}
