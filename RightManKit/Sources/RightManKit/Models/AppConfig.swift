import Foundation

/// Logical tools that can be switched on/off in the "菜单项" settings page.
public enum ToolKind: String, CaseIterable, Codable, Sendable {
    case sendTo
    case copyTo
    case favorites
    case copyPath
    case cut
    case hideSelected
    case showSelected
    case hideAll
    case showAll
    case delete
    case folderIcons
    case openInPath
    case newFile
    case paste

    /// Visible top-level functions, in the order shown on the Menu Items page.
    /// The deferred folder-icons tool is deliberately absent.
    public static var configurableMenuItems: [ToolKind] {
        [
            .newFile, .paste, .sendTo, .copyTo, .favorites,
            .copyPath, .cut, .hideSelected, .showSelected,
            .hideAll, .showAll, .openInPath, .delete
        ]
    }

    /// Paste always includes the item count ("粘贴 2 项"), so it cannot use
    /// the plain display-name override available for the other functions.
    public var allowsCustomTitle: Bool { self != .paste }

    public var defaultTitle: String {
        switch self {
        case .sendTo: return L10n.string(.toolSendTo)
        case .copyTo: return L10n.string(.toolCopyTo)
        case .favorites: return L10n.string(.toolFavorites)
        case .copyPath: return L10n.string(.toolCopyPath)
        case .cut: return L10n.string(.toolCut)
        case .hideSelected: return L10n.string(.toolHideSelected)
        case .showSelected: return L10n.string(.toolShowSelected)
        case .hideAll: return L10n.string(.toolHideAll)
        case .showAll: return L10n.string(.toolShowAll)
        case .delete: return L10n.string(.toolDelete)
        case .folderIcons: return L10n.string(.toolFolderIcons)
        case .openInPath: return L10n.string(.toolOpenInPath)
        case .newFile: return L10n.string(.toolNewFile)
        case .paste: return L10n.string(.toolPaste)
        }
    }
}

public struct ToolPreference: Codable, Equatable, Sendable {
    public var id: String
    public var enabled: Bool
    public var titleOverride: String?

    public init(id: String, enabled: Bool = true, titleOverride: String? = nil) {
        self.id = id
        self.enabled = enabled
        self.titleOverride = titleOverride
    }

    public var trimmedTitleOverride: String? {
        guard let t = titleOverride?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else {
            return nil
        }
        return t
    }
}

public struct NewFileItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var fileExtension: String
    public var enabled: Bool
    public var symbolName: String
    public var isBuiltin: Bool
    public var templateFilename: String?

    public init(id: String = UUID().uuidString, title: String, fileExtension: String,
                enabled: Bool = true, symbolName: String = "doc", isBuiltin: Bool = false,
                templateFilename: String? = nil) {
        self.id = id
        self.title = title
        self.fileExtension = fileExtension
        self.enabled = enabled
        self.symbolName = symbolName
        self.isBuiltin = isBuiltin
        self.templateFilename = templateFilename
    }

    /// WPS's three built-in names were persisted as Chinese before v1.0 added
    /// localization. Treat those canonical names (and their English defaults)
    /// as localized display names; a user-renamed title is always shown as-is.
    public var localizedDisplayTitle: String {
        guard isBuiltin else { return title }
        switch id {
        case "builtin.wps":
            if title == "WPS 文字" || title == "WPS Writer" {
                return L10n.string(.builtinWPSWriter)
            }
        case "builtin.et":
            if title == "WPS 表格" || title == "WPS Spreadsheets" {
                return L10n.string(.builtinWPSSpreadsheets)
            }
        case "builtin.dps":
            if title == "WPS 演示" || title == "WPS Presentation" {
                return L10n.string(.builtinWPSPresentation)
            }
        default:
            break
        }
        return title
    }
}

public struct SendDestination: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var path: String

    public init(id: String = UUID().uuidString, title: String, path: String) {
        self.id = id
        self.title = title
        self.path = path
    }
}

public struct FavoriteDirectory: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var path: String

    public init(id: String = UUID().uuidString, title: String, path: String) {
        self.id = id
        self.title = title
        self.path = path
    }
}

public struct IconPreset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var imageFilename: String?
    public var enabled: Bool
    public var isBuiltin: Bool
    public var symbolName: String?

    public init(id: String = UUID().uuidString, name: String, imageFilename: String? = nil,
                enabled: Bool = true, isBuiltin: Bool = false, symbolName: String? = nil) {
        self.id = id
        self.name = name
        self.imageFilename = imageFilename
        self.enabled = enabled
        self.isBuiltin = isBuiltin
        self.symbolName = symbolName
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    enum CodingKeys: String, CodingKey {
        case schemaVersion, tools, newFileItems, sendDestinations, favoriteDirectories, iconPresets
    }

    public var schemaVersion: Int
    public var tools: [ToolPreference]
    public var newFileItems: [NewFileItem]
    public var sendDestinations: [SendDestination]
    public var favoriteDirectories: [FavoriteDirectory]
    public var iconPresets: [IconPreset]

    public init(schemaVersion: Int = AppConfig.currentSchemaVersion,
                tools: [ToolPreference] = ToolKind.allCases.map { ToolPreference(id: $0.rawValue) },
                newFileItems: [NewFileItem] = AppConfig.defaultNewFileItems,
                sendDestinations: [SendDestination] = [],
                favoriteDirectories: [FavoriteDirectory] = [],
                iconPresets: [IconPreset] = []) {
        self.schemaVersion = schemaVersion
        self.tools = tools
        self.newFileItems = newFileItems
        self.sendDestinations = sendDestinations
        self.favoriteDirectories = favoriteDirectories
        self.iconPresets = iconPresets
    }

    /// Missing fields fall back to defaults so a partially written / older
    /// config never blocks the menu.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? AppConfig.currentSchemaVersion
        tools = try c.decodeIfPresent([ToolPreference].self, forKey: .tools)
            ?? ToolKind.allCases.map { ToolPreference(id: $0.rawValue) }
        newFileItems = try c.decodeIfPresent([NewFileItem].self, forKey: .newFileItems) ?? AppConfig.defaultNewFileItems
        sendDestinations = try c.decodeIfPresent([SendDestination].self, forKey: .sendDestinations) ?? []
        favoriteDirectories = try c.decodeIfPresent([FavoriteDirectory].self, forKey: .favoriteDirectories) ?? []
        iconPresets = try c.decodeIfPresent([IconPreset].self, forKey: .iconPresets) ?? []
    }

    public static var defaultNewFileItems: [NewFileItem] {
        [
            NewFileItem(id: "builtin.txt", title: "TXT", fileExtension: "txt", symbolName: "doc.text", isBuiltin: true),
            NewFileItem(id: "builtin.rtf", title: "RTF", fileExtension: "rtf", symbolName: "doc.richtext", isBuiltin: true),
            NewFileItem(id: "builtin.xml", title: "XML", fileExtension: "xml", symbolName: "chevron.left.forwardslash.chevron.right", isBuiltin: true),
            NewFileItem(id: "builtin.word", title: "Word", fileExtension: "docx", symbolName: "doc.fill", isBuiltin: true),
            NewFileItem(id: "builtin.excel", title: "Excel", fileExtension: "xlsx", symbolName: "tablecells", isBuiltin: true),
            NewFileItem(id: "builtin.ppt", title: "PPT", fileExtension: "pptx", symbolName: "rectangle.on.rectangle", isBuiltin: true),
            NewFileItem(id: "builtin.pages", title: "Pages", fileExtension: "pages", symbolName: "doc.plaintext", isBuiltin: true),
            NewFileItem(id: "builtin.numbers", title: "Numbers", fileExtension: "numbers", symbolName: "tablecells", isBuiltin: true),
            NewFileItem(id: "builtin.keynote", title: "Keynote", fileExtension: "key", symbolName: "rectangle.inset.filled", isBuiltin: true),
            NewFileItem(id: "builtin.ai", title: "Ai", fileExtension: "ai", symbolName: "paintbrush", isBuiltin: true),
            NewFileItem(id: "builtin.psd", title: "PSD", fileExtension: "psd", symbolName: "photo", isBuiltin: true),
            NewFileItem(id: "builtin.markdown", title: "Markdown", fileExtension: "md", symbolName: "doc.text", isBuiltin: true)
        ]
    }

    public static func defaults() -> AppConfig {
        AppConfig()
    }

    /// Fill in missing tool toggles and drop empty duplicates so older or
    /// hand-edited config files never cause a crash.
    public func normalized() -> AppConfig {
        var copy = self
        copy.tools = copy.tools.filter { ToolKind(rawValue: $0.id) != nil }
        var seen = Set<String>()
        copy.tools = copy.tools.filter { seen.insert($0.id).inserted }
        for kind in ToolKind.allCases where !seen.contains(kind.rawValue) {
            copy.tools.append(ToolPreference(id: kind.rawValue))
        }
        return copy
    }

    public func toolPreference(_ kind: ToolKind) -> ToolPreference? {
        tools.first { $0.id == kind.rawValue }
    }

    public func isToolEnabled(_ kind: ToolKind) -> Bool {
        toolPreference(kind)?.enabled ?? true
    }

    public func effectiveTitle(_ kind: ToolKind) -> String {
        toolPreference(kind)?.trimmedTitleOverride ?? kind.defaultTitle
    }

    /// Applies a custom top-level menu title only when its normalized value
    /// actually changes. SwiftUI may invoke a TextField binding setter with
    /// its current value during the first render, so callers must be able to
    /// skip a same-value save (which would otherwise re-encode the config and
    /// rotate the recovery copy just by opening the settings window).
    @discardableResult
    public mutating func setToolTitleOverride(_ kind: ToolKind, _ raw: String) -> Bool {
        guard let index = tools.firstIndex(where: { $0.id == kind.rawValue }) else {
            return false
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let override = trimmed.isEmpty ? nil : trimmed
        guard tools[index].titleOverride != override else { return false }
        tools[index].titleOverride = override
        return true
    }

    public var enabledNewFileItems: [NewFileItem] {
        newFileItems.filter { $0.enabled }
    }

    /// Moves a template one place at a time in the shared order. Returns false
    /// for an unknown ID, no-op offsets, or an out-of-range destination.
    @discardableResult
    public mutating func moveNewFileItem(id: String, by offset: Int) -> Bool {
        guard offset != 0,
              let index = newFileItems.firstIndex(where: { $0.id == id }) else { return false }
        let destination = index + offset
        guard newFileItems.indices.contains(destination) else { return false }
        newFileItems.swapAt(index, destination)
        return true
    }

    public var enabledIconPresets: [IconPreset] {
        iconPresets.filter { $0.enabled }
    }
}
