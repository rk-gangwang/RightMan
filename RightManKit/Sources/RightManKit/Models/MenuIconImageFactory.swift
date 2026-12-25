import AppKit
import UniformTypeIdentifiers

/// Turns the declarative menu icons into images with one consistent 16 pt
/// column width. Matching the width of Finder's native menu icon column is
/// what keeps text starting at the same x position as the built-in items.
public enum MenuIconImageFactory {
    static let iconSide: CGFloat = 16
    private static let cache = NSCache<NSString, NSImage>()

    public static func image(for icon: MenuIcon) -> NSImage? {
        let key = cacheKey(for: icon)
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = makeImage(for: icon) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    private static func makeImage(for icon: MenuIcon) -> NSImage? {
        switch icon {
        case .symbol(let name):
            let configuration = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
            guard let source = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
                .withSymbolConfiguration(configuration) else { return nil }
            return fitted(source, template: true)
        case .fileType(let fileExtension):
            let type = UTType(filenameExtension: fileExtension) ?? .data
            return fitted(NSWorkspace.shared.icon(for: type), template: false)
        case .application(let appID):
            guard let app = OpenInApps.app(id: appID),
                  let url = app.bundleIdentifiers.lazy.compactMap({
                      NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
                  }).first else { return nil }
            return fitted(NSWorkspace.shared.icon(forFile: url.path), template: false)
        }
    }

    private static func cacheKey(for icon: MenuIcon) -> NSString {
        switch icon {
        case .symbol(let name): return "symbol:\(name)" as NSString
        case .fileType(let fileExtension): return "fileType:\(fileExtension)" as NSString
        case .application(let appID): return "application:\(appID)" as NSString
        }
    }

    /// Keep the aspect ratio inside a 16×16 transparent canvas. The canvas is
    /// the menu image so every row reserves the same width.
    private static func fitted(_ source: NSImage, template: Bool) -> NSImage {
        let side = iconSide
        let size = source.size
        let scale = min(side / max(size.width, 1), side / max(size.height, 1))
        let drawSize = NSSize(width: size.width * scale, height: size.height * scale)
        let drawOrigin = NSPoint(x: (side - drawSize.width) / 2,
                                 y: (side - drawSize.height) / 2)

        let canvas = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            NSGraphicsContext.current?.imageInterpolation = .high
            source.draw(in: NSRect(origin: drawOrigin, size: drawSize),
                        from: .zero, operation: .sourceOver, fraction: 1,
                        respectFlipped: false, hints: nil)
            return true
        }
        canvas.isTemplate = template
        return canvas
    }
}
