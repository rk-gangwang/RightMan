import AppKit
import FinderSync
import SwiftUI
import RightManKit

enum DirectorySettingsKind: Equatable {
    case sendTo
    case favorites

    var addPanelTitle: String {
        switch self {
        case .sendTo: return L10n.string(.addSendFolderTitle)
        case .favorites: return L10n.string(.addFavoriteFolderTitle)
        }
    }

    var emptyText: String {
        switch self {
        case .sendTo: return L10n.string(.sendToEmpty)
        case .favorites: return L10n.string(.favoritesEmpty)
        }
    }

    func countText(_ count: Int) -> String {
        switch self {
        case .sendTo: return L10n.format(.sendToCount, String(count))
        case .favorites: return L10n.format(.favoritesCount, String(count))
        }
    }
}

struct DirectorySettingsEntry: Identifiable, Equatable {
    let id: String
    let title: String
    let path: String
}

/// State shared by the settings window content. Every change is persisted
/// immediately to the shared config file.
@MainActor
final class SettingsModel: ObservableObject {
    let store: SharedConfigStore?
    @Published var config: AppConfig
    @Published var extensionEnabled: Bool
    @Published var extensionStateKnown: Bool
    @Published var fullDiskAccessStatus: FullDiskAccessStatus
    @Published var isCheckingFullDiskAccess: Bool
    @Published var configNotice: String?
    @Published var errorMessage: String?
    private var needsFullDiskAccessRecheck = false
    private var probeAfterReturningFromSettings = false

    init() {
        self.store = SharedConfigStore.defaultStore()
        self.extensionEnabled = false
        self.extensionStateKnown = false
        self.fullDiskAccessStatus = .unknown
        self.isCheckingFullDiskAccess = false
        self.configNotice = nil
        self.errorMessage = nil

        if let store {
            let outcome = store.loadConfigOutcome()
            self.config = outcome.config
            switch outcome {
            case .loaded:
                break
            case .recoveredFromBackup:
                self.configNotice = L10n.string(.configRecoveredFromBackup)
            case .resetToDefaults:
                self.configNotice = L10n.string(.configResetToDefaults)
            }
        } else {
            self.config = AppConfig.defaults()
            self.errorMessage = L10n.string(.sharedConfigUnavailable)
        }
    }

    func refreshEnvironment(probeFullDiskAccess: Bool = false) {
        if let known = FinderExtensionState.enabledState() {
            extensionStateKnown = true
            extensionEnabled = known
        } else {
            extensionStateKnown = false
            extensionEnabled = false
        }
        if probeFullDiskAccess || probeAfterReturningFromSettings {
            probeAfterReturningFromSettings = false
            if isCheckingFullDiskAccess {
                needsFullDiskAccessRecheck = true
            } else {
                checkFullDiskAccess()
            }
        }
    }

    private func checkFullDiskAccess() {
        isCheckingFullDiskAccess = true
        Task { [weak self] in
            let status = await Task.detached(priority: .utility) {
                FullDiskAccessProbe.check()
            }.value
            guard let self else { return }
            self.fullDiskAccessStatus = status
            self.isCheckingFullDiskAccess = false
            if self.needsFullDiskAccessRecheck {
                self.needsFullDiskAccessRecheck = false
                self.checkFullDiskAccess()
            }
        }
    }

    func openExtensionSettings() {
        FIFinderSyncController.showExtensionManagementInterface()
    }

    func openFullDiskAccessSettings() {
        // Returning from System Settings should refresh the permission status.
        probeAfterReturningFromSettings = true
        let candidates = [
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:"
        ]
        for candidate in candidates {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) {
                return
            }
        }
        probeAfterReturningFromSettings = false
    }

    /// Finds the running app in Finder so the FDA list's "+" flow (or a drag
    /// into the list) is discoverable, including for the Debug build in /tmp.
    ///
    /// `selectFile` was chosen after a real check: `activateFileViewerSelecting`
    /// hid the user's existing Finder window, while this API opened a separate
    /// Debug window and kept that window visible.
    func revealAppInFinder() {
        let appURL = Bundle.main.bundleURL
        _ = NSWorkspace.shared.selectFile(
            appURL.path,
            inFileViewerRootedAtPath: appURL.deletingLastPathComponent().path
        )
    }

    private func persist(_ candidate: AppConfig) {
        guard let store else {
            errorMessage = L10n.string(.sharedConfigUnavailable)
            return
        }
        do {
            try store.saveConfig(candidate)
            config = candidate
            configNotice = nil
            errorMessage = nil
        } catch {
            // Keep the previous in-memory value so SwiftUI fields snap back
            // when the on-disk write fails.
            errorMessage = L10n.format(.saveSettingsFailed, error.localizedDescription)
        }
    }

    func setToolEnabled(_ kind: ToolKind, _ enabled: Bool) {
        mutate { cfg in
            if let index = cfg.tools.firstIndex(where: { $0.id == kind.rawValue }) {
                cfg.tools[index].enabled = enabled
            } else {
                cfg.tools.append(ToolPreference(id: kind.rawValue, enabled: enabled))
            }
        }
    }

    func setToolTitle(_ kind: ToolKind, _ title: String) {
        var changed = config
        guard changed.setToolTitleOverride(kind, title) else { return }
        persist(changed)
    }

    func mutate(_ body: (inout AppConfig) -> Void) {
        var changed = config
        body(&changed)
        persist(changed)
    }

    func enabledBinding(_ kind: ToolKind) -> Binding<Bool> {
        Binding(
            get: { self.config.isToolEnabled(kind) },
            set: { self.setToolEnabled(kind, $0) }
        )
    }

    // MARK: New-file settings (N05 / N07)

    func newFileEnabledBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { self.config.newFileItems.first(where: { $0.id == id })?.enabled ?? false },
            set: { enabled in
                self.mutate { cfg in
                    guard let index = cfg.newFileItems.firstIndex(where: { $0.id == id }) else { return }
                    cfg.newFileItems[index].enabled = enabled
                }
            }
        )
    }

    func setNewFileTitle(_ id: String, _ raw: String) {
        let title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            errorMessage = L10n.string(.displayNameRequired)
            return
        }
        guard let index = config.newFileItems.firstIndex(where: { $0.id == id }) else { return }
        // Some built-in entries (the WPS formats) display a localized label
        // while retaining a stable stored canonical title. Focusing such a
        // field and leaving it unchanged must not rewrite the canonical title
        // or rotate the backup.
        let current = config.newFileItems[index]
        guard title != current.title, title != current.localizedDisplayTitle else { return }
        mutate { cfg in
            guard cfg.newFileItems.indices.contains(index),
                  cfg.newFileItems[index].id == id else { return }
            cfg.newFileItems[index].title = title
        }
    }

    func setNewFileExtension(_ id: String, _ raw: String) {
        do {
            let ext = try NewFileExtension.normalized(raw)
            mutate { cfg in
                guard let index = cfg.newFileItems.firstIndex(where: { $0.id == id }) else { return }
                cfg.newFileItems[index].fileExtension = ext
            }
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription
                ?? L10n.string(.invalidExtensionFallback)
        }
    }

    func moveNewFileItem(_ id: String, by offset: Int) {
        var changed = config
        guard changed.moveNewFileItem(id: id, by: offset) else { return }
        persist(changed)
    }

    func addNewFileTemplateFromPanel() {
        let panel = NSOpenPanel()
        panel.title = L10n.string(.addTemplatePanelTitle)
        panel.prompt = L10n.string(.addButton)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        addNewFileTemplate(from: url)
    }

    func addNewFileTemplate(from source: URL) {
        guard let store else {
            errorMessage = L10n.string(.sharedConfigUnavailable)
            return
        }
        var imported: NewFileItem?
        do {
            let item = try NewFileTemplateLibrary.importTemplate(from: source, into: store)
            imported = item
            var changed = config
            changed.newFileItems.append(item)
            try store.saveConfig(changed)
            config = changed
            configNotice = nil
            errorMessage = nil
        } catch {
            if let imported {
                try? NewFileTemplateLibrary.removeTemplate(for: imported, from: store)
            }
            errorMessage = error.localizedDescription
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L10n.string(.unableAddTemplateTitle)
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: L10n.string(.okButton))
            alert.runModal()
        }
    }

    func deleteNewFileTemplate(_ id: String) {
        guard let store,
              let item = config.newFileItems.first(where: { $0.id == id }),
              !item.isBuiltin else { return }
        var changed = config
        changed.newFileItems.removeAll { $0.id == id }
        do {
            try store.saveConfig(changed)
            config = changed
            configNotice = nil
            errorMessage = nil
        } catch {
            errorMessage = L10n.format(.deleteTemplateFailed, error.localizedDescription)
            return
        }
        do {
            try NewFileTemplateLibrary.removeTemplate(for: item, from: store)
        } catch {
            errorMessage = L10n.format(.templateRemovedCopyDeleteFailed,
                                       error.localizedDescription)
        }
    }

    // MARK: Directory lists (D03 / D04)

    func directoryEntries(for kind: DirectorySettingsKind) -> [DirectorySettingsEntry] {
        switch kind {
        case .sendTo:
            return config.sendDestinations.map {
                DirectorySettingsEntry(id: $0.id, title: $0.title, path: $0.path)
            }
        case .favorites:
            return config.favoriteDirectories.map {
                DirectorySettingsEntry(id: $0.id, title: $0.title, path: $0.path)
            }
        }
    }

    func addDirectoryFromPanel(for kind: DirectorySettingsKind) {
        let panel = NSOpenPanel()
        panel.title = kind.addPanelTitle
        panel.prompt = L10n.string(.addButton)
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        addDirectory(url, to: kind)
    }

    func addDirectory(_ url: URL, to kind: DirectorySettingsKind) {
        var isDirectory: ObjCBool = false
        guard url.path.hasPrefix("/"),
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            errorMessage = L10n.string(.selectedPathNotFolder)
            return
        }
        let path = url.standardizedFileURL.path
        let rawTitle = url.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? (path == "/" ? L10n.string(.rootDirTitle) : path) : rawTitle
        let id = UUID().uuidString.lowercased()
        mutate { cfg in
            switch kind {
            case .sendTo:
                cfg.sendDestinations.append(SendDestination(id: id, title: title, path: path))
            case .favorites:
                cfg.favoriteDirectories.append(FavoriteDirectory(id: id, title: title, path: path))
            }
        }
    }

    func setDirectoryTitle(_ id: String, in kind: DirectorySettingsKind, to rawTitle: String) {
        let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            errorMessage = L10n.string(.displayNameRequired)
            return
        }
        mutate { cfg in
            switch kind {
            case .sendTo:
                guard let index = cfg.sendDestinations.firstIndex(where: { $0.id == id }) else { return }
                cfg.sendDestinations[index].title = title
            case .favorites:
                guard let index = cfg.favoriteDirectories.firstIndex(where: { $0.id == id }) else { return }
                cfg.favoriteDirectories[index].title = title
            }
        }
    }

    func removeDirectory(_ id: String, from kind: DirectorySettingsKind) {
        mutate { cfg in
            switch kind {
            case .sendTo:
                cfg.sendDestinations.removeAll { $0.id == id }
            case .favorites:
                cfg.favoriteDirectories.removeAll { $0.id == id }
            }
        }
    }

    func moveDirectory(_ id: String, in kind: DirectorySettingsKind, by offset: Int) {
        var changed = config
        switch kind {
        case .sendTo:
            guard let index = changed.sendDestinations.firstIndex(where: { $0.id == id }),
                  changed.sendDestinations.indices.contains(index + offset) else { return }
            changed.sendDestinations.swapAt(index, index + offset)
        case .favorites:
            guard let index = changed.favoriteDirectories.firstIndex(where: { $0.id == id }),
                  changed.favoriteDirectories.indices.contains(index + offset) else { return }
            changed.favoriteDirectories.swapAt(index, index + offset)
        }
        persist(changed)
    }

}
