import CoreGraphics
import Foundation
import ImageIO
import Vision
import XCTest
import RightManKit

final class TextServiceTests: XCTestCase {
    // MARK: Translation URL

    func testBaiduUsesChineseTargetAndEncodesTheCompleteText() throws {
        let text = "第一行 中文😀\nsecond line &?#%=+/\\"
        let language = InterfaceLanguage.simplifiedChinese
        let url = try XCTUnwrap(TranslationURLBuilder.url(for: text, provider: .baidu,
                                                           interfaceLanguage: language))
        let prefix = "https://fanyi.baidu.com/translate?aldtype=16047#auto/zh/"
        let raw = url.absoluteString
        XCTAssertTrue(raw.hasPrefix(prefix), raw)
        let encoded = String(raw.dropFirst(prefix.count))
        XCTAssertEqual(encoded.removingPercentEncoding, text)
        XCTAssertTrue(encoded.contains("%0A"))
        XCTAssertTrue(encoded.contains("%20"))
        XCTAssertTrue(encoded.contains("%23"))
        XCTAssertTrue(encoded.contains("%26"))
        XCTAssertTrue(encoded.contains("%3F"))
        XCTAssertTrue(encoded.contains("%3D"))
        XCTAssertTrue(encoded.contains("%2B"))
        XCTAssertTrue(encoded.contains("%25"))
        XCTAssertTrue(encoded.contains("%2F"))
        XCTAssertTrue(encoded.contains("%5C"))
        XCTAssertEqual(encoded.filter { $0 == "#" }.count, 0)
        XCTAssertEqual(TranslationURLBuilder.targetLanguage(for: .baidu,
                                                            interfaceLanguage: language), "zh")
    }

    func testBaiduUsesEnglishTargetForEnglishInterface() throws {
        let url = try XCTUnwrap(TranslationURLBuilder.url(
            for: "A & B", provider: .baidu, interfaceLanguage: .english))
        XCTAssertTrue(url.absoluteString
            .hasPrefix("https://fanyi.baidu.com/translate?aldtype=16047#auto/en/"))
        XCTAssertEqual(url.absoluteString.components(separatedBy: "auto/en/").count, 2)
    }

    func testGoogleUsesInterfaceTargetAndPreservesEveryCharacter() throws {
        let text = "多行\r\n中文 & emoji 😀\nlast"
        for (language, target) in [(InterfaceLanguage.simplifiedChinese, "zh-CN"),
                                   (InterfaceLanguage.english, "en")] {
            let url = try XCTUnwrap(TranslationURLBuilder.url(for: text, provider: .google,
                                                               interfaceLanguage: language))
            let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            XCTAssertEqual(components.host, "translate.google.com")
            XCTAssertEqual(components.path, "/")
            let items = components.queryItems ?? []
            XCTAssertEqual(items.first(where: { $0.name == "sl" })?.value, "auto")
            XCTAssertEqual(items.first(where: { $0.name == "tl" })?.value, target)
            XCTAssertEqual(items.first(where: { $0.name == "text" })?.value, text)
            XCTAssertEqual(items.first(where: { $0.name == "op" })?.value, "translate")
        }
    }

    func testPercentEncodingLeavesOnlyUnreservedASCIIUnescaped() throws {
        let text = "AZaz09-._~ +&?=#/\\\n😀"
        for provider in [TranslationProvider.baidu, .google] {
            let url = try XCTUnwrap(TranslationURLBuilder.url(
                for: text, provider: provider, interfaceLanguage: .simplifiedChinese))
            let encodedPart: String
            if provider == .baidu {
                encodedPart = try XCTUnwrap(url.absoluteString.components(separatedBy: "/").last)
            } else {
                // URLComponents decodes query values; verify the raw URL instead.
                let raw = url.absoluteString
                let start = try XCTUnwrap(raw.range(of: "text=")?.upperBound)
                let end = try XCTUnwrap(raw.range(of: "&op=translate")?.lowerBound)
                encodedPart = String(raw[start..<end])
            }
            XCTAssertTrue(encodedPart.hasPrefix("AZaz09-._~"))
            XCTAssertTrue(encodedPart.contains("%20"))
            XCTAssertEqual(encodedPart.removingPercentEncoding, text)
        }
    }

    func testTranslationRejectsEmptyOrWhitespaceOnlySelections() {
        for text in ["", " ", "\n", " \t\r\n"] {
            for provider in [TranslationProvider.baidu, .google] {
                XCTAssertNil(TranslationURLBuilder.url(for: text, provider: provider),
                             "Should not build a translation URL for \(text.debugDescription)")
            }
        }
    }

    func testNonBlankTextKeepsLeadingAndTrailingWhitespace() throws {
        let text = "\n  keep me  \n"
        for provider in [TranslationProvider.baidu, .google] {
            let url = try XCTUnwrap(TranslationURLBuilder.url(
                for: text, provider: provider, interfaceLanguage: .english))
            if provider == .baidu {
                let prefix = "https://fanyi.baidu.com/translate?aldtype=16047#auto/en/"
                XCTAssertEqual(String(url.absoluteString.dropFirst(prefix.count))
                    .removingPercentEncoding, text)
            } else {
                let items = try XCTUnwrap(URLComponents(url: url,
                                                         resolvingAgainstBaseURL: false)?.queryItems)
                XCTAssertEqual(items.first(where: { $0.name == "text" })?.value, text)
            }
        }
    }

    // MARK: QR PNG

    private let textForVision = "右键侠 二维码\n第二行 👋😀\nend"

    private func decodePNG(_ data: Data) throws -> CGImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        return try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func visionPayloads(in image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }

    private func rgbaBytes(of image: CGImage) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress,
                                    width: image.width, height: image.height,
                                    bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(image, in: CGRect(x: 0, y: 0,
                                           width: image.width, height: image.height))
        }
        return bytes
    }

    func testQRCodePNGIsLargeWhiteBorderedAndOpaque() throws {
        let data = try QRCodeGenerator.pngData(for: textForVision).get()
        XCTAssertEqual(Array(data.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
        let image = try decodePNG(data)
        XCTAssertGreaterThanOrEqual(image.width, 300)
        XCTAssertGreaterThanOrEqual(image.height, 300)
        XCTAssertEqual(image.width, image.height)

        let bytes = rgbaBytes(of: image)
        var minX = image.width
        var minY = image.height
        var maxX = -1
        var maxY = -1
        var dark = 0
        for y in 0..<image.height {
            for x in 0..<image.width {
                let offset = (y * image.width + x) * 4
                XCTAssertEqual(bytes[offset + 3], 255, "QR PNG background must be opaque")
                if bytes[offset] < 80 && bytes[offset + 1] < 80 && bytes[offset + 2] < 80 {
                    dark += 1
                    minX = min(minX, x)
                    minY = min(minY, y)
                    maxX = max(maxX, x)
                    maxY = max(maxY, y)
                }
            }
        }
        XCTAssertGreaterThan(dark, 1000)
        XCTAssertGreaterThanOrEqual(minX, 24)
        XCTAssertGreaterThanOrEqual(minY, 24)
        XCTAssertGreaterThanOrEqual(image.width - 1 - maxX, 24)
        XCTAssertGreaterThanOrEqual(image.height - 1 - maxY, 24)
        // The edge pixels are white and fully opaque.
        for point in [(0, 0), (image.width - 1, 0), (0, image.height - 1),
                      (image.width - 1, image.height - 1)] {
            let offset = (point.1 * image.width + point.0) * 4
            XCTAssertEqual(Array(bytes[offset..<(offset + 4)]), [255, 255, 255, 255])
        }
    }

    func testVisionDecodesExactChineseNewlineAndEmoji() throws {
        let values = [
            textForVision,
            "plain ascii QR 123",
            "多行\n\n三个换行后结束\n",
            "emoji only: 👋😀🍎",
        ]
        for text in values {
            let data = try QRCodeGenerator.pngData(for: text).get()
            let image = try decodePNG(data)
            let payloads = try visionPayloads(in: image)
            XCTAssertEqual(payloads, [text], "Vision payload did not match for \(text.debugDescription)")
        }
    }

    func testEmptyAndWhitespaceOnlyTextFailsExplicitly() {
        for text in ["", " \n\t"] {
            XCTAssertEqual(QRCodeGenerator.pngData(for: text), .failure(.emptyText))
            XCTAssertFalse(QRCodeGenerator.pngData(for: text).errorDescription?.isEmpty ?? true)
        }
    }

    func testOverlongTextFailsExplicitly() {
        let result = QRCodeGenerator.pngData(for: String(repeating: "a", count: 100_000))
        XCTAssertEqual(result, .failure(.generationFailed))
        XCTAssertFalse(result.errorDescription?.isEmpty ?? true)
    }
}

private extension Result where Failure == QRCodeGenerationError {
    var errorDescription: String? { failure?.errorDescription }
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
