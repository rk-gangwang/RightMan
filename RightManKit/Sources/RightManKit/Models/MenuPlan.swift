import Foundation

/// Action IDs for the "choose a one-off destination" commands at the bottom
/// of the two transfer submenus. Kept separate from configured destination
/// IDs (which normally are UUIDs) so the action router can recognise them.
public enum TransferMenuActions {
    public static let sendToCustomDestination = "sendTo.customDestination"
    public static let copyToCustomDestination = "copyTo.customDestination"
}

public indirect enum MenuNode: Equatable, Sendable {
    case action(id: String, title: String)
    case submenu(id: String, title: String, children: [MenuNode])
    case separator

    public var id: String? {
        switch self {
        case .action(let id, _), .submenu(let id, _, _): return id
        case .separator: return nil
        }
    }
}

public enum MenuContext: Equatable, Sendable {
    case items(urls: [URL])
    case container(url: URL)

    public var isContainer: Bool {
        if case .container = self { return true }
        return false
    }

    /// The folder shown in the Finder window that produced this menu, when
    /// all selected items agree on a parent. Used to avoid opening a duplicate
    /// Finder window when a favourite already is the current folder.
    public var originDirectory: URL? {
        switch self {
        case .container(let url):
            return url.standardizedFileURL
        case .items(let urls):
            let parents = Set(urls.map { $0.deletingLastPathComponent().standardizedFileURL.path })
            guard parents.count == 1, let parent = parents.first else { return nil }
            return URL(fileURLWithPath: parent, isDirectory: true)
        }
    }
}

public struct MenuEnvironment: Equatable, Sendable {
    /// Number of files in a valid cut state (0 means no "粘贴" item).
    public var cutItemCount: Int
    public var installedOpenInAppIDs: Set<String>

    public init(cutItemCount: Int = 0, installedOpenInAppIDs: Set<String> = []) {
        self.cutItemCount = cutItemCount
        self.installedOpenInAppIDs = installedOpenInAppIDs
    }
}

/// Pure, testable description of the Finder context menu. The Finder Sync
/// extension simply translates this tree into NSMenu items.
public enum MenuPlanBuilder {
    public static func build(config rawConfig: AppConfig, context: MenuContext,
                             environment: MenuEnvironment) -> [MenuNode] {
        let config = rawConfig.normalized()
        switch context {
        case .items:
            return buildItemsMenu(config: config, environment: environment)
        case .container:
            return buildContainerMenu(config: config, environment: environment)
        }
    }

    // MARK: Items menu (§4.2)

    private static func buildItemsMenu(config: AppConfig, environment: MenuEnvironment) -> [MenuNode] {
        var groups: [[MenuNode]] = []

        var group1: [MenuNode] = []
        if config.isToolEnabled(.sendTo) {
            var children = config.sendDestinations.map {
                MenuNode.action(id: "sendTo.\($0.id)", title: $0.title)
            }
            children.append(.action(id: TransferMenuActions.sendToCustomDestination,
                                    title: L10n.string(.customDestinationMenuTitle)))
            group1.append(.submenu(id: "sendTo", title: config.effectiveTitle(.sendTo),
                                   children: children))
        }
        if config.isToolEnabled(.copyTo) {
            var children = config.sendDestinations.map {
                MenuNode.action(id: "copyTo.\($0.id)", title: $0.title)
            }
            children.append(.action(id: TransferMenuActions.copyToCustomDestination,
                                    title: L10n.string(.customDestinationMenuTitle)))
            group1.append(.submenu(id: "copyTo", title: config.effectiveTitle(.copyTo),
                                   children: children))
        }
        groups.append(group1)

        groups.append(favoritesNodes(config: config))

        var group2: [MenuNode] = []
        if config.isToolEnabled(.copyPath) {
            group2.append(.action(id: "copyPath",
                                  title: titleOverride(config, .copyPath) ?? L10n.string(.toolCopyPath)))
        }
        if config.isToolEnabled(.cut) {
            group2.append(.action(id: "cut", title: config.effectiveTitle(.cut)))
        }
        if config.isToolEnabled(.hideSelected) {
            group2.append(.action(id: "hideSelected", title: config.effectiveTitle(.hideSelected)))
        }
        if config.isToolEnabled(.showSelected) {
            group2.append(.action(id: "showSelected", title: config.effectiveTitle(.showSelected)))
        }
        groups.append(group2)

        groups.append(folderIconNodes(config: config))
        groups.append(openInNodes(config: config, environment: environment))

        var last: [MenuNode] = []
        if config.isToolEnabled(.delete) {
            last.append(.action(id: "delete", title: config.effectiveTitle(.delete) + "…"))
        }
        groups.append(last)

        return concatenated(groups)
    }

    // MARK: Container menu (§4.2)

    private static func buildContainerMenu(config: AppConfig, environment: MenuEnvironment) -> [MenuNode] {
        var groups: [[MenuNode]] = []

        var group1: [MenuNode] = []
        if config.isToolEnabled(.newFile) {
            let newFileChildren = config.enabledNewFileItems.map {
                MenuNode.action(id: "newFile.\($0.id)", title: $0.localizedDisplayTitle)
            }
            if !newFileChildren.isEmpty {
                group1.append(.submenu(id: "newFile", title: config.effectiveTitle(.newFile),
                                       children: newFileChildren))
            }
        }
        if environment.cutItemCount > 0 && config.isToolEnabled(.cut)
            && config.isToolEnabled(.paste) {
            let count = String(environment.cutItemCount)
            let pasteKey: L10nKey = environment.cutItemCount == 1 ? .pasteOne : .pasteMany
            group1.append(.action(id: "paste",
                                  title: L10n.format(pasteKey, count)))
        }
        groups.append(group1)

        var group2: [MenuNode] = []
        if config.isToolEnabled(.copyPath) {
            group2.append(.action(id: "copyPath",
                                  title: titleOverride(config, .copyPath)
                                      ?? L10n.string(.toolCopyCurrentPath)))
        }
        if config.isToolEnabled(.hideAll) {
            group2.append(.action(id: "hideAll", title: config.effectiveTitle(.hideAll)))
        }
        if config.isToolEnabled(.showAll) {
            group2.append(.action(id: "showAll", title: config.effectiveTitle(.showAll)))
        }
        groups.append(group2)

        groups.append(favoritesNodes(config: config))
        groups.append(openInNodes(config: config, environment: environment))

        return concatenated(groups)
    }

    // MARK: Shared groups

    private static func favoritesNodes(config: AppConfig) -> [MenuNode] {
        guard config.isToolEnabled(.favorites) else { return [] }
        let children = config.favoriteDirectories.map {
            MenuNode.action(id: "favorites.\($0.id)", title: $0.title)
        }
        guard !children.isEmpty else { return [] }
        return [.submenu(id: "favorites", title: config.effectiveTitle(.favorites), children: children)]
    }

    /// 文件夹图标功能已按用户要求暂缓（2026-12-23）。保留生成逻辑和
    /// 配置字段，等以后恢复时把该开关改回 true 即可重新出现在菜单里。
    private static let folderIconsVisible = false

    private static func folderIconNodes(config: AppConfig) -> [MenuNode] {
        guard folderIconsVisible, config.isToolEnabled(.folderIcons) else { return [] }
        let presets = config.enabledIconPresets
        guard !presets.isEmpty else { return [] }
        var children: [MenuNode] = presets.map {
            .action(id: "folderIcon.\($0.id)", title: $0.name)
        }
        children.append(.separator)
        children.append(.action(id: "folderIconReset",
                                title: L10n.string(.restoreDefaultIcon)))
        return [.submenu(id: "folderIcons", title: config.effectiveTitle(.folderIcons), children: children)]
    }

    private static func openInNodes(config: AppConfig, environment: MenuEnvironment) -> [MenuNode] {
        guard config.isToolEnabled(.openInPath) else { return [] }
        let children: [MenuNode] = OpenInApps.supported
            .filter { environment.installedOpenInAppIDs.contains($0.id) }
            .map { .action(id: "openIn.\($0.id)", title: $0.title) }
        guard !children.isEmpty else { return [] }
        return [.submenu(id: "openInPath", title: config.effectiveTitle(.openInPath), children: children)]
    }

    // MARK: Helpers

    private static func titleOverride(_ config: AppConfig, _ kind: ToolKind) -> String? {
        config.toolPreference(kind)?.trimmedTitleOverride
    }

    /// The v1.0 menus are one tight block: Finder draws its own separator
    /// between its built-in commands and the extension section, but the
    /// extension must not insert empty separator rows between its own groups.
    private static func concatenated(_ groups: [[MenuNode]]) -> [MenuNode] {
        groups.flatMap { $0 }
    }
}
