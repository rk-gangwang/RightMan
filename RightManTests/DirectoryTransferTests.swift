import XCTest
import RightManKit

final class DirectoryTransferTests: XCTestCase {
    private var root: URL!
    private var sourceDirectory: URL!
    private var targetDirectory: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RightManTransferTests-\(UUID().uuidString)", isDirectory: true)
        sourceDirectory = root.appendingPathComponent("source", isDirectory: true)
        targetDirectory = root.appendingPathComponent("target", isDirectory: true)
        try FileManager.default.createDirectory(at: sourceDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let root { try? FileManager.default.removeItem(at: root) }
    }

    @discardableResult
    private func makeFile(_ relativePath: String, _ string: String) throws -> URL {
        let url = sourceDirectory.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(string.utf8).write(to: url)
        return url
    }

    @discardableResult
    private func makeDirectory(_ relativePath: String) throws -> URL {
        let url = sourceDirectory.appendingPathComponent(relativePath, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testCopyFilePreservesBytesMetadataAndSource() throws {
        let source = try makeFile("报告.txt", "hello transfer")
        let modified = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: modified, .posixPermissions: 0o640],
            ofItemAtPath: source.path
        )

        let report = DirectoryTransferService.transfer([source], to: targetDirectory, mode: .copy)
        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failedCount, 0)
        let destination = try XCTUnwrap(report.successes.first?.destination)
        XCTAssertEqual(destination.lastPathComponent, "报告.txt")
        XCTAssertEqual(try Data(contentsOf: destination), Data("hello transfer".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))

        let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
        XCTAssertEqual(attributes[.modificationDate] as? Date, modified)
        XCTAssertEqual((attributes[.posixPermissions] as? NSNumber)?.intValue, 0o640)
    }

    func testMoveFileRemovesSourceAndTargetGetsContents() throws {
        let source = try makeFile("notes/note.md", "move me")
        let report = DirectoryTransferService.transfer([source], to: targetDirectory, mode: .move)

        XCTAssertEqual(report.succeededCount, 1)
        XCTAssertEqual(report.failedCount, 0)
        let destination = try XCTUnwrap(report.successes.first?.destination)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try Data(contentsOf: destination), Data("move me".utf8))
    }

    func testCopyAndMovePreserveFolderContents() throws {
        let folder = try makeDirectory("文件夹A")
        let nestedFile = folder.appendingPathComponent("nested/inside.txt")
        try FileManager.default.createDirectory(at: nestedFile.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("nested".utf8).write(to: nestedFile)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("empty"),
                                                withIntermediateDirectories: true)

        let copied = DirectoryTransferService.transfer([folder], to: targetDirectory, mode: .copy)
        XCTAssertEqual(copied.succeededCount, 1)
        let copiedFolder = try XCTUnwrap(copied.successes.first?.destination)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(try Data(contentsOf: copiedFolder.appendingPathComponent("nested/inside.txt")),
                       Data("nested".utf8))
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: copiedFolder.appendingPathComponent("empty").path,
                                                     isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)

        let movedSource = try makeDirectory("文件夹B")
        try Data("moved".utf8).write(to: movedSource.appendingPathComponent("inside.txt"))
        let moved = DirectoryTransferService.transfer([movedSource], to: targetDirectory, mode: .move)
        XCTAssertEqual(moved.succeededCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: movedSource.path))
        XCTAssertEqual(try Data(contentsOf: moved.successes[0].destination.appendingPathComponent("inside.txt")),
                       Data("moved".utf8))
    }

    func testConflictingFilesAndFoldersNeverOverwrite() throws {
        let source = try makeFile("报告.v1.含 空格😀.txt", "new")
        let existing = targetDirectory.appendingPathComponent("报告.v1.含 空格😀.txt")
        try Data("old".utf8).write(to: existing)

        let first = DirectoryTransferService.transfer([source], to: targetDirectory, mode: .copy)
        XCTAssertEqual(first.succeededCount, 1)
        XCTAssertEqual(first.successes.first?.destination.lastPathComponent,
                       "报告.v1.含 空格😀 2.txt")
        XCTAssertEqual(try Data(contentsOf: existing), Data("old".utf8))
        XCTAssertEqual(try Data(contentsOf: first.successes[0].destination), Data("new".utf8))

        let second = DirectoryTransferService.transfer([source], to: targetDirectory, mode: .copy)
        XCTAssertEqual(second.successes.first?.destination.lastPathComponent,
                       "报告.v1.含 空格😀 3.txt")

        let folder = try makeDirectory("资料.v1")
        try Data("new folder".utf8).write(to: folder.appendingPathComponent("new.txt"))
        let oldFolder = targetDirectory.appendingPathComponent("资料.v1", isDirectory: true)
        try FileManager.default.createDirectory(at: oldFolder, withIntermediateDirectories: true)
        try Data("old folder".utf8).write(to: oldFolder.appendingPathComponent("old.txt"))

        let folderCopy = DirectoryTransferService.transfer([folder], to: targetDirectory, mode: .copy)
        XCTAssertEqual(folderCopy.succeededCount, 1)
        XCTAssertEqual(folderCopy.successes.first?.destination.lastPathComponent, "资料.v1 2")
        XCTAssertEqual(try Data(contentsOf: oldFolder.appendingPathComponent("old.txt")),
                       Data("old folder".utf8))
        XCTAssertEqual(try Data(contentsOf: folderCopy.successes[0].destination.appendingPathComponent("new.txt")),
                       Data("new folder".utf8))
    }

    func testConflictSearchFillsFirstAvailableNumber() throws {
        let source = try makeFile("same.txt", "new")
        try Data("one".utf8).write(to: targetDirectory.appendingPathComponent("same.txt"))
        try Data("two".utf8).write(to: targetDirectory.appendingPathComponent("same 2.txt"))

        let report = DirectoryTransferService.transfer([source], to: targetDirectory, mode: .copy)
        XCTAssertEqual(report.successes.first?.destination.lastPathComponent, "same 3.txt")
        XCTAssertEqual(try Data(contentsOf: targetDirectory.appendingPathComponent("same.txt")),
                       Data("one".utf8))
        XCTAssertEqual(try Data(contentsOf: targetDirectory.appendingPathComponent("same 2.txt")),
                       Data("two".utf8))
    }

    func testSameDirectoryIsRejectedWithoutChangingAnything() throws {
        let source = targetDirectory.appendingPathComponent("already-here.txt")
        try Data("inside".utf8).write(to: source)
        let before = try FileManager.default.contentsOfDirectory(atPath: targetDirectory.path)
        for mode in [DirectoryTransferMode.copy, .move] {
            let report = DirectoryTransferService.transfer([source], to: targetDirectory, mode: mode)
            XCTAssertEqual(report.succeededCount, 0)
            XCTAssertEqual(report.failures.count, 1)
            XCTAssertEqual(report.failures.first?.error, .sameDirectory)
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: targetDirectory.path), before)
        XCTAssertEqual(try Data(contentsOf: source), Data("inside".utf8))
    }

    func testFolderCannotBeCopiedOrMovedIntoItself() throws {
        let folder = try makeDirectory("outer")
        let nested = folder.appendingPathComponent("nested", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        try Data("inside".utf8).write(to: nested.appendingPathComponent("marker.txt"))
        let before = try FileManager.default.contentsOfDirectory(atPath: nested.path)

        for mode in [DirectoryTransferMode.copy, .move] {
            for target in [nested, folder] {
                let report = DirectoryTransferService.transfer([folder], to: target, mode: mode)
                XCTAssertEqual(report.succeededCount, 0)
                XCTAssertEqual(report.failures.first?.error, .destinationInsideSource)
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.appendingPathComponent("marker.txt").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: nested.path), before)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("outer").path))
    }

    func testInvalidTargetAndPartialFailureAreReportedPerSource() throws {
        let good = try makeFile("good.txt", "good")
        let missing = sourceDirectory.appendingPathComponent("missing.txt")

        let missingTarget = root.appendingPathComponent("does-not-exist", isDirectory: true)
        let invalid = DirectoryTransferService.transfer([good, missing], to: missingTarget, mode: .move)
        XCTAssertEqual(invalid.succeededCount, 0)
        XCTAssertEqual(invalid.failedCount, 2)
        XCTAssertEqual(invalid.failures.map(\.error), [.targetUnavailable, .targetUnavailable])
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path))

        let targetFile = root.appendingPathComponent("target-is-file.txt")
        try Data("not a folder".utf8).write(to: targetFile)
        let notDirectory = DirectoryTransferService.transfer([good], to: targetFile, mode: .copy)
        XCTAssertEqual(notDirectory.failures.first?.error, .targetNotDirectory)

        let partial = DirectoryTransferService.transfer([good, missing], to: targetDirectory, mode: .copy)
        XCTAssertEqual(partial.succeededCount, 1)
        XCTAssertEqual(partial.failedCount, 1)
        XCTAssertEqual(partial.failures.first?.error, .sourceUnavailable)
        XCTAssertTrue(FileManager.default.fileExists(atPath: good.path))
        XCTAssertEqual(try Data(contentsOf: partial.successes[0].destination), Data("good".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: targetDirectory.appendingPathComponent("missing.txt").path))
    }

    func testUnwritableTargetKeepsSourceForCopyAndMove() throws {
        let source = try makeFile("keep-me.txt", "keep")
        let locked = root.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        for mode in [DirectoryTransferMode.copy, .move] {
            let report = DirectoryTransferService.transfer([source], to: locked, mode: mode)
            XCTAssertEqual(report.succeededCount, 0)
            XCTAssertEqual(report.failures.first?.error, .targetNotWritable)
            XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        }
        XCTAssertEqual(try Data(contentsOf: source), Data("keep".utf8))
    }

    func testConcurrentCopiesWithSameNameGetDistinctFiles() throws {
        let source = try makeFile("same.txt", "same payload")
        let iterationCount = 16
        let lock = NSLock()
        var destinations: [URL] = []
        var failures: [String] = []

        DispatchQueue.concurrentPerform(iterations: iterationCount) { _ in
            let report = DirectoryTransferService.transfer([source], to: self.targetDirectory, mode: .copy)
            lock.lock()
            destinations.append(contentsOf: report.successes.map(\.destination))
            failures.append(contentsOf: report.failures.map(\.error.logCode))
            lock.unlock()
        }

        XCTAssertTrue(failures.isEmpty, failures.joined(separator: ","))
        XCTAssertEqual(destinations.count, iterationCount)
        let names = Set(destinations.map(\.lastPathComponent))
        let expected = Set(["same.txt"] + (2...iterationCount).map { "same \($0).txt" })
        XCTAssertEqual(names, expected)
        for destination in destinations {
            XCTAssertEqual(try Data(contentsOf: destination), Data("same payload".utf8))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }
}
