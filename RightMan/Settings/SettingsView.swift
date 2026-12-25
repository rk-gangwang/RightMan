import SwiftUI
import RightManKit

enum SettingsSection: String, CaseIterable, Identifiable {
    case menuItems
    case newFile
    case sendTo
    case favorites
    case folderIcons
    case settings

    var id: String { rawValue }

    /// 文件夹图标功能已按用户决定暂缓（2026-12-23）。保留 case 与占位页，
    /// 等以后恢复时再从 primarySections 中放出来。
    static var primarySections: [SettingsSection] {
        allCases.filter { $0 != .folderIcons && $0 != .settings }
    }

    var title: String {
        switch self {
        case .menuItems: return L10n.string(.sectionMenuItems)
        case .newFile: return L10n.string(.sectionNewFile)
        case .sendTo: return L10n.string(.sectionSendTo)
        case .favorites: return L10n.string(.sectionFavorites)
        case .folderIcons: return L10n.string(.sectionFolderIcons)
        case .settings: return L10n.string(.sectionSettings)
        }
    }

    var systemImage: String {
        switch self {
        case .menuItems: return "checklist"
        case .newFile: return "doc.badge.plus"
        case .sendTo: return "arrow.right.doc.on.clipboard"
        case .favorites: return "star"
        case .folderIcons: return "folder"
        case .settings: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: SettingsModel
    @State private var selection: SettingsSection = .menuItems

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                // App identity lockup: the unified ink-and-arrow app mark at
                // 38 pt, followed by the wordmark.
                HStack(spacing: 9) {
                    ZStack {
                        if let logo = BrandAssets.sidebarBrandLogo {
                            Image(nsImage: logo)
                                .resizable()
                                .interpolation(.high)
                                .scaledToFit()
                        }
                    }
                    .frame(width: 38, height: 38)
                    .accessibilityHidden(true)

                    Text(L10n.string(.sidebarBrandName))
                        .font(.system(size: 15, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 8)

                Divider()
                    .padding(.horizontal, 10)

                List(SettingsSection.primarySections, selection: $selection) { section in
                    Label(section.title, systemImage: section.systemImage)
                        .tag(section)
                }
                .listStyle(.sidebar)

                HStack(spacing: 0) {
                    Text(L10n.format(.sidebarVersionLabel, appVersion))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("sidebarVersionLabel")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 9)

                Divider()

                List(selection: $selection) {
                    Label(SettingsSection.settings.title,
                          systemImage: SettingsSection.settings.systemImage)
                        .tag(SettingsSection.settings)
                }
                .listStyle(.sidebar)
                .frame(height: 44)
                .scrollDisabled(true)
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 190, max: 260)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(selection.title).font(.title2).bold()
                    if let notice = model.configNotice {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    }
                    if let error = model.errorMessage {
                        Text(error).foregroundStyle(.red)
                    }
                    detail
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(L10n.string(.settingsWindowTitle))
        }
        .frame(minWidth: 720, minHeight: 520)
        .onAppear { model.refreshEnvironment() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshEnvironment()
        }
        // Closing the window / quitting with a text field still being edited
        // must not discard its draft. Resigning first responder runs the
        // field's normal blur commit before the window or app goes away.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { note in
            guard let window = note.object as? NSWindow,
                  window.identifier?.rawValue == "RightManSettingsWindow" else { return }
            window.makeFirstResponder(nil)
            // The SwiftUI focus change and the resulting commit are applied
            // on the next main-loop turn; let them run before closure ends.
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    private var appVersion: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .menuItems:
            MenuItemsSettingsView()
        case .newFile:
            NewFileSettingsView()
        case .sendTo:
            DirectorySettingsView(kind: .sendTo)
        case .favorites:
            DirectorySettingsView(kind: .favorites)
        case .folderIcons:
            IconSettingsPlaceholder()
        case .settings:
            SettingsEnvironmentView()
        }
    }
}

/// The "设置" page: environment status and permission guidance. This is the
/// only page that shows the checks that used to sit above every settings page.
struct SettingsEnvironmentView: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        Text(L10n.string(.settingsPageIntro))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        EnvironmentCheckCard()
            .task {
                // Entering this page is an explicit user request to look at
                // the permission state, so probe even on the first visit.
                model.refreshEnvironment(probeFullDiskAccess: true)
            }
        WeChatContactCard()
    }
}

struct WeChatContactCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(L10n.string(.contactTitle), systemImage: "qrcode")
                .font(.headline)
            HStack(alignment: .center, spacing: 16) {
                if let qrCode = BrandAssets.wechatContactQRCode {
                    Image(nsImage: qrCode)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 156, height: 156)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
                        }
                        .accessibilityLabel(Text(L10n.string(.contactQRCodeA11y)))
                }
                Text(L10n.string(.contactWeChatPrompt))
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }
}

struct EnvironmentCheckCard: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(L10n.string(.environmentCheck), systemImage: "checkmark.shield")
                    .font(.headline)
                Spacer()
                Button(L10n.string(.recheck)) {
                    model.refreshEnvironment(probeFullDiskAccess: true)
                }
                .disabled(model.isCheckingFullDiskAccess)
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(model.extensionStateKnown && model.extensionEnabled ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(L10n.string(.finderExtension))
                Text(model.extensionStateKnown
                     ? L10n.string(model.extensionEnabled ? .enabledState : .disabledState)
                     : L10n.string(.unknown))
                    .foregroundStyle(model.extensionStateKnown && model.extensionEnabled
                                     ? Color.secondary : Color.orange)
                Spacer()
                Button(L10n.string(.openFinderExtensionSettings)) { model.openExtensionSettings() }
            }
            if !model.extensionStateKnown || !model.extensionEnabled {
                Text(L10n.string(.envExtensionHelp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(L10n.string(.envMenuHelp))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            HStack(spacing: 6) {
                Circle().fill(fullDiskAccessColor).frame(width: 8, height: 8)
                Text(L10n.string(.fullDiskAccess))
                Text(model.isCheckingFullDiskAccess
                     ? L10n.string(.checking)
                     : model.fullDiskAccessStatus.displayName)
                    .foregroundStyle(fullDiskAccessTextColor)
                Spacer()
                Button(L10n.string(.openFullDiskAccessSettings)) {
                    model.openFullDiskAccessSettings()
                }
            }

            if model.fullDiskAccessStatus != .likelyGranted {
                Text(L10n.string(.envFDAHowToTitle))
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Text(L10n.string(.envFDASteps))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L10n.string(.envShowAppInFinder)) {
                    model.revealAppInFinder()
                }
                Text(L10n.format(.envFDAAppPath, Bundle.main.bundleURL.path))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(Bundle.main.bundleURL.path)
            } else {
                Text(L10n.string(.envFDAGrantedNote))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(L10n.string(.envFDATip))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
    }

    private var fullDiskAccessColor: Color {
        if model.isCheckingFullDiskAccess { return .gray }
        switch model.fullDiskAccessStatus {
        case .likelyGranted: return .green
        case .likelyDenied: return .orange
        case .unknown: return .gray
        }
    }

    private var fullDiskAccessTextColor: Color {
        if model.isCheckingFullDiskAccess { return .secondary }
        return model.fullDiskAccessStatus == .likelyGranted ? .secondary : .orange
    }
}

/// The first sidebar page: one row per top-level right-click function. The
/// checkbox and custom-name field edit the same `ToolPreference` used by the
/// menu, so both changes take effect on the next context menu immediately.
struct MenuItemsSettingsView: View {
    @EnvironmentObject private var model: SettingsModel

    private let items = ToolKind.configurableMenuItems
    private let menuNameWidth: CGFloat = 150

    var body: some View {
        Text(L10n.string(.menuItemsIntro))
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.string(.enabledState)).frame(width: 48, alignment: .leading)
                Color.clear.frame(width: 22, height: 1)
                Text(L10n.string(.sectionMenuItems))
                    .frame(width: menuNameWidth, alignment: .leading)
                Text(L10n.string(.customMenuName))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 4)

            Divider()

            ForEach(Array(items.enumerated()), id: \.element) { index, kind in
                HStack(spacing: 8) {
                    Toggle(isOn: model.enabledBinding(kind)) { EmptyView() }
                        .toggleStyle(.checkbox)
                        .labelsHidden()
                        .frame(width: 48, alignment: .leading)
                        .accessibilityLabel(L10n.format(.toggleEnabledA11y, kind.defaultTitle))

                    MenuItemSettingsIcon(kind: kind, config: model.config)

                    Text(kind.defaultTitle)
                        .frame(width: menuNameWidth, alignment: .leading)

                    if kind.allowsCustomTitle {
                        MenuItemNameField(
                            kind: kind,
                            storedTitle: model.config.toolPreference(kind)?.trimmedTitleOverride
                        )
                    } else {
                        Text(L10n.string(.pasteTitleAutomatic))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)

                if index < items.count - 1 {
                    Divider().padding(.horizontal, 12)
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: 8)
            .fill(Color(nsColor: .controlBackgroundColor)))

        let enabledCount = items.filter { model.config.isToolEnabled($0) }.count
        Text(L10n.format(.menuItemsEnabledCount,
                         String(enabledCount), String(items.count)))
            .font(.caption)
            .foregroundStyle(.secondary)

        Text(L10n.string(.menuItemsFootnote))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        Text(L10n.string(.servicesHint))
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Buffers a custom menu title until Return or focus loss. Binding the shared
/// config on every keystroke rewrote config.json and rotated the only backup
/// for each character. The view also normalizes the displayed value after a
/// successful write (or restores the persisted value after a failed one).
private struct MenuItemNameField: View {
    @EnvironmentObject private var model: SettingsModel
    let kind: ToolKind
    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(kind: ToolKind, storedTitle: String?) {
        self.kind = kind
        _draft = State(initialValue: storedTitle ?? "")
    }

    private var storedTitle: String {
        model.config.toolPreference(kind)?.trimmedTitleOverride ?? ""
    }

    var body: some View {
        TextField(kind.defaultTitle, text: $draft)
            .textFieldStyle(.roundedBorder)
            .frame(maxWidth: .infinity)
            .focused($isFocused)
            .onSubmit { commit() }
            .onChange(of: isFocused) { wasFocused, _ in
                if wasFocused { commit() }
            }
            .onChange(of: storedTitle) { _, newValue in
                if !isFocused { draft = newValue }
            }
            .onDisappear { commit() }
            .accessibilityLabel(L10n.format(.displayNameA11y, kind.defaultTitle))
    }

    private func commit() {
        model.setToolTitle(kind, draft)
        // setToolTitle trims; if persistence failed the config is unchanged.
        // Either way show the value that is actually stored on disk.
        draft = storedTitle
    }
}

/// Reuses the exact menu icon mapping so the picker reads like the menu.
private struct MenuItemSettingsIcon: View {
    let kind: ToolKind
    let config: AppConfig

    var body: some View {
        if let icon = MenuIconResolver.icon(forActionID: kind.rawValue, config: config),
           let image = MenuIconImageFactory.image(for: icon) {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
        } else {
            Color.clear
                .frame(width: 18, height: 18)
                .accessibilityHidden(true)
        }
    }
}

/// The "新建文件" page (N05 / N07): enable, rename, and change the suffix of
/// the built-in templates, plus import/remove user templates. Edits are
/// committed on Return or when the field loses focus, so a partially typed
/// name is never written to the shared config.
struct NewFileSettingsView: View {
    @EnvironmentObject private var model: SettingsModel
    @State private var pendingDeletion: NewFileItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !model.config.isToolEnabled(.newFile) {
                Label(L10n.string(.newFileDisabledNote),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(L10n.string(.newFileIntro))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Text(L10n.string(.enabledState)).frame(width: 48, alignment: .leading)
                Color.clear.frame(width: 22, height: 1)
                Text(L10n.string(.displayName)).frame(width: 150, alignment: .leading)
                Text(L10n.string(.suffix)).frame(width: 76, alignment: .leading)
                Text(L10n.string(.source)).frame(width: 48, alignment: .leading)
                Spacer(minLength: 0)
                Text(L10n.string(.sortColumn)).frame(width: 56, alignment: .center)
                Color.clear.frame(width: 24, height: 1)
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            LazyVStack(spacing: 0) {
                ForEach(Array(model.config.newFileItems.enumerated()),
                        id: \.element.id) { index, item in
                    NewFileSettingsRow(
                        item: item,
                        canMoveUp: index > 0,
                        canMoveDown: index < model.config.newFileItems.count - 1,
                        requestDeletion: { pendingDeletion = item }
                    )
                    Divider()
                }
            }

            HStack(spacing: 12) {
                Button {
                    model.addNewFileTemplateFromPanel()
                } label: {
                    Label(L10n.string(.addTemplateFile), systemImage: "plus")
                }
                Spacer()
                Text(L10n.format(.customTemplateCount,
                                 String(model.config.newFileItems.filter { !$0.isBuiltin }.count)))
                    .foregroundStyle(.secondary)
            }

            Text(L10n.string(.customTemplatesNote))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert(L10n.string(.deleteCustomTemplateTitle),
               isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } })) {
            Button(L10n.string(.deleteButton), role: .destructive) {
                if let pendingDeletion {
                    model.deleteNewFileTemplate(pendingDeletion.id)
                }
                pendingDeletion = nil
            }
            Button(L10n.string(.cancelButton), role: .cancel) { pendingDeletion = nil }
        } message: {
            Text(L10n.format(.deleteCustomTemplateMessage,
                             pendingDeletion?.localizedDisplayTitle ?? ""))
        }
    }
}

private struct NewFileSettingsRow: View {
    @EnvironmentObject private var model: SettingsModel
    let item: NewFileItem
    let canMoveUp: Bool
    let canMoveDown: Bool
    let requestDeletion: () -> Void

    private enum Field: Hashable { case title, fileExtension }
    @State private var titleDraft: String
    @State private var extensionDraft: String
    @FocusState private var focusedField: Field?

    init(item: NewFileItem, canMoveUp: Bool, canMoveDown: Bool,
         requestDeletion: @escaping () -> Void) {
        self.item = item
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.requestDeletion = requestDeletion
        _titleDraft = State(initialValue: item.localizedDisplayTitle)
        _extensionDraft = State(initialValue: item.fileExtension)
    }

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: model.newFileEnabledBinding(item.id)) { EmptyView() }
                .toggleStyle(.checkbox)
                .labelsHidden()
                .frame(width: 48, alignment: .leading)
                .accessibilityLabel(L10n.format(.toggleEnabledA11y, item.localizedDisplayTitle))

            Image(systemName: item.symbolName)
                .frame(width: 22, height: 22)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            TextField(L10n.string(.displayName), text: $titleDraft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 150)
                .focused($focusedField, equals: .title)
                .onSubmit { commitTitle() }
                .accessibilityLabel(L10n.format(.displayNameA11y, item.localizedDisplayTitle))

            TextField(L10n.string(.suffix), text: $extensionDraft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 76)
                .focused($focusedField, equals: .fileExtension)
                .onSubmit { commitExtension() }
                .accessibilityLabel(L10n.format(.extensionA11y, item.localizedDisplayTitle))

            Text(L10n.string(item.isBuiltin ? .builtIn : .custom))
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)

            Spacer(minLength: 0)

            HStack(spacing: 0) {
                Button {
                    model.moveNewFileItem(item.id, by: -1)
                } label: {
                    Image(systemName: "arrow.up").frame(width: 28, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveUp)
                .help(L10n.string(.moveUp))
                .accessibilityLabel(L10n.format(.moveUpA11y, item.localizedDisplayTitle))

                Button {
                    model.moveNewFileItem(item.id, by: 1)
                } label: {
                    Image(systemName: "arrow.down").frame(width: 28, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveDown)
                .help(L10n.string(.moveDown))
                .accessibilityLabel(L10n.format(.moveDownA11y, item.localizedDisplayTitle))
            }
            .frame(width: 56)

            if item.isBuiltin {
                Color.clear.frame(width: 24, height: 24)
            } else {
                Button(action: requestDeletion) {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .help(L10n.string(.deleteTemplateHelp))
                .frame(width: 24)
                .accessibilityLabel(L10n.format(.deleteTemplateA11y, item.localizedDisplayTitle))
            }
        }
        .padding(.vertical, 5)
        .onChange(of: focusedField) { oldField, _ in
            if oldField == .title { commitTitle() }
            if oldField == .fileExtension { commitExtension() }
        }
        .onChange(of: item.title) { _, newValue in
            if focusedField != .title { titleDraft = item.localizedDisplayTitle }
        }
        .onChange(of: item.fileExtension) { _, newValue in
            if focusedField != .fileExtension { extensionDraft = newValue }
        }
        .onDisappear {
            commitTitle()
            commitExtension()
        }
    }

    private func commitTitle() {
        model.setNewFileTitle(item.id, titleDraft)
        if let saved = model.config.newFileItems.first(where: { $0.id == item.id }) {
            titleDraft = saved.localizedDisplayTitle
        }
    }

    private func commitExtension() {
        model.setNewFileExtension(item.id, extensionDraft)
        if let saved = model.config.newFileItems.first(where: { $0.id == item.id }) {
            extensionDraft = saved.fileExtension
        }
    }
}

/// D03 / D04: both directory lists keep their order from `AppConfig` and
/// store only absolute paths. A directory can be added more than once.
struct DirectorySettingsView: View {
    @EnvironmentObject private var model: SettingsModel
    let kind: DirectorySettingsKind
    @State private var pendingRemoval: DirectorySettingsEntry?

    private var entries: [DirectorySettingsEntry] {
        model.directoryEntries(for: kind)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(kind == .sendTo
                 ? L10n.string(.sendDirsIntro)
                 : L10n.string(.favoritesIntro))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if entries.isEmpty {
                Text(kind.emptyText)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 10)
            } else {
                HStack(spacing: 8) {
                    Text(L10n.string(.iconColumn)).frame(width: 22, alignment: .leading)
                    Text(L10n.string(.actualPathColumn)).frame(maxWidth: .infinity, alignment: .leading)
                    Text(L10n.string(.displayName)).frame(width: 160, alignment: .leading)
                    Color.clear.frame(width: 84, height: 1)
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                LazyVStack(spacing: 0) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        DirectorySettingsRow(
                            kind: kind,
                            entry: entry,
                            canMoveUp: index > 0,
                            canMoveDown: index < entries.count - 1,
                            requestRemoval: { pendingRemoval = entry }
                        )
                        Divider()
                    }
                }
            }

            HStack(spacing: 12) {
                Button {
                    model.addDirectoryFromPanel(for: kind)
                } label: {
                    Label(L10n.string(.addFolder), systemImage: "plus")
                }
                Spacer()
                Text(kind.countText(entries.count))
                    .foregroundStyle(.secondary)
            }

            Text(L10n.string(.directoryNote))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .alert(L10n.string(.removeDirectoryTitle),
               isPresented: Binding(
                    get: { pendingRemoval != nil },
                    set: { if !$0 { pendingRemoval = nil } })) {
            Button(L10n.string(.removeButton), role: .destructive) {
                if let pendingRemoval {
                    model.removeDirectory(pendingRemoval.id, from: kind)
                }
                pendingRemoval = nil
            }
            Button(L10n.string(.cancelButton), role: .cancel) { pendingRemoval = nil }
        } message: {
            Text(L10n.format(.removeDirectoryMessage,
                             pendingRemoval?.title ?? "", pendingRemoval?.path ?? ""))
        }
    }
}

private struct DirectorySettingsRow: View {
    @EnvironmentObject private var model: SettingsModel
    let kind: DirectorySettingsKind
    let entry: DirectorySettingsEntry
    let canMoveUp: Bool
    let canMoveDown: Bool
    let requestRemoval: () -> Void

    @State private var titleDraft: String
    @FocusState private var titleFocused: Bool

    init(kind: DirectorySettingsKind, entry: DirectorySettingsEntry,
         canMoveUp: Bool, canMoveDown: Bool,
         requestRemoval: @escaping () -> Void) {
        self.kind = kind
        self.entry = entry
        self.canMoveUp = canMoveUp
        self.canMoveDown = canMoveDown
        self.requestRemoval = requestRemoval
        _titleDraft = State(initialValue: entry.title)
    }

    private var pathAvailable: Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: entry.path, isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(entry.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .help(entry.path)
                if !pathAvailable {
                    Text(L10n.string(.pathUnavailable))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(pathAvailable
                                ? L10n.format(.pathA11y, entry.path)
                                : L10n.format(.pathUnavailableA11y, entry.path))

            TextField(L10n.string(.displayName), text: $titleDraft)
                .textFieldStyle(.roundedBorder)
                .frame(width: 160)
                .focused($titleFocused)
                .onSubmit { commitTitle() }
                .accessibilityLabel(L10n.format(.displayNameA11y, entry.title))

            HStack(spacing: 0) {
                Button {
                    model.moveDirectory(entry.id, in: kind, by: -1)
                } label: {
                    Image(systemName: "arrow.up").frame(width: 28, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveUp)
                .help(L10n.string(.moveUp))
                .accessibilityLabel(L10n.format(.moveUpA11y, entry.title))

                Button {
                    model.moveDirectory(entry.id, in: kind, by: 1)
                } label: {
                    Image(systemName: "arrow.down").frame(width: 28, height: 22)
                }
                .buttonStyle(.borderless)
                .disabled(!canMoveDown)
                .help(L10n.string(.moveDown))
                .accessibilityLabel(L10n.format(.moveDownA11y, entry.title))

                Button(action: requestRemoval) {
                    Image(systemName: "trash").frame(width: 28, height: 22)
                }
                .buttonStyle(.borderless)
                .help(L10n.string(.removeDirectoryHelp))
                .accessibilityLabel(L10n.format(.removeDirectoryA11y, entry.title))
            }
            .frame(width: 84)
        }
        .padding(.vertical, 4)
        .onChange(of: titleFocused) { oldValue, _ in
            if oldValue { commitTitle() }
        }
        .onChange(of: entry.title) { _, newValue in
            if !titleFocused { titleDraft = newValue }
        }
        .onDisappear { commitTitle() }
    }

    private func commitTitle() {
        model.setDirectoryTitle(entry.id, in: kind, to: titleDraft)
        if let saved = model.directoryEntries(for: kind).first(where: { $0.id == entry.id }) {
            titleDraft = saved.title
        }
    }
}

/// 文件夹图标功能已按用户要求暂缓（2026-12-23）：入口已隐藏，占位页保留，
/// 等后续恢复时再接入真正的编辑器。
struct IconSettingsPlaceholder: View {
    @EnvironmentObject private var model: SettingsModel

    var body: some View {
        Text(L10n.format(.folderIconsConfigured, String(model.config.iconPresets.count)))
            .foregroundStyle(.secondary)
        Text(L10n.string(.folderIconsFuture))
            .foregroundStyle(.secondary)
    }
}
