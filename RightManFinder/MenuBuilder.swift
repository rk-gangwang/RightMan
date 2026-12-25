import AppKit
import RightManKit

/// Payload attached to each actionable NSMenuItem.
final class MenuPayload: NSObject {
    let actionID: String
    let urls: [URL]
    let isContainer: Bool
    /// The folder shown in the originating Finder window, when it is
    /// unambiguous. Lets favourites avoid opening a duplicate window for the
    /// folder that is already on screen.
    let originDirectory: URL?

    init(actionID: String, context: MenuContext) {
        self.actionID = actionID
        self.originDirectory = context.originDirectory
        switch context {
        case .items(let urls):
            self.urls = urls
            self.isContainer = false
        case .container(let url):
            self.urls = [url]
            self.isContainer = true
        }
    }
}

/// Translates the pure `MenuNode` tree into AppKit menu items.
enum MenuBuilder {
    static func build(plan: [MenuNode], context: MenuContext, target: AnyObject,
                      action: Selector, config: AppConfig) -> NSMenu {
        let menu = NSMenu(title: "")
        menu.autoenablesItems = false
        for node in plan {
            if let item = makeItem(node, context: context, target: target,
                                   action: action, config: config) {
                menu.addItem(item)
            }
        }
        return menu
    }

    /// Finder may drop an NSMenuItem's representedObject while it proxies a
    /// sync menu. Keep the payload in the extension and refer to it by the
    /// integer tag, which survives that path too.
    static func registerPayloads(in menu: NSMenu, registry: inout [Int: MenuPayload],
                                 nextTag: inout Int) {
        for item in menu.items {
            if let payload = item.representedObject as? MenuPayload {
                nextTag += 1
                item.tag = nextTag
                registry[nextTag] = payload
            }
            if let submenu = item.submenu {
                registerPayloads(in: submenu, registry: &registry, nextTag: &nextTag)
            }
        }
    }

    private static func makeItem(_ node: MenuNode, context: MenuContext,
                                 target: AnyObject, action: Selector,
                                 config: AppConfig) -> NSMenuItem? {
        switch node {
        case .separator:
            return .separator()
        case .action(let id, let title):
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = MenuPayload(actionID: id, context: context)
            applyIcon(to: item, actionID: id, config: config)
            return item
        case .submenu(let id, let title, let children):
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            for child in children {
                if let item = makeItem(child, context: context, target: target,
                                       action: action, config: config) {
                    submenu.addItem(item)
                }
            }
            guard !submenu.items.isEmpty else { return nil }
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.representedObject = id
            item.submenu = submenu
            applyIcon(to: item, actionID: id, config: config)
            return item
        }
    }

    private static func applyIcon(to item: NSMenuItem, actionID: String, config: AppConfig) {
        guard let icon = MenuIconResolver.icon(forActionID: actionID, config: config),
              let image = MenuIconImageFactory.image(for: icon) else { return }
        item.image = image
    }
}
