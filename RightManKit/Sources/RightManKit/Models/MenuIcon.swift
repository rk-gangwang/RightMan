import Foundation

/// The icon a Finder menu item should render. This is intentionally a small
/// declarative value: the Finder extension turns it into an NSImage, while
/// tests can verify the mapping without loading AppKit resources.
public enum MenuIcon: Equatable, Sendable {
    /// An SF Symbol. Template symbol images follow the system menu foreground
    /// color in both light and dark appearances.
    case symbol(String)
    /// A macOS system file-type icon for a normalized extension (no leading dot).
    case fileType(String)
    /// The installed application's own icon.
    case application(String)
}

/// Maps a menu action ID (never its user-renamed title) to its icon.
public enum MenuIconResolver {
    /// Top-level menu entries. Submenu groups use the same leading column as
    /// actions so the extension section lines up with Finder's native items.
    private static let topLevelIcons: [String: MenuIcon] = [
        "sendTo": .symbol("arrow.up.doc.on.clipboard"),
        "copyTo": .symbol("doc.on.doc"),
        "favorites": .symbol("star"),
        "copyPath": .symbol("link"),
        "cut": .symbol("scissors"),
        "hideSelected": .symbol("eye.slash"),
        "showSelected": .symbol("eye"),
        "hideAll": .symbol("eye.slash.circle"),
        "showAll": .symbol("eye.circle"),
        "openInPath": .symbol("arrow.up.forward.app"),
        "delete": .symbol("trash.slash"),
        "newFile": .symbol("doc.badge.plus"),
        "paste": .symbol("doc.on.clipboard")
    ]

    public static func icon(forActionID actionID: String, config: AppConfig) -> MenuIcon? {
        if let icon = topLevelIcons[actionID] { return icon }

        if actionID == TransferMenuActions.sendToCustomDestination
            || actionID == TransferMenuActions.copyToCustomDestination {
            return .symbol("folder.badge.plus")
        }

        if actionID.hasPrefix("sendTo.") || actionID.hasPrefix("copyTo.")
            || actionID.hasPrefix("favorites.") {
            return .symbol("folder")
        }

        if actionID.hasPrefix("openIn.") {
            let appID = String(actionID.dropFirst("openIn.".count))
            guard OpenInApps.app(id: appID) != nil else { return nil }
            return .application(appID)
        }

        if actionID.hasPrefix("newFile.") {
            let itemID = String(actionID.dropFirst("newFile.".count))
            guard let item = config.newFileItems.first(where: { $0.id == itemID }) else {
                return nil
            }
            return .fileType(item.fileExtension)
        }

        // These remain hidden while folder icons are deferred. Give them a
        // sensible mapping so re-enabling the feature does not leave an
        // inconsistent icon column.
        if actionID.hasPrefix("folderIcon.") { return .symbol("folder") }
        if actionID == "folderIconReset" { return .symbol("arrow.counterclockwise") }
        return nil
    }
}
