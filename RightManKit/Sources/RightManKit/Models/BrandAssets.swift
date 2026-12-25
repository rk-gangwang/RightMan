import AppKit

/// Raster brand artwork shared by the app targets.
public enum BrandAssets {
    /// The 38 pt sidebar mark, backed by a 114 px (3×) transparent PNG cut
    /// from the same ink-and-arrow artwork as the main app icon.
    public static let sidebarBrandLogo: NSImage? = {
        guard let url = Bundle.module.url(forResource: "SidebarBrandLogo",
                                          withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 38, height: 38)
        return image
    }()

    /// The WeChat contact QR shown on the Settings page.
    public static let wechatContactQRCode: NSImage? = {
        guard let url = Bundle.module.url(forResource: "WeChatContactQRCode",
                                          withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 156, height: 156)
        return image
    }()
}
