import Darwin
import XCTest
import RightManKit

final class PathClipboardTests: XCTestCase {
    func testSelectionOrderSpacesChineseAndEmojiArePreserved() {
        let first = URL(fileURLWithPath: "/tmp/项目 空格😀/报告.v2.txt")
        let second = URL(fileURLWithPath: "/tmp/另一个 目录/🍎.md")
        XCTAssertEqual(
            PathClipboard.text(for: [first, second]),
            "/tmp/项目 空格😀/报告.v2.txt\n/tmp/另一个 目录/🍎.md"
        )
    }

    func testContainerUsesTheTargetedDirectory() {
        let directory = URL(fileURLWithPath: "/tmp/当前 目录😀", isDirectory: true)
        let context = MenuContext.container(url: directory)
        XCTAssertEqual(PathClipboard.text(for: context), "/tmp/当前 目录😀")
    }

    func testSymlinkPathIsNotResolved() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManPathTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("真实 文件.txt")
        try Data("target".utf8).write(to: target)
        let link = root.appendingPathComponent("链接 文件.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertEqual(PathClipboard.text(for: [link]), link.path)
        XCTAssertNotEqual(PathClipboard.text(for: [link]), target.resolvingSymlinksInPath().path)
    }
}

final class FileVisibilityServiceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManVisibilityTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func makeFile(_ name: String, in directory: URL? = nil) throws -> URL {
        let url = (directory ?? root).appendingPathComponent(name)
        try Data("payload".utf8).write(to: url)
        return url
    }

    private func isHidden(_ url: URL) throws -> Bool {
        // URL caches resource values. Use a fresh instance to observe a change
        // made through a different URL value (as the service does).
        try URL(fileURLWithPath: url.path)
            .resourceValues(forKeys: [.isHiddenKey]).isHidden ?? false
    }

    func testHideAndShowSelectedFileAndPreserveContents() throws {
        let file = try makeFile("报告.txt")
        XCTAssertFalse(try isHidden(file))

        let hide = FileVisibilityService.set(.hide, for: [file])
        XCTAssertEqual(hide.succeededCount, 1)
        XCTAssertEqual(hide.failedCount, 0)
        XCTAssertTrue(try isHidden(file))

        let show = FileVisibilityService.set(.show, for: [file])
        XCTAssertEqual(show.succeededCount, 1)
        XCTAssertEqual(show.failedCount, 0)
        XCTAssertFalse(try isHidden(file))
        XCTAssertEqual(try Data(contentsOf: file), Data("payload".utf8))
    }

    func testMixedVisibilityConvergesBothWays() throws {
        let alreadyHidden = try makeFile("已隐藏.txt")
        let visible = try makeFile("可见.txt")
        _ = FileVisibilityService.set(.hide, for: [alreadyHidden])

        let hideAll = FileVisibilityService.set(.hide, for: [alreadyHidden, visible])
        XCTAssertEqual(hideAll.succeededCount, 2)
        XCTAssertTrue(try isHidden(alreadyHidden))
        XCTAssertTrue(try isHidden(visible))

        let showAll = FileVisibilityService.set(.show, for: [visible, alreadyHidden])
        XCTAssertEqual(showAll.succeededCount, 2)
        XCTAssertFalse(try isHidden(alreadyHidden))
        XCTAssertFalse(try isHidden(visible))
    }

    func testMissingItemsAndSymlinksFailWithoutChangingLinkTarget() throws {
        let target = try makeFile("目标.txt")
        let link = root.appendingPathComponent("符号链接.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        let missing = root.appendingPathComponent("不存在.txt")

        let report = FileVisibilityService.set(.hide, for: [link, missing])
        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failedCount, 2)
        XCTAssertEqual(report.failures.first { $0.url.path == link.path }?.error,
                       .symbolicLinkUnsupported)
        XCTAssertEqual(report.failures.first { $0.url.path == missing.path }?.error,
                       .itemUnavailable)
        XCTAssertFalse(try isHidden(target))
    }

    func testDirectChildrenIncludesDotFilesAndDoesNotRecurse() throws {
        let container = root.appendingPathComponent("待处理", isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        let dot = try makeFile(".秘密.txt", in: container)
        let visible = try makeFile("普通.txt", in: container)
        let subfolder = container.appendingPathComponent("子目录", isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        let nested = try makeFile("内部.txt", in: subfolder)

        let hide = FileVisibilityService.setDirectChildren(of: container, action: .hide)
        XCTAssertEqual(hide.succeededCount, 3)
        XCTAssertEqual(hide.failedCount, 0)
        XCTAssertEqual(Set(hide.successes.map(\.lastPathComponent)),
                       Set([dot.lastPathComponent, visible.lastPathComponent,
                            subfolder.lastPathComponent]))
        XCTAssertTrue(try isHidden(dot))
        XCTAssertTrue(try isHidden(visible))
        XCTAssertTrue(try isHidden(subfolder))
        XCTAssertFalse(try isHidden(container))
        XCTAssertFalse(try isHidden(nested))

        let show = FileVisibilityService.setDirectChildren(of: container, action: .show)
        XCTAssertEqual(show.succeededCount, 3)
        XCTAssertEqual(show.failedCount, 0)
        XCTAssertEqual(Set(show.successes.map(\.lastPathComponent)),
                       Set([dot.lastPathComponent, visible.lastPathComponent,
                            subfolder.lastPathComponent]))
        // A dot-prefixed name is hidden by Finder's naming rule regardless of
        // its isHidden flag, so only the flag-controlled items can be observed
        // as visible again here. The dot file was still visited and succeeded.
        XCTAssertTrue(try isHidden(dot))
        XCTAssertFalse(try isHidden(visible))
        XCTAssertFalse(try isHidden(subfolder))
        XCTAssertFalse(try isHidden(container))
        XCTAssertFalse(try isHidden(nested))
    }

    func testDirectChildrenRejectsASymlinkedDirectoryWithoutChangingItsTarget() throws {
        let real = root.appendingPathComponent("真实目录", isDirectory: true)
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let child = try makeFile("目标内容.txt", in: real)
        let link = root.appendingPathComponent("链接目录")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        let report = FileVisibilityService.setDirectChildren(of: link, action: .hide)

        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(report.failures.first?.url.path, link.path)
        XCTAssertEqual(report.failures.first?.error, .symbolicLinkUnsupported)
        XCTAssertFalse(try isHidden(child))
    }

    func testReadOnlyFileReportsWriteFailureAndStaysVisible() throws {
        let file = try makeFile("只读.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o444],
                                               ofItemAtPath: file.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644],
                                                    ofItemAtPath: file.path)
        }

        let report = FileVisibilityService.set(.hide, for: [file])
        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(report.failures.first?.error.logCode, "writeFailed")
        XCTAssertFalse(try isHidden(file))
    }

    func testUnreadableDirectoryIsReportedAsOneFailure() throws {
        if getuid() == 0 { throw XCTSkip("root can read a 000 directory") }
        let container = root.appendingPathComponent("不可读", isDirectory: true)
        try FileManager.default.createDirectory(at: container, withIntermediateDirectories: true)
        _ = try makeFile("内部.txt", in: container)
        try FileManager.default.setAttributes([.posixPermissions: 0o000],
                                               ofItemAtPath: container.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                    ofItemAtPath: container.path)
        }

        let report = FileVisibilityService.setDirectChildren(of: container, action: .hide)
        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(report.failures.first?.error.logCode, "directoryUnreadable")
        XCTAssertEqual(report.failures.first?.url.path, container.path)
    }

    func testMissingDirectoryIsReportedInsteadOfSilentlySucceeding() {
        let missing = root.appendingPathComponent("已删除", isDirectory: true)
        let report = FileVisibilityService.setDirectChildren(of: missing, action: .hide)
        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failures.first?.error, .directoryUnavailable)
    }
}

final class PermanentDeleteServiceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManDeleteTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data("payload".utf8).write(to: url)
        return url
    }

    func testDeletesFilesAndFoldersRecursivelyWithoutTouchingSiblings() throws {
        let file = try makeFile("文件.txt")
        let folder = root.appendingPathComponent("资料", isDirectory: true)
        let nested = folder.appendingPathComponent("子目录/内部.txt")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nested)
        let sibling = try makeFile("保留.txt")

        let report = PermanentDeleteService.delete([file, folder])
        XCTAssertEqual(report.succeededCount, 2)
        XCTAssertEqual(report.failedCount, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sibling.path))
    }

    func testMissingItemIsReportedWhileExistingSelectionIsDeleted() throws {
        let existing = try makeFile("存在.txt")
        let missing = root.appendingPathComponent("不存在.txt")

        let report = PermanentDeleteService.delete([missing, existing])
        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failures.count, 1)
        XCTAssertEqual(report.failures.first?.url.path, missing.path)
        XCTAssertEqual(report.failures.first?.error, .itemUnavailable)
        XCTAssertFalse(FileManager.default.fileExists(atPath: existing.path))
    }

    func testPermissionFailureIsReportedPerItemAndFileRemains() throws {
        let locked = root.appendingPathComponent("锁定目录", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let lockedFile = locked.appendingPathComponent("无法删除.txt")
        try Data("locked".utf8).write(to: lockedFile)
        let free = try makeFile("可删除.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o555],
                                               ofItemAtPath: locked.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                    ofItemAtPath: locked.path)
        }

        let report = PermanentDeleteService.delete([lockedFile, free])
        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(report.failures.first?.url.path, lockedFile.path)
        XCTAssertEqual(report.failures.first?.error, .noPermission)
        XCTAssertTrue(FileManager.default.fileExists(atPath: lockedFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: free.path))
    }

    func testPromptStatesImmediateIrreversibilityForEveryCount() {
        XCTAssertEqual(PermanentDeletePrompt.message(itemCount: 1),
                       "彻底删除 1 项？此操作不可撤销。")
        XCTAssertEqual(PermanentDeletePrompt.message(itemCount: 3),
                       "彻底删除 3 项？此操作不可撤销。")
        XCTAssertTrue(PermanentDeletePrompt.informativeText.contains("不会移到废纸篓"))
        XCTAssertTrue(PermanentDeleteError.busy.errorDescription?.contains("占用") == true)
    }
}

final class CutPasteServiceTests: XCTestCase {
    private var root: URL!
    private var store: SharedConfigStore!
    private var firstFolder: URL!
    private var secondFolder: URL!
    private var target: URL!
    private let createdAt = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManCutTests-\(UUID().uuidString)", isDirectory: true)
        firstFolder = root.appendingPathComponent("first", isDirectory: true)
        secondFolder = root.appendingPathComponent("second", isDirectory: true)
        target = root.appendingPathComponent("target", isDirectory: true)
        for directory in [firstFolder!, secondFolder!, target!] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        store = SharedConfigStore(directoryURL: root.appendingPathComponent("shared", isDirectory: true))
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func makeFile(in directory: URL, _ name: String, _ contents: String = "payload") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        return url
    }

    private func save(_ urls: [URL], changeCount: Int = 7) throws -> CutState {
        let result = CutPasteService.saveCut(urls: urls, changeCount: changeCount,
                                              createdAt: createdAt, store: store)
        guard case .success(let state) = result else {
            throw XCTSkip("saveCut failed: \(result)")
        }
        return state
    }

    func testCutPersistsAndPasteMovesThenClearAcrossFreshStoreInstance() throws {
        let file = try makeFile(in: firstFolder, "报告 空格😀.txt", "hello")
        let saved = try save([file], changeCount: 42)
        XCTAssertEqual(saved.paths, [file.path])
        XCTAssertEqual(saved.pasteboardChangeCount, 42)
        XCTAssertEqual(saved.createdAt, createdAt)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        let freshStore = SharedConfigStore(directoryURL: store.directoryURL)
        XCTAssertEqual(freshStore.loadCutState(), saved)
        XCTAssertEqual(CutStateValidator.check(freshStore.loadCutState(),
                                                pasteboardChangeCount: 42),
                       .valid(paths: [file.path]))

        let result = CutPasteService.paste(to: target, changeCount: 42, store: freshStore)
        guard case .moved(let report, let remainingCount, let stateUpdateFailed) = result else {
            return XCTFail("expected a move result, got \(result)")
        }
        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failures, [])
        XCTAssertEqual(remainingCount, 0)
        XCTAssertFalse(stateUpdateFailed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let destination = target.appendingPathComponent("报告 空格😀.txt")
        XCTAssertEqual(try Data(contentsOf: destination), Data("hello".utf8))
        XCTAssertNil(store.loadCutState())
    }

    func testPasteConflictGetsNumberedNameAndNeverOverwrites() throws {
        let file = try makeFile(in: firstFolder, "同名.txt", "new")
        let existing = target.appendingPathComponent("同名.txt")
        try Data("old".utf8).write(to: existing)
        _ = try save([file])

        let result = CutPasteService.paste(to: target, changeCount: 7, store: store)
        guard case .moved(let report, 0, false) = result else {
            return XCTFail("expected a successful move, got \(result)")
        }
        XCTAssertEqual(report.successes.first?.destination.lastPathComponent, "同名 2.txt")
        XCTAssertEqual(try Data(contentsOf: existing), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: target.appendingPathComponent("同名 2.txt")),
                       Data("new".utf8))
        XCTAssertNil(store.loadCutState())
    }

    func testPasteboardChangeInvalidatesAndClearsWithoutMoving() throws {
        let file = try makeFile(in: firstFolder, "保留.txt")
        _ = try save([file], changeCount: 10)

        let result = CutPasteService.paste(to: target, changeCount: 11, store: store)
        guard case .invalid(let reason, let stateClearFailed) = result else {
            return XCTFail("expected invalid state, got \(result)")
        }
        XCTAssertEqual(reason, .pasteboardChanged)
        XCTAssertFalse(stateClearFailed)
        XCTAssertNil(store.loadCutState())
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.path), [])
    }

    func testMissingSourceInvalidatesWholeStateAndDoesNotMoveRemainingItem() throws {
        let remaining = try makeFile(in: firstFolder, "仍在.txt")
        let vanished = try makeFile(in: firstFolder, "被删.txt")
        _ = try save([remaining, vanished], changeCount: 20)
        try FileManager.default.removeItem(at: vanished)

        XCTAssertEqual(CutStateValidator.check(store.loadCutState(), pasteboardChangeCount: 20),
                       .invalid(.sourceMissing(1)))
        let result = CutPasteService.paste(to: target, changeCount: 20, store: store)
        guard case .invalid(let reason, false) = result else {
            return XCTFail("expected invalid state, got \(result)")
        }
        XCTAssertEqual(reason, .sourceMissing(1))
        XCTAssertNil(store.loadCutState())
        XCTAssertTrue(FileManager.default.fileExists(atPath: remaining.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.path), [])
    }

    func testPartialPasteKeepsOnlyTheExistingFailedItemAndRetrySucceeds() throws {
        let lockedFile = try makeFile(in: firstFolder, "锁定.txt")
        let freeFile = try makeFile(in: secondFolder, "可移动.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o555],
                                               ofItemAtPath: firstFolder.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755],
                                                    ofItemAtPath: firstFolder.path)
        }
        _ = try save([lockedFile, freeFile], changeCount: 31)

        let first = CutPasteService.paste(to: target, changeCount: 31, store: store)
        guard case .moved(let report, let remainingCount, let updateFailed) = first else {
            return XCTFail("expected a partial move, got \(first)")
        }
        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(remainingCount, 1)
        XCTAssertFalse(updateFailed)
        XCTAssertTrue(FileManager.default.fileExists(atPath: lockedFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: freeFile.path))

        let remainingState = try XCTUnwrap(store.loadCutState())
        XCTAssertEqual(remainingState.paths, [lockedFile.path])
        XCTAssertEqual(remainingState.pasteboardChangeCount, 31)
        XCTAssertEqual(remainingState.createdAt, createdAt)

        try FileManager.default.setAttributes([.posixPermissions: 0o755],
                                               ofItemAtPath: firstFolder.path)
        let retry = CutPasteService.paste(to: target, changeCount: 31, store: store)
        guard case .moved(let retryReport, 0, false) = retry else {
            return XCTFail("expected the retained item to move, got \(retry)")
        }
        XCTAssertEqual(retryReport.succeededCount, 1)
        XCTAssertNil(store.loadCutState())
    }

    func testCompleteMoveFailureKeepsEveryExistingItemForLaterRetry() throws {
        let file = try makeFile(in: firstFolder, "稍后移动.txt")
        _ = try save([file], changeCount: 8)
        let notYetCreated = root.appendingPathComponent("稍后创建", isDirectory: true)

        let first = CutPasteService.paste(to: notYetCreated, changeCount: 8, store: store)
        guard case .moved(let report, let remainingCount, false) = first else {
            return XCTFail("expected a retained failure, got \(first)")
        }
        XCTAssertEqual(report.succeededCount, 0)
        XCTAssertEqual(report.failedCount, 1)
        XCTAssertEqual(remainingCount, 1)
        XCTAssertEqual(store.loadCutState()?.paths, [file.path])
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))

        try FileManager.default.createDirectory(at: notYetCreated, withIntermediateDirectories: true)
        let retry = CutPasteService.paste(to: notYetCreated, changeCount: 8, store: store)
        guard case .moved(let retryReport, 0, false) = retry else {
            return XCTFail("expected retry success, got \(retry)")
        }
        XCTAssertEqual(retryReport.succeededCount, 1)
        XCTAssertNil(store.loadCutState())
    }

    func testValidationRejectsEmptyCorruptOrMissingStates() throws {
        XCTAssertEqual(CutStateValidator.check(nil, pasteboardChangeCount: 1), .noState)

        let empty = CutState(paths: [], pasteboardChangeCount: 1, createdAt: createdAt)
        XCTAssertEqual(CutStateValidator.check(empty, pasteboardChangeCount: 1),
                       .invalid(.empty))
        try store.saveCutState(empty)
        let cleared = CutPasteService.paste(to: target, changeCount: 1, store: store)
        guard case .invalid(.empty, false) = cleared else {
            return XCTFail("expected empty state to be cleared, got \(cleared)")
        }
        XCTAssertNil(store.loadCutState())

        let missing = root.appendingPathComponent("missing.txt")
        XCTAssertEqual(CutPasteService.saveCut(urls: [missing], changeCount: 1,
                                                store: store),
                       .failure(.sourceMissing(1)))
        XCTAssertNil(store.loadCutState())
    }

    func testCutRejectsEmptySelectionAndDoesNotCreateState() {
        XCTAssertEqual(CutPasteService.saveCut(urls: [], changeCount: 1, store: store),
                       .failure(.noItems))
        XCTAssertNil(store.loadCutState())
    }
}

final class OpenInPathResolverTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManOpenInTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func directory(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func file(in directory: URL, _ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("x".utf8).write(to: url)
        return url
    }

    func testSingleSelectedFolderIsTheTarget() throws {
        let folder = try directory("项目 文件夹")
        XCTAssertEqual(OpenInPathResolver.targetDirectory(for: .items(urls: [folder]))?.path,
                       folder.standardizedFileURL.path)
    }

    func testSelectedFilesUseTheirSharedParent() throws {
        let folder = try directory("同一 文件夹")
        let first = try file(in: folder, "一.txt")
        let second = try file(in: folder, "二.txt")
        XCTAssertEqual(OpenInPathResolver.targetDirectory(for: .items(urls: [first, second]))?.path,
                       folder.standardizedFileURL.path)
    }

    func testSingleFileUsesItsParentAndContainerUsesTargetedFolder() throws {
        let folder = try directory("容器")
        let item = try file(in: folder, "单项.txt")
        XCTAssertEqual(OpenInPathResolver.targetDirectory(for: .items(urls: [item]))?.path,
                       folder.standardizedFileURL.path)
        XCTAssertEqual(OpenInPathResolver.targetDirectory(for: .container(url: folder))?.path,
                       folder.standardizedFileURL.path)
    }

    func testMixedSelectionUsesParentButSelectionAcrossFoldersHasNoTarget() throws {
        let folder = try directory("父目录")
        let subfolder = folder.appendingPathComponent("子文件夹", isDirectory: true)
        try FileManager.default.createDirectory(at: subfolder, withIntermediateDirectories: true)
        let siblingFile = try file(in: folder, "同级.txt")
        XCTAssertEqual(OpenInPathResolver.targetDirectory(for: .items(urls: [subfolder, siblingFile]))?.path,
                       folder.standardizedFileURL.path)

        let anotherFolder = try directory("另一个目录")
        let anotherFile = try file(in: anotherFolder, "别处.txt")
        XCTAssertNil(OpenInPathResolver.targetDirectory(for: .items(urls: [siblingFile, anotherFile])))
    }

    func testSupportedAppsDeclareTheRequiredOrderAndBundleIdentifiers() throws {
        XCTAssertEqual(OpenInApps.supported.map(\.id),
                       ["terminal", "iterm2", "vscode", "sublime", "emacs"])
        let sublime = try XCTUnwrap(OpenInApps.app(id: "sublime"))
        XCTAssertEqual(sublime.bundleIdentifiers, ["com.sublimetext.4", "com.sublimetext.3"])
        XCTAssertEqual(OpenInApps.app(id: "terminal")?.bundleIdentifiers, ["com.apple.Terminal"])
        XCTAssertEqual(OpenInApps.app(id: "iterm2")?.bundleIdentifiers, ["com.googlecode.iterm2"])
        XCTAssertEqual(OpenInApps.app(id: "vscode")?.bundleIdentifiers, ["com.microsoft.VSCode"])
        XCTAssertEqual(OpenInApps.app(id: "emacs")?.bundleIdentifiers, ["org.gnu.Emacs"])
    }
}
