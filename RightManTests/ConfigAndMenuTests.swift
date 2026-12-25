import XCTest
import RightManKit

final class ConfigStoreTests: XCTestCase {
    private func makeStore() -> (SharedConfigStore, URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManTests-\(UUID().uuidString)", isDirectory: true)
        return (SharedConfigStore(directoryURL: dir), dir)
    }

    func testDefaultsRoundTrip() throws {
        let config = AppConfig.defaults()
        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
        XCTAssertEqual(config, decoded)
        XCTAssertEqual(config.newFileItems.count, 12)
        XCTAssertEqual(config.newFileItems.map(\.fileExtension),
                       ["txt", "rtf", "xml", "docx", "xlsx", "pptx",
                        "pages", "numbers", "key", "ai", "psd", "md"])
        XCTAssertEqual(ToolKind.allCases.count, config.tools.count)
    }

    func testSaveLoadPlainConfig() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = AppConfig.defaults()
        config.tools[0].enabled = false
        config.favoriteDirectories.append(FavoriteDirectory(title: "文档", path: "/tmp"))
        try store.saveConfig(config)

        XCTAssertTrue(FileManager.default.fileExists(atPath: store.configURL.path))
        XCTAssertEqual(store.loadConfig(), config.normalized())
    }

    func testUnchangedConfigDoesNotRewriteFilesOrRotateBackup() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var first = AppConfig.defaults()
        first.favoriteDirectories = [FavoriteDirectory(title: "第一版", path: "/tmp/one")]
        var second = first
        second.favoriteDirectories = [FavoriteDirectory(title: "第二版", path: "/tmp/two")]
        try store.saveConfig(first)
        try store.saveConfig(second)

        let configBytes = try Data(contentsOf: store.configURL)
        let backupBytes = try Data(contentsOf: store.backupURL)
        try store.saveConfig(second)

        XCTAssertEqual(try Data(contentsOf: store.configURL), configBytes)
        XCTAssertEqual(try Data(contentsOf: store.backupURL), backupBytes)
        XCTAssertEqual(store.loadConfig(), second.normalized())
    }

    func testBackupWriteFailureLeavesTheCurrentConfigUntouched() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var first = AppConfig.defaults()
        first.favoriteDirectories = [FavoriteDirectory(title: "第一版", path: "/tmp/one")]
        var second = first
        second.favoriteDirectories = [FavoriteDirectory(title: "第二版", path: "/tmp/two")]
        try store.saveConfig(first)
        try store.saveConfig(second)
        let configBytes = try Data(contentsOf: store.configURL)

        // Make the recovery-copy path unwritable without losing the valid
        // current file. A failed save must report failure and change neither.
        try FileManager.default.removeItem(at: store.backupURL)
        try FileManager.default.createDirectory(at: store.backupURL,
                                                withIntermediateDirectories: true)
        var third = second
        third.favoriteDirectories = [FavoriteDirectory(title: "第三版", path: "/tmp/three")]
        XCTAssertThrowsError(try store.saveConfig(third))
        XCTAssertEqual(try Data(contentsOf: store.configURL), configBytes)
        XCTAssertEqual(store.loadConfig(), second.normalized())
    }

    func testCorruptConfigFallsBackToBackup() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var first = AppConfig.defaults()
        first.favoriteDirectories = [FavoriteDirectory(title: "A", path: "/tmp/a")]
        try store.saveConfig(first)
        var second = first
        second.favoriteDirectories = [FavoriteDirectory(title: "B", path: "/tmp/b")]
        try store.saveConfig(second)

        try Data("{ this is not json".utf8).write(to: store.configURL)
        XCTAssertEqual(store.loadConfig().favoriteDirectories, first.favoriteDirectories)
        XCTAssertEqual(store.loadConfigOutcome(), .recoveredFromBackup(first.normalized()))
    }

    func testCorruptConfigWithoutBackupFallsBackToDefaults() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        try store.ensureDirectory()
        try Data("broken".utf8).write(to: store.configURL)
        XCTAssertEqual(store.loadConfig(), AppConfig.defaults())
        XCTAssertEqual(store.loadConfigOutcome(), .resetToDefaults(.defaults()))
    }

    func testMissingConfigReturnsDefaults() {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertEqual(store.loadConfig(), AppConfig.defaults())
        XCTAssertEqual(store.loadConfigOutcome(), .loaded(.defaults()))
    }

    func testNormalizeAddsMissingToolsAndDropsDuplicates() {
        var config = AppConfig.defaults()
        config.tools = [ToolPreference(id: ToolKind.copyPath.rawValue, enabled: false),
                        ToolPreference(id: ToolKind.copyPath.rawValue, enabled: true),
                        ToolPreference(id: "hideShowSelected", enabled: false)]
        let normalized = config.normalized()
        XCTAssertEqual(normalized.tools.filter { $0.id == ToolKind.copyPath.rawValue }.count, 1)
        XCTAssertEqual(Set(normalized.tools.map(\.id)).count, ToolKind.allCases.count)
        XCTAssertFalse(normalized.tools.contains { $0.id == "hideShowSelected" })
        XCTAssertFalse(normalized.isToolEnabled(.copyPath))
        XCTAssertTrue(normalized.isToolEnabled(.delete))
        XCTAssertTrue(normalized.isToolEnabled(.newFile))
        XCTAssertTrue(normalized.isToolEnabled(.paste))
    }

    func testTitleOverrideAndEmptyOverride() {
        var config = AppConfig.defaults()
        let index = config.tools.firstIndex { $0.id == ToolKind.copyPath.rawValue }!
        config.tools[index].titleOverride = "  我的路径  "
        XCTAssertEqual(config.effectiveTitle(.copyPath), "我的路径")
        config.tools[index].titleOverride = "   "
        XCTAssertEqual(config.effectiveTitle(.copyPath), ToolKind.copyPath.defaultTitle)
    }

    func testCutStateRoundTrip() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let state = CutState(paths: ["/tmp/a", "/tmp/b"], pasteboardChangeCount: 42,
                             createdAt: Date(timeIntervalSince1970: 1_700_000_000))
        try store.saveCutState(state)
        XCTAssertEqual(store.loadCutState(), state)
        try store.saveCutState(nil)
        XCTAssertNil(store.loadCutState())
    }

    func testDirectoryListsRoundTripTitlesOrderAndDuplicatePaths() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        var config = AppConfig.defaults()
        config.sendDestinations = [
            SendDestination(id: "d1", title: "第二个名字", path: "/tmp/same"),
            SendDestination(id: "d2", title: "第一个名字", path: "/tmp/other"),
            SendDestination(id: "d3", title: "允许重复", path: "/tmp/same")
        ]
        config.favoriteDirectories = [
            FavoriteDirectory(id: "f1", title: "常用乙", path: "/tmp/b"),
            FavoriteDirectory(id: "f2", title: "常用甲", path: "/tmp/a")
        ]
        try store.saveConfig(config)

        let loaded = store.loadConfig()
        XCTAssertEqual(loaded.sendDestinations, config.sendDestinations)
        XCTAssertEqual(loaded.favoriteDirectories, config.favoriteDirectories)
        XCTAssertEqual(loaded.sendDestinations.map(\.id), ["d1", "d2", "d3"])
        XCTAssertEqual(loaded.favoriteDirectories.map(\.id), ["f1", "f2"])
    }

    func testReorderingRenamingAndRemovingDirectoryEntriesPersists() throws {
        let (store, dir) = makeStore()
        defer { try? FileManager.default.removeItem(at: dir) }
        let favoriteFolder = dir.appendingPathComponent("favoriteFolder", isDirectory: true)
        try FileManager.default.createDirectory(at: favoriteFolder, withIntermediateDirectories: true)
        var config = AppConfig.defaults()
        config.favoriteDirectories = [
            FavoriteDirectory(id: "f1", title: "A", path: favoriteFolder.path),
            FavoriteDirectory(id: "f2", title: "B", path: "/tmp/b")
        ]
        try store.saveConfig(config)

        config.favoriteDirectories.swapAt(0, 1)
        config.favoriteDirectories[0].title = "改名后"
        try store.saveConfig(config)
        XCTAssertEqual(store.loadConfig().favoriteDirectories.map(\.id), ["f2", "f1"])
        XCTAssertEqual(store.loadConfig().favoriteDirectories.first?.title, "改名后")

        config.favoriteDirectories.removeAll { $0.id == "f1" }
        try store.saveConfig(config)
        XCTAssertEqual(store.loadConfig().favoriteDirectories.map(\.id), ["f2"])
        // Editing the list is config-only; a same-named folder is not removed.
        XCTAssertTrue(FileManager.default.fileExists(atPath: favoriteFolder.path))
    }
}

final class MenuPlanTests: XCTestCase {
    private let itemsContext = MenuContext.items(urls: [URL(fileURLWithPath: "/tmp/a")])
    private let containerContext = MenuContext.container(url: URL(fileURLWithPath: "/tmp"))

    func testMenuContextOriginDirectoryIsOnlyUsedWhenUnambiguous() {
        let base = URL(fileURLWithPath: "/tmp/current", isDirectory: true)
        XCTAssertEqual(MenuContext.container(url: base).originDirectory?.path,
                       base.standardizedFileURL.path)
        XCTAssertEqual(MenuContext.items(urls: [base.appendingPathComponent("a.txt"),
                                                base.appendingPathComponent("folder")]).originDirectory?.path,
                       base.standardizedFileURL.path)
        XCTAssertNil(MenuContext.items(urls: [base.appendingPathComponent("a.txt"),
                                              URL(fileURLWithPath: "/tmp/elsewhere/b.txt")]).originDirectory)
        XCTAssertNil(MenuContext.items(urls: []).originDirectory)
    }

    private func ids(_ nodes: [MenuNode]) -> [String] {
        nodes.compactMap(\.id)
    }

    private func childIDs(_ nodes: [MenuNode], _ submenuID: String) -> [String] {
        guard let node = nodes.first(where: { $0.id == submenuID }),
              case .submenu(_, _, let children) = node else { return [] }
        return ids(children)
    }

    private func setTool(_ config: inout AppConfig, _ kind: ToolKind, enabled: Bool) {
        let index = config.tools.firstIndex { $0.id == kind.rawValue }!
        config.tools[index].enabled = enabled
    }

    private func assertNoAdjacentSeparators(_ nodes: [MenuNode], file: StaticString = #filePath,
                                            line: UInt = #line) {
        var previousWasSeparator = true
        for node in nodes {
            let isSeparator = node == .separator
            if isSeparator && previousWasSeparator {
                XCTFail("leading or adjacent separators", file: file, line: line)
            }
            previousWasSeparator = isSeparator
        }
        if previousWasSeparator { XCTFail("trailing separator", file: file, line: line) }
    }

    func testItemsMenuDefault() {
        let plan = MenuPlanBuilder.build(config: .defaults(), context: itemsContext,
                                         environment: MenuEnvironment(installedOpenInAppIDs: ["terminal"]))
        XCTAssertEqual(ids(plan), ["sendTo", "copyTo", "copyPath", "cut",
                                   "hideSelected", "showSelected", "openInPath", "delete"])
        assertNoAdjacentSeparators(plan)
        XCTAssertEqual(childIDs(plan, "sendTo"), [TransferMenuActions.sendToCustomDestination])
        XCTAssertEqual(childIDs(plan, "copyTo"), [TransferMenuActions.copyToCustomDestination])
        XCTAssertEqual(childIDs(plan, "openInPath"), ["openIn.terminal"])
        XCTAssertFalse(ids(plan).contains("newFile"))
        XCTAssertFalse(ids(plan).contains("paste"))
    }

    func testContainerMenuDefaultWithoutCut() {
        let plan = MenuPlanBuilder.build(config: .defaults(), context: containerContext,
                                         environment: MenuEnvironment())
        XCTAssertEqual(ids(plan), ["newFile", "copyPath", "hideAll", "showAll"])
        assertNoAdjacentSeparators(plan)
        XCTAssertEqual(childIDs(plan, "newFile").count, 12)
        XCTAssertFalse(ids(plan).contains("cut"))
        XCTAssertFalse(ids(plan).contains("delete"))
        XCTAssertFalse(ids(plan).contains("paste"))
        XCTAssertFalse(ids(plan).contains("openInPath"))
    }

    func testMenuUsesNoSeparatorRowsBetweenExtensionCommands() {
        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        let env = MenuEnvironment(cutItemCount: 1,
                                  installedOpenInAppIDs: ["terminal", "vscode"])
        for context in [itemsContext, containerContext] {
            let plan = MenuPlanBuilder.build(config: config, context: context, environment: env)
            XCTAssertFalse(plan.contains(.separator),
                           "The extension menu must not add blank separator rows")
        }
        let items = MenuPlanBuilder.build(config: config, context: itemsContext, environment: env)
        let container = MenuPlanBuilder.build(config: config, context: containerContext, environment: env)
        XCTAssertEqual(ids(items), ["sendTo", "copyTo", "favorites", "copyPath", "cut",
                                    "hideSelected", "showSelected", "openInPath", "delete"])
        XCTAssertEqual(childIDs(items, "sendTo").last,
                       TransferMenuActions.sendToCustomDestination)
        XCTAssertEqual(childIDs(items, "copyTo").last,
                       TransferMenuActions.copyToCustomDestination)
        XCTAssertEqual(ids(container), ["newFile", "paste", "copyPath", "hideAll", "showAll",
                                        "favorites", "openInPath"])
    }

    func testContainerMenuShowsPasteOnlyWhenCutIsValid() {
        var config = AppConfig.defaults()
        let plan = MenuPlanBuilder.build(config: config, context: containerContext,
                                         environment: MenuEnvironment(cutItemCount: 2))
        XCTAssertEqual(ids(plan).prefix(2), ["newFile", "paste"])
        XCTAssertTrue(plan.contains(.action(id: "paste", title: "粘贴 2 项")))

        setTool(&config, .cut, enabled: false)
        let disabled = MenuPlanBuilder.build(config: config, context: containerContext,
                                              environment: MenuEnvironment(cutItemCount: 2))
        XCTAssertFalse(ids(disabled).contains("paste"))
    }

    func testDisabledToolsAreHidden() {
        var config = AppConfig.defaults()
        setTool(&config, .copyPath, enabled: false)
        setTool(&config, .hideSelected, enabled: false)
        setTool(&config, .showSelected, enabled: false)
        setTool(&config, .delete, enabled: false)
        setTool(&config, .openInPath, enabled: false)
        let items = MenuPlanBuilder.build(config: config, context: itemsContext,
                                          environment: MenuEnvironment(installedOpenInAppIDs: ["terminal"]))
        XCTAssertEqual(ids(items), ["sendTo", "copyTo", "cut"])

        setTool(&config, .cut, enabled: false)
        setTool(&config, .hideAll, enabled: false)
        setTool(&config, .showAll, enabled: false)
        let container = MenuPlanBuilder.build(config: config, context: containerContext,
                                               environment: MenuEnvironment())
        XCTAssertFalse(ids(container).contains("cut"))
        XCTAssertFalse(ids(container).contains("copyPath"))
        XCTAssertFalse(ids(container).contains("hideAll"))
    }

    func testDestinationsFavoritesAndTitles() {
        var config = AppConfig.defaults()
        config.sendDestinations = [
            SendDestination(id: "d1", title: "下载", path: "/tmp/Downloads"),
            SendDestination(id: "d2", title: "文档", path: "/tmp/Documents")
        ]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/Project")]
        config.tools[0].titleOverride = "发送到…"

        let items = MenuPlanBuilder.build(config: config, context: itemsContext,
                                          environment: MenuEnvironment())
        XCTAssertEqual(childIDs(items, "sendTo"),
                       ["sendTo.d1", "sendTo.d2",
                        TransferMenuActions.sendToCustomDestination])
        XCTAssertEqual(childIDs(items, "copyTo"),
                       ["copyTo.d1", "copyTo.d2",
                        TransferMenuActions.copyToCustomDestination])
        XCTAssertEqual(childIDs(items, "favorites"), ["favorites.f1"])
        if case .submenu(_, let title, _) = items.first(where: { $0.id == "sendTo" })! {
            XCTAssertEqual(title, "发送到…")
        } else { XCTFail("sendTo should be a submenu") }

        let container = MenuPlanBuilder.build(config: config, context: containerContext,
                                               environment: MenuEnvironment())
        XCTAssertFalse(ids(container).contains("sendTo"))
        XCTAssertFalse(ids(container).contains("copyTo"))
        XCTAssertEqual(childIDs(container, "favorites"), ["favorites.f1"])
        assertNoAdjacentSeparators(items)
        assertNoAdjacentSeparators(container)

        setTool(&config, .favorites, enabled: false)
        XCTAssertFalse(ids(MenuPlanBuilder.build(config: config, context: itemsContext,
                                                  environment: MenuEnvironment())).contains("favorites"))
    }

    func testCustomPathStaysAtTheBottomWhenThereAreNoSavedDestinations() {
        var config = AppConfig.defaults()
        var plan = MenuPlanBuilder.build(config: config, context: itemsContext,
                                         environment: MenuEnvironment())
        XCTAssertEqual(childIDs(plan, "sendTo"), [TransferMenuActions.sendToCustomDestination])
        XCTAssertEqual(childIDs(plan, "copyTo"), [TransferMenuActions.copyToCustomDestination])

        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        plan = MenuPlanBuilder.build(config: config, context: itemsContext,
                                     environment: MenuEnvironment())
        XCTAssertEqual(childIDs(plan, "sendTo"),
                       ["sendTo.d1", TransferMenuActions.sendToCustomDestination])

        setTool(&config, .sendTo, enabled: false)
        plan = MenuPlanBuilder.build(config: config, context: itemsContext,
                                     environment: MenuEnvironment())
        XCTAssertFalse(ids(plan).contains("sendTo"))
    }

    func testNewFileOrderPersistsAndControlsEnabledMenuOrder() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManOrderTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = SharedConfigStore(directoryURL: dir)

        var config = AppConfig.defaults()
        let originalIDs = config.newFileItems.map(\.id)
        XCTAssertFalse(config.moveNewFileItem(id: "missing", by: 1))
        XCTAssertFalse(config.moveNewFileItem(id: originalIDs[0], by: -1))
        XCTAssertFalse(config.moveNewFileItem(id: originalIDs.last!, by: 1))
        XCTAssertEqual(config.newFileItems.map(\.id), originalIDs)

        XCTAssertTrue(config.moveNewFileItem(id: "builtin.word", by: -3))
        XCTAssertEqual(config.newFileItems.first?.id, "builtin.word")
        let texIndex = config.newFileItems.firstIndex { $0.id == "builtin.txt" }!
        config.newFileItems[texIndex].enabled = false
        try store.saveConfig(config)

        let loaded = store.loadConfig()
        XCTAssertEqual(loaded.newFileItems.map(\.id), config.newFileItems.map(\.id))
        let plan = MenuPlanBuilder.build(config: loaded, context: containerContext,
                                         environment: MenuEnvironment())
        let visibleIDs = childIDs(plan, "newFile")
        XCTAssertEqual(Array(visibleIDs.prefix(2)),
                       ["newFile.builtin.word", "newFile.builtin.rtf"])
        XCTAssertFalse(visibleIDs.contains("newFile.builtin.txt"))

        var down = AppConfig.defaults()
        XCTAssertTrue(down.moveNewFileItem(id: "builtin.txt", by: 1))
        XCTAssertEqual(Array(down.newFileItems.map(\.id).prefix(2)),
                       ["builtin.rtf", "builtin.txt"])
    }

    func testNewFileChildFiltering() {
        var config = AppConfig.defaults()
        config.newFileItems[0].enabled = false
        var container = MenuPlanBuilder.build(config: config, context: containerContext,
                                               environment: MenuEnvironment())
        XCTAssertEqual(childIDs(container, "newFile").count, 11)
        XCTAssertFalse(childIDs(container, "newFile").contains("newFile.builtin.txt"))

        for index in config.newFileItems.indices { config.newFileItems[index].enabled = false }
        container = MenuPlanBuilder.build(config: config, context: containerContext,
                                          environment: MenuEnvironment())
        XCTAssertFalse(ids(container).contains("newFile"))
    }

    func testDeferredFolderIconsNeverReachTheMenu() {
        var config = AppConfig.defaults()
        config.iconPresets = [
            IconPreset(id: "i1", name: "红色", enabled: true),
            IconPreset(id: "i2", name: "灰色", enabled: false)
        ]
        setTool(&config, .folderIcons, enabled: true)
        let items = MenuPlanBuilder.build(config: config, context: itemsContext,
                                          environment: MenuEnvironment())
        XCTAssertFalse(ids(items).contains("folderIcons"))
        XCTAssertFalse(ids(items).contains("folderIcon.i1"))
        XCTAssertFalse(ids(items).contains("folderIconReset"))
    }

    func testInstalledAppsControlOpenInSubmenu() {
        let config = AppConfig.defaults()
        let none = MenuPlanBuilder.build(config: config, context: itemsContext,
                                         environment: MenuEnvironment(installedOpenInAppIDs: []))
        XCTAssertFalse(ids(none).contains("openInPath"))
        let many = MenuPlanBuilder.build(config: config, context: itemsContext,
                                         environment: MenuEnvironment(installedOpenInAppIDs: ["terminal", "vscode"]))
        XCTAssertEqual(childIDs(many, "openInPath"), ["openIn.terminal", "openIn.vscode"])
    }

    func testNoEmptySubmenusAndNoAdjacentSeparatorsInComplexPlan() {
        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        config.iconPresets = [IconPreset(id: "i1", name: "红", enabled: true)]
        let env = MenuEnvironment(cutItemCount: 1, installedOpenInAppIDs: ["terminal", "iterm2", "vscode", "sublime", "emacs"])
        for ctx in [itemsContext, containerContext] {
            let plan = MenuPlanBuilder.build(config: config, context: ctx, environment: env)
            assertNoAdjacentSeparators(plan)
            for node in plan {
                if case .submenu(_, _, let children) = node {
                    XCTAssertFalse(children.isEmpty, "empty submenu \(node.id ?? "")")
                    assertNoAdjacentSeparators(children)
                }
            }
        }
    }

    func testMenuSettingsCoverEveryVisibleTopLevelFunction() {
        let kinds = ToolKind.configurableMenuItems
        XCTAssertEqual(kinds.count, 13)
        XCTAssertEqual(Set(kinds.map(\.rawValue)).count, kinds.count)
        XCTAssertFalse(kinds.contains(.folderIcons))

        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        let env = MenuEnvironment(cutItemCount: 2, installedOpenInAppIDs: ["terminal"])
        let visible = Set(ids(MenuPlanBuilder.build(config: config, context: itemsContext, environment: env))
            + ids(MenuPlanBuilder.build(config: config, context: containerContext, environment: env)))
        XCTAssertEqual(visible, Set(kinds.map(\.rawValue)))
    }

    func testEachToggleRemovesOnlyItsOwnMenuItems() {
        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        config.iconPresets = [IconPreset(id: "i1", name: "红", enabled: true)]
        let env = MenuEnvironment(cutItemCount: 1, installedOpenInAppIDs: ["terminal"])
        let baseItems = ids(MenuPlanBuilder.build(config: config, context: itemsContext, environment: env))
        let baseContainer = ids(MenuPlanBuilder.build(config: config, context: containerContext, environment: env))

        let cases: [(ToolKind, [String], [String])] = [
            (.newFile, [], ["newFile"]),
            (.paste, [], ["paste"]),
            (.sendTo, ["sendTo"], []),
            (.copyTo, ["copyTo"], []),
            (.favorites, ["favorites"], ["favorites"]),
            (.copyPath, ["copyPath"], ["copyPath"]),
            (.cut, ["cut"], ["paste"]),
            (.hideSelected, ["hideSelected"], []),
            (.showSelected, ["showSelected"], []),
            (.hideAll, [], ["hideAll"]),
            (.showAll, [], ["showAll"]),
            (.delete, ["delete"], []),
            (.folderIcons, ["folderIcons"], []),
            (.openInPath, ["openInPath"], ["openInPath"])
        ]
        for (kind, removedItems, removedContainer) in cases {
            var changed = config
            setTool(&changed, kind, enabled: false)
            let items = ids(MenuPlanBuilder.build(config: changed, context: itemsContext, environment: env))
            let container = ids(MenuPlanBuilder.build(config: changed, context: containerContext, environment: env))
            let expectedItems = baseItems.filter { !removedItems.contains($0) }
            let expectedContainer = baseContainer.filter { !removedContainer.contains($0) }
            XCTAssertEqual(items, expectedItems, "selected menu after disabling \(kind.rawValue)")
            XCTAssertEqual(container, expectedContainer, "container menu after disabling \(kind.rawValue)")
            assertNoAdjacentSeparators(MenuPlanBuilder.build(config: changed, context: itemsContext, environment: env))
            assertNoAdjacentSeparators(MenuPlanBuilder.build(config: changed, context: containerContext, environment: env))
        }
    }

    func testTitleOverridesApplyToRenamableMenuTools() {
        var titleConfig = AppConfig.defaults()
        XCTAssertFalse(titleConfig.setToolTitleOverride(.copyPath, ""))
        XCTAssertFalse(titleConfig.setToolTitleOverride(.copyPath, "   "))
        XCTAssertTrue(titleConfig.setToolTitleOverride(.copyPath, "  我的路径  "))
        XCTAssertEqual(titleConfig.toolPreference(.copyPath)?.titleOverride, "我的路径")
        XCTAssertFalse(titleConfig.setToolTitleOverride(.copyPath, "我的路径"))
        XCTAssertFalse(titleConfig.setToolTitleOverride(.copyPath, "  我的路径\n"))
        XCTAssertTrue(titleConfig.setToolTitleOverride(.copyPath, ""))
        XCTAssertNil(titleConfig.toolPreference(.copyPath)?.titleOverride)
        titleConfig.tools.removeAll { $0.id == ToolKind.copyPath.rawValue }
        XCTAssertFalse(titleConfig.setToolTitleOverride(.copyPath, "不存在"))

        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        config.iconPresets = [IconPreset(id: "i1", name: "红", enabled: true)]
        for index in config.tools.indices {
            config.tools[index].titleOverride = "自定义-\(config.tools[index].id)"
        }
        let env = MenuEnvironment(cutItemCount: 1, installedOpenInAppIDs: ["terminal"])
        let items = MenuPlanBuilder.build(config: config, context: itemsContext, environment: env)
        let container = MenuPlanBuilder.build(config: config, context: containerContext, environment: env)

        func title(_ id: String, in nodes: [MenuNode]) -> String? {
            for node in nodes {
                switch node {
                case .action(let actionID, let value), .submenu(let actionID, let value, _):
                    if actionID == id { return value }
                case .separator:
                    break
                }
            }
            return nil
        }
        // 文件夹图标已暂缓：其开关和标题都不再出现在菜单与设置页。
        for kind in ToolKind.configurableMenuItems where kind.allowsCustomTitle {
            let expected = "自定义-\(kind.rawValue)"
            switch kind {
            case .newFile:
                XCTAssertEqual(title("newFile", in: container), expected)
            case .hideAll, .showAll:
                XCTAssertEqual(title(kind.rawValue, in: container), expected)
            case .delete:
                XCTAssertEqual(title("delete", in: items), expected + "…")
            default:
                XCTAssertEqual(title(kind.rawValue, in: items), expected)
                if kind == .copyPath || kind == .favorites || kind == .openInPath {
                    XCTAssertEqual(title(kind.rawValue, in: container), expected)
                }
            }
        }
        XCTAssertFalse(ToolKind.paste.allowsCustomTitle)
        XCTAssertEqual(title("paste", in: container), L10n.format(.pasteOne, "1"))
    }
}
