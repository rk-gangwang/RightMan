import AppKit
import FinderSync
import os
import RightManKit

/// Finder Sync extension entry point: builds the real v1.0 menu from the
/// shared config and the current Finder selection.
final class FinderSync: FIFinderSync {
    private let logger = Logger(subsystem: "com.rightman.app", category: "menu")
    private var actionPayloads: [Int: MenuPayload] = [:]
    private var nextActionTag = 1000

    override init() {
        super.init()
        refreshDirectoryURLs()
        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.addObserver(self, selector: #selector(volumesDidChange(_:)),
                                    name: NSWorkspace.didMountNotification, object: nil)
        workspaceCenter.addObserver(self, selector: #selector(volumesDidChange(_:)),
                                    name: NSWorkspace.didUnmountNotification, object: nil)
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// Root alone is not enough on macOS: a mounted volume is a separate file
    /// system with its own root. Include every mounted volume and refresh the
    /// monitored set when a disk is attached or ejected, so cut/paste and the
    /// other Finder commands also work across volumes.
    @objc private func volumesDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            self?.refreshDirectoryURLs()
        }
    }

    private func refreshDirectoryURLs() {
        var roots: Set<URL> = [
            URL(fileURLWithPath: "/", isDirectory: true),
            URL(fileURLWithPath: "/Volumes", isDirectory: true)
        ]
        if let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: nil, options: []
        ) {
            roots.formUnion(volumes)
        }
        FIFinderSyncController.default().directoryURLs = roots
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        let started = DispatchTime.now().uptimeNanoseconds
        guard menuKind == .contextualMenuForItems || menuKind == .contextualMenuForContainer else {
            return nil
        }
        guard let store = SharedConfigStore.defaultStore() else {
            logger.error("App Group container unavailable")
            return nil
        }

        let controller = FIFinderSyncController.default()
        let context: MenuContext
        switch menuKind {
        case .contextualMenuForItems:
            let urls = controller.selectedItemURLs() ?? []
            guard !urls.isEmpty else { return nil }
            context = .items(urls: urls)
        case .contextualMenuForContainer:
            guard let target = controller.targetedURL() else { return nil }
            context = .container(url: target)
        default:
            return nil
        }

        let config = store.loadConfig()
        let environment = MenuEnvironment(
            cutItemCount: config.isToolEnabled(.cut) && config.isToolEnabled(.paste)
                ? validCutItemCount(store: store) : 0,
            installedOpenInAppIDs: installedAppIDs()
        )
        let plan = MenuPlanBuilder.build(config: config,
                                         context: context,
                                         environment: environment)
        guard !plan.isEmpty else { return nil }
        let menu = MenuBuilder.build(plan: plan, context: context, target: self,
                                     action: #selector(handleMenuAction(_:)),
                                     config: config)
        if actionPayloads.count > 500 { actionPayloads.removeAll() }
        MenuBuilder.registerPayloads(in: menu, registry: &actionPayloads,
                                     nextTag: &nextActionTag)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        let kindName = menuKind == .contextualMenuForItems ? "items" : "container"
        logger.info("menu built kind=\(kindName, privacy: .public) durationMs=\(elapsedMs, format: .fixed(precision: 2))")
        return menu
    }

    @objc private func handleMenuAction(_ sender: NSMenuItem) {
        guard let payload = actionPayloads.removeValue(forKey: sender.tag) else {
            logger.error("menu action arrived without a payload")
            return
        }
        ActionRouter.shared.perform(payload: payload)
    }

    /// A cut state is valid only while the general pasteboard has not changed
    /// since "剪切" was pressed and every recorded source still exists. Invalid
    /// state is cleared here so a stale "粘贴" never appears. Missing sources
    /// also produce a one-time explanation; a pasteboard change only hides it.
    private func validCutItemCount(store: SharedConfigStore) -> Int {
        let state = store.loadCutState()
        switch CutStateValidator.check(state, pasteboardChangeCount: NSPasteboard.general.changeCount) {
        case .noState:
            return 0
        case .valid(let paths):
            return paths.count
        case .invalid(let reason):
            var clearFailed = false
            do {
                try store.saveCutState(nil)
            } catch {
                clearFailed = true
            }
            logger.error("cut state invalid reason=\(reason.logCode, privacy: .public) clearFailed=\(clearFailed)")
            if case .sourceMissing = reason {
                DispatchQueue.main.async {
                    ActionRouter.shared.showCutStateInvalid(reason, stateClearFailed: clearFailed)
                }
            }
            return 0
        }
    }

    private func installedAppIDs() -> Set<String> {
        var result = Set<String>()
        for app in OpenInApps.supported {
            if app.bundleIdentifiers.contains(where: {
                NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
            }) {
                result.insert(app.id)
            }
        }
        return result
    }
}
