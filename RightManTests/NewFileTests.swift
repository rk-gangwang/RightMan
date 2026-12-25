import XCTest
import RightManKit

final class NewFileServiceTests: XCTestCase {
    private var root: URL!
    private var target: URL!
    private var store: SharedConfigStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManNewFileTests-\(UUID().uuidString)", isDirectory: true)
        target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        store = SharedConfigStore(directoryURL: root.appendingPathComponent("store", isDirectory: true))
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    func testBuiltInTemplatesAreNonemptyAndCreateMatchingFiles() throws {
        for item in AppConfig.defaults().newFileItems {
            let data = try NewFileService.templateData(for: item, store: store)
            XCTAssertFalse(data.isEmpty, "\(item.id) must not be an empty placeholder")

            let url = try NewFileService.create(item: item, in: target, store: store)
            XCTAssertEqual(url.lastPathComponent, "未命名.\(item.fileExtension)")
            XCTAssertEqual(try Data(contentsOf: url), data, "\(item.id) content must match its template")

            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
            XCTAssertEqual(permissions & 0o111, 0, "\(item.id) must not be executable")
        }
        let names = try FileManager.default.contentsOfDirectory(atPath: target.path)
        XCTAssertEqual(names.count, 12)
    }

    func testBuiltInTemplateSignaturesAndResourceCoverage() throws {
        let items = AppConfig.defaults().newFileItems
        XCTAssertEqual(Set(items.map(\.id)).count, 12)
        XCTAssertEqual(items.filter(\.isBuiltin).count, 12)

        let zipIDs: Set<String> = ["builtin.word", "builtin.excel", "builtin.ppt",
                                   "builtin.pages", "builtin.numbers", "builtin.keynote"]
        for item in items {
            let data = try NewFileService.templateData(for: item, store: store)
            if zipIDs.contains(item.id) {
                XCTAssertEqual(Array(data.prefix(2)), [0x50, 0x4B], "\(item.id) should be a ZIP package")
            }
        }
        let rtf = try NewFileService.templateData(for: items[1], store: store)
        XCTAssertTrue(String(decoding: rtf.prefix(5), as: UTF8.self).hasPrefix("{\\rtf"))
        let xml = try NewFileService.templateData(for: items[2], store: store)
        XCTAssertTrue(String(decoding: xml.prefix(5), as: UTF8.self).hasPrefix("<?xml"))
        let psd = try NewFileService.templateData(for: items[10], store: store)
        XCTAssertEqual(Array(psd.prefix(4)), Array("8BPS".utf8))
        let ai = try NewFileService.templateData(for: items[9], store: store)
        XCTAssertEqual(Array(ai.prefix(4)), Array("%PDF".utf8))
        let markdown = try NewFileService.templateData(for: items[11], store: store)
        XCTAssertTrue(String(decoding: markdown, as: UTF8.self).hasPrefix("#"))
        // A presentation with zero slides hangs the system Quick Look
        // generator. The shipped template must contain one real blank slide.
        let ppt = try NewFileService.templateData(for: items[5], store: store)
        XCTAssertNotNil(ppt.range(of: Data("ppt/slides/slide1.xml".utf8)))
    }

    func testConflictNumberingAndGapFillingNeverOverwrite() throws {
        let first = try NewFileService.create(data: Data("first".utf8), baseName: "未命名",
                                               fileExtension: "txt", in: target)
        let second = try NewFileService.create(data: Data("second".utf8), baseName: "未命名",
                                                fileExtension: "txt", in: target)
        let third = try NewFileService.create(data: Data("third".utf8), baseName: "未命名",
                                               fileExtension: "txt", in: target)
        XCTAssertEqual(first.lastPathComponent, "未命名.txt")
        XCTAssertEqual(second.lastPathComponent, "未命名 2.txt")
        XCTAssertEqual(third.lastPathComponent, "未命名 3.txt")
        XCTAssertEqual(try Data(contentsOf: first), Data("first".utf8))
        XCTAssertEqual(try Data(contentsOf: second), Data("second".utf8))
        XCTAssertEqual(try Data(contentsOf: third), Data("third".utf8))

        try FileManager.default.removeItem(at: second)
        let refill = try NewFileService.create(data: Data("refill".utf8), baseName: "未命名",
                                                fileExtension: "txt", in: target)
        XCTAssertEqual(refill.lastPathComponent, "未命名 2.txt")
        XCTAssertEqual(try Data(contentsOf: first), Data("first".utf8))
        XCTAssertEqual(try Data(contentsOf: third), Data("third".utf8))
    }

    func testSelectionRequestsTheExactFileReturnedByTheNewFileOperation() throws {
        let created = try NewFileService.create(data: Data("new".utf8), baseName: "未命名",
                                                 fileExtension: "txt", in: target)
        var selectedURLs: [URL] = []
        let didRequestSelection = NewFileSelectionService.reveal(created) { path in
            FileManager.default.fileExists(atPath: path)
        } selectInFinder: { urls in
            selectedURLs = urls
        }

        XCTAssertTrue(didRequestSelection)
        XCTAssertEqual(selectedURLs, [created])
        XCTAssertEqual(selectedURLs.map(\.lastPathComponent), ["未命名.txt"])
    }

    func testSelectionIsSkippedWhenTheCreatedFileNoLongerExists() {
        var didRequestSelection = false
        let result = NewFileSelectionService.reveal(target.appendingPathComponent("gone.txt"),
                                                     fileExists: { _ in false },
                                                     selectInFinder: { _ in didRequestSelection = true })
        XCTAssertFalse(result)
        XCTAssertFalse(didRequestSelection)
    }

    func testConflictNamesKeepInternalDotsAndUnicode() throws {
        let base = "报告.v1.含 空格😀"
        XCTAssertEqual(NameConflictResolver.candidateName(baseName: base, fileExtension: "txt", index: 1),
                       "\(base).txt")
        XCTAssertEqual(NameConflictResolver.candidateName(baseName: base, fileExtension: "txt", index: 2),
                       "\(base) 2.txt")
        XCTAssertEqual(NameConflictResolver.candidateName(forDesiredName: "a.b.md", index: 2),
                       "a.b 2.md")
        XCTAssertEqual(NameConflictResolver.candidateName(forDesiredName: "README", index: 2),
                       "README 2")
    }

    func testConcurrentCreatesGetDistinctFilesWithIntactContents() throws {
        let iterationCount = 32
        let lock = NSLock()
        var urls: [Int: URL] = [:]
        var failures: [String] = []

        DispatchQueue.concurrentPerform(iterations: iterationCount) { index in
            do {
                let url = try NewFileService.create(data: Data("payload-\(index)".utf8),
                                                     baseName: "并发", fileExtension: "txt", in: self.target)
                lock.lock()
                urls[index] = url
                lock.unlock()
            } catch {
                lock.lock()
                failures.append("\(index): \(error)")
                lock.unlock()
            }
        }

        XCTAssertTrue(failures.isEmpty, failures.joined(separator: ", "))
        XCTAssertEqual(urls.count, iterationCount)
        let names = Set(urls.values.map(\.lastPathComponent))
        XCTAssertEqual(names.count, iterationCount)
        for (index, url) in urls {
            XCTAssertEqual(try Data(contentsOf: url), Data("payload-\(index)".utf8))
        }
        for index in 1...iterationCount {
            let expected = index == 1 ? "并发.txt" : "并发 \(index).txt"
            XCTAssertTrue(names.contains(expected), "missing \(expected)")
        }
    }

    func testInvalidExtensionAndUnavailableTargetsAreRejected() throws {
        for invalid in ["", ".", "   ", "a.b", "a/b", "../escape"] {
            XCTAssertThrowsError(try NewFileExtension.normalized(invalid), "expected rejection: \(invalid)")
        }
        XCTAssertEqual(try NewFileExtension.normalized(" .TXT "), "TXT")
        XCTAssertEqual(try NewFileExtension.normalized(".md"), "md")
        XCTAssertEqual(try NewFileExtension.normalized("x_1-+"), "x_1-+")
        XCTAssertThrowsError(try NewFileService.create(data: Data(), baseName: "未命名",
                                                       fileExtension: "bad/path", in: target)) {
            XCTAssertEqual($0 as? NewFileError, .invalidExtension)
        }

        let missing = root.appendingPathComponent("does-not-exist", isDirectory: true)
        XCTAssertThrowsError(try NewFileService.create(data: Data(), baseName: "未命名",
                                                       fileExtension: "txt", in: missing)) {
            XCTAssertEqual($0 as? NewFileError, .targetUnavailable)
        }
        let regularFile = root.appendingPathComponent("not-a-directory.txt")
        try Data("x".utf8).write(to: regularFile)
        XCTAssertThrowsError(try NewFileService.create(data: Data(), baseName: "未命名",
                                                       fileExtension: "txt", in: regularFile)) {
            XCTAssertEqual($0 as? NewFileError, .notDirectory)
        }
    }

    func testUnwritableDirectoryReportsReadableErrorWithoutFiles() throws {
        let readOnly = root.appendingPathComponent("read-only", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnly.path)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnly.path)
        }

        XCTAssertThrowsError(try NewFileService.create(item: AppConfig.defaults().newFileItems[0],
                                                       in: readOnly, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .targetNotWritable)
            XCTAssertFalse(($0 as? LocalizedError)?.errorDescription?.isEmpty ?? true)
        }
        XCTAssertTrue((try FileManager.default.contentsOfDirectory(atPath: readOnly.path)).isEmpty)
    }

    func testMissingOrInvalidTemplateIsRejected() {
        let missing = target.appendingPathComponent("does-not-exist.txt")
        let custom = NewFileItem(title: "丢失的模板", fileExtension: "txt", templateFilename: "missing.txt")
        XCTAssertThrowsError(try NewFileService.create(item: custom, in: target, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateMissing)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))

        var unknownBuiltin = AppConfig.defaults().newFileItems[0]
        unknownBuiltin.id = "builtin.not-shipped"
        XCTAssertThrowsError(try NewFileService.create(item: unknownBuiltin, in: target, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateMissing)
        }
        let names = try? FileManager.default.contentsOfDirectory(atPath: target.path)
        XCTAssertEqual(names?.isEmpty, true)
    }

    func testTemplateFilenameCannotEscapeTemplatesDirectory() {
        let escaping = NewFileItem(title: "escape", fileExtension: "txt",
                                   templateFilename: "../config.json")
        XCTAssertThrowsError(try NewFileService.create(item: escaping, in: target, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateMissing)
        }
    }

    func testMalformedBuiltinTemplateIDIsRejected() {
        var forged = AppConfig.defaultNewFileItems[0]
        forged.id = "NOTICE.md"
        XCTAssertThrowsError(try NewFileService.templateData(for: forged, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateMissing)
        }

        forged.id = "../NewFileTemplates/builtin.txt"
        XCTAssertThrowsError(try NewFileService.templateData(for: forged, store: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateMissing)
        }
    }
}

final class NewFileTemplateLibraryTests: XCTestCase {
    private var root: URL!
    private var target: URL!
    private var store: SharedConfigStore!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManTemplateTests-\(UUID().uuidString)", isDirectory: true)
        target = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        store = SharedConfigStore(directoryURL: root.appendingPathComponent("store", isDirectory: true))
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    private func makeSource(_ relativePath: String, data: Data) throws -> URL {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    func testImportCopiesBytesPersistsAndCreatesFromCopy() throws {
        let bytes = Data([0x00, 0x01, 0x02, 0x7F, 0x80, 0xFE, 0xFF])
        let source = try makeSource("sources/我的 模板.v1.md", data: bytes)
        let item = try NewFileTemplateLibrary.importTemplate(from: source, into: store)

        XCTAssertTrue(item.id.hasPrefix("custom."))
        XCTAssertEqual(item.title, "我的 模板.v1")
        XCTAssertEqual(item.fileExtension, "md")
        XCTAssertFalse(item.isBuiltin)
        XCTAssertTrue(item.enabled)
        let filename = try XCTUnwrap(item.templateFilename)
        XCTAssertEqual(filename, "\(item.id).md")
        XCTAssertEqual(try Data(contentsOf: store.templatesDirectoryURL.appendingPathComponent(filename)),
                       bytes)
        XCTAssertEqual(try Data(contentsOf: source), bytes, "import must not modify the source")

        var config = AppConfig.defaults()
        config.newFileItems.append(item)
        try store.saveConfig(config)
        let reloaded = SharedConfigStore(directoryURL: store.directoryURL).loadConfig()
        XCTAssertTrue(reloaded.newFileItems.contains(item))
        XCTAssertEqual(reloaded.newFileItems.last?.templateFilename, filename)

        let created = try NewFileService.create(item: item, in: target, store: store)
        XCTAssertEqual(created.lastPathComponent, "未命名.md")
        XCTAssertEqual(try Data(contentsOf: created), bytes)
    }

    func testSameDisplayNameTemplatesHaveDistinctIDsAndDeletingOneKeepsTheOther() throws {
        let sourceA = try makeSource("a/同名.dat", data: Data("A".utf8))
        let sourceB = try makeSource("b/同名.dat", data: Data("B".utf8))
        let itemA = try NewFileTemplateLibrary.importTemplate(from: sourceA, into: store)
        let itemB = try NewFileTemplateLibrary.importTemplate(from: sourceB, into: store)
        XCTAssertEqual(itemA.title, itemB.title)
        XCTAssertNotEqual(itemA.id, itemB.id)

        var config = AppConfig.defaults()
        config.newFileItems.append(contentsOf: [itemA, itemB])
        try store.saveConfig(config)
        config.newFileItems.removeAll { $0.id == itemA.id }
        try store.saveConfig(config)
        try NewFileTemplateLibrary.removeTemplate(for: itemA, from: store)

        XCTAssertFalse(FileManager.default.fileExists(atPath:
            store.templatesDirectoryURL.appendingPathComponent(itemA.templateFilename!).path))
        XCTAssertEqual(try Data(contentsOf: store.templatesDirectoryURL
            .appendingPathComponent(itemB.templateFilename!)), Data("B".utf8))
        XCTAssertFalse(store.loadConfig().newFileItems.contains(itemA))
        XCTAssertTrue(store.loadConfig().newFileItems.contains(itemB))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceA.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: sourceB.path))
    }

    func testRemovingBuiltinIsRejectedAndLeavesResourceIntact() throws {
        let item = AppConfig.defaults().newFileItems[0]
        let original = try Data(contentsOf: NewFileTemplateResources.builtinDirectory!
            .appendingPathComponent(item.id))
        XCTAssertThrowsError(try NewFileTemplateLibrary.removeTemplate(for: item, from: store)) {
            XCTAssertEqual($0 as? NewFileError, .customDeleteNotAllowed)
        }
        XCTAssertEqual(try Data(contentsOf: NewFileTemplateResources.builtinDirectory!
            .appendingPathComponent(item.id)), original)
    }

    func testTemplateDeletionRejectsDotSegmentsAndLeavesStoreIntact() throws {
        let templates = store.templatesDirectoryURL
        try FileManager.default.createDirectory(at: templates, withIntermediateDirectories: true)
        let marker = store.directoryURL.appendingPathComponent("keep.json")
        try Data("keep".utf8).write(to: marker)

        for filename in [".", ".."] {
            let forged = NewFileItem(title: "forged", fileExtension: "txt",
                                     templateFilename: filename)
            XCTAssertThrowsError(try NewFileService.templateData(for: forged, store: store)) {
                XCTAssertEqual($0 as? NewFileError, .templateMissing)
            }
            XCTAssertNoThrow(try NewFileTemplateLibrary.removeTemplate(for: forged, from: store))
            XCTAssertTrue(FileManager.default.fileExists(atPath: templates.path),
                          "Templates directory was deleted for \(filename)")
            XCTAssertEqual(try Data(contentsOf: marker), Data("keep".utf8))
        }
    }

    func testImportRejectsInvalidSourcesWithoutCreatingManagedCopies() throws {
        let missing = root.appendingPathComponent("missing.txt")
        let directory = root.appendingPathComponent("folder.txt", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let noExtension = try makeSource("sources/README", data: Data("readme".utf8))
        let badExtension = try makeSource("sources/bad.t x", data: Data("bad".utf8))

        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: missing, into: store)) {
            XCTAssertEqual($0 as? NewFileError, .invalidSourceFile)
        }
        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: directory, into: store)) {
            XCTAssertEqual($0 as? NewFileError, .invalidSourceFile)
        }
        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: noExtension, into: store)) {
            XCTAssertEqual($0 as? NewFileError, .noExtension)
        }
        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: badExtension, into: store)) {
            // Foundation treats a suffix containing a space as "no suffix"
            // rather than handing it to us. Either rejection is correct.
            let code = $0 as? NewFileError
            XCTAssertTrue(code == .noExtension || code == .invalidExtension)
        }
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: store.templatesDirectoryURL.path)) ?? []
        XCTAssertTrue(copies.isEmpty)
    }

    func testImportRejectsMoreThanTwentyMiB() throws {
        let source = try makeSource("sources/huge.txt", data: Data())
        let handle = try FileHandle(forWritingTo: source)
        try handle.truncate(atOffset: UInt64(NewFileTemplateLibrary.maximumTemplateBytes + 1))
        try handle.close()
        defer { try? FileManager.default.removeItem(at: source) }

        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: source, into: store)) {
            XCTAssertEqual($0 as? NewFileError, .templateTooLarge)
        }
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: store.templatesDirectoryURL.path)) ?? []
        XCTAssertTrue(copies.isEmpty)
    }

    func testImportRejectsUnreadableFile() throws {
        let source = try makeSource("sources/unreadable.txt", data: Data("secret".utf8))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source.path) }

        XCTAssertThrowsError(try NewFileTemplateLibrary.importTemplate(from: source, into: store)) { error in
            guard case .templateReadFailed = error as? NewFileError else {
                return XCTFail("expected templateReadFailed, got \(error)")
            }
        }
        let copies = (try? FileManager.default.contentsOfDirectory(atPath: store.templatesDirectoryURL.path)) ?? []
        XCTAssertTrue(copies.isEmpty)
    }

    func testTemplateFilenameSurvivesConfigRoundTripWithoutLegacyField() throws {
        let legacy = AppConfig.defaults()
        let data = try JSONEncoder().encode(legacy)
        let decoded = try JSONDecoder().decode(AppConfig.self, from: data)
        XCTAssertEqual(decoded, legacy)
        XCTAssertNil(decoded.newFileItems.first?.templateFilename)

        let source = try makeSource("sources/custom.bin", data: Data("bin".utf8))
        let item = try NewFileTemplateLibrary.importTemplate(from: source, into: store)
        var config = AppConfig.defaults()
        config.newFileItems.append(item)
        try store.saveConfig(config)
        XCTAssertEqual(store.loadConfig().newFileItems.last?.templateFilename, item.templateFilename)
    }

    func testEnabledTitleAndExtensionEditsPersistWithoutChangingTemplateBytes() throws {
        var config = AppConfig.defaults()
        config.newFileItems[0].enabled = false
        config.newFileItems[1].title = "我的 RTF"
        config.newFileItems[2].fileExtension = "xmlcopy"
        try store.saveConfig(config)
        let loaded = SharedConfigStore(directoryURL: store.directoryURL).loadConfig()
        XCTAssertFalse(loaded.newFileItems[0].enabled)
        XCTAssertEqual(loaded.newFileItems[1].title, "我的 RTF")
        XCTAssertEqual(loaded.newFileItems[2].fileExtension, "xmlcopy")
        let created = try NewFileService.create(item: loaded.newFileItems[2], in: target, store: store)
        XCTAssertEqual(created.lastPathComponent, "未命名.xmlcopy")
        let original = try Data(contentsOf: NewFileTemplateResources.builtinDirectory!
            .appendingPathComponent("builtin.xml"))
        XCTAssertEqual(try Data(contentsOf: created), original)
    }
}
