import Foundation

public enum DirectoryTransferMode: Sendable {
    case move
    case copy
}

public enum DirectoryTransferError: LocalizedError, Equatable, Sendable {
    case sourceUnavailable
    case targetUnavailable
    case targetNotDirectory
    case targetNotWritable
    case sameDirectory
    case destinationInsideSource
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .sourceUnavailable:
            return L10n.string(.errSourceUnavailable)
        case .targetUnavailable:
            return L10n.string(.errTargetUnavailable)
        case .targetNotDirectory:
            return L10n.string(.errNotDirectory)
        case .targetNotWritable:
            return L10n.string(.errTargetNotWritable)
        case .sameDirectory:
            return L10n.string(.errSameDirectory)
        case .destinationInsideSource:
            return L10n.string(.errDestinationInsideSource)
        case .operationFailed(let reason):
            return L10n.format(.errOperationFailed, reason)
        }
    }

    /// Safe for the action log: never contains a file name, path, or NSError text.
    public var logCode: String {
        switch self {
        case .sourceUnavailable: return "sourceUnavailable"
        case .targetUnavailable: return "targetUnavailable"
        case .targetNotDirectory: return "targetNotDirectory"
        case .targetNotWritable: return "targetNotWritable"
        case .sameDirectory: return "sameDirectory"
        case .destinationInsideSource: return "destinationInsideSource"
        case .operationFailed: return "operationFailed"
        }
    }
}

public struct DirectoryTransferSuccess: Equatable, Sendable {
    public let source: URL
    public let destination: URL
}

public struct DirectoryTransferFailure: Equatable, Sendable {
    public let source: URL
    public let error: DirectoryTransferError
}

public struct DirectoryTransferReport: Equatable, Sendable {
    public let successes: [DirectoryTransferSuccess]
    public let failures: [DirectoryTransferFailure]

    public var succeededCount: Int { successes.count }
    public var failedCount: Int { failures.count }
}

/// Moves or copies Finder-selected files and folders into one configured
/// directory. Target-name conflicts are retried with numbered names. Each
/// attempt relies on FileManager's own no-overwrite behavior; there is no
/// check-then-write window.
public enum DirectoryTransferService {
    public static func transfer(_ sources: [URL], to rawTarget: URL,
                                mode: DirectoryTransferMode) -> DirectoryTransferReport {
        let fileManager = FileManager.default
        let target = rawTarget.standardizedFileURL
        var isDirectory: ObjCBool = false

        let targetError: DirectoryTransferError?
        if !fileManager.fileExists(atPath: target.path, isDirectory: &isDirectory) {
            targetError = .targetUnavailable
        } else if !isDirectory.boolValue {
            targetError = .targetNotDirectory
        } else if !fileManager.isWritableFile(atPath: target.path) {
            targetError = .targetNotWritable
        } else {
            targetError = nil
        }
        if let targetError {
            return DirectoryTransferReport(
                successes: [],
                failures: sources.map { DirectoryTransferFailure(source: $0, error: targetError) }
            )
        }

        var successes: [DirectoryTransferSuccess] = []
        var failures: [DirectoryTransferFailure] = []
        for source in sources {
            do {
                let destination = try transferOne(source, to: target, mode: mode)
                successes.append(DirectoryTransferSuccess(source: source, destination: destination))
            } catch let error as DirectoryTransferError {
                failures.append(DirectoryTransferFailure(source: source, error: error))
            } catch {
                failures.append(DirectoryTransferFailure(
                    source: source,
                    error: .operationFailed(error.localizedDescription)
                ))
            }
        }
        return DirectoryTransferReport(successes: successes, failures: failures)
    }

    private static func transferOne(_ source: URL, to target: URL,
                                    mode: DirectoryTransferMode) throws -> URL {
        let fileManager = FileManager.default
        let sourceURL = source.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: sourceURL.path, isDirectory: &isDirectory) else {
            throw DirectoryTransferError.sourceUnavailable
        }
        let sourceIsDirectory = isDirectory.boolValue
        let sourceName = sourceURL.lastPathComponent
        guard !sourceName.isEmpty else { throw DirectoryTransferError.sourceUnavailable }

        let sourcePath = canonicalPath(sourceURL)
        let targetPath = canonicalPath(target)
        if sourceIsDirectory {
            let sourcePrefix = sourcePath.hasSuffix("/") ? sourcePath : sourcePath + "/"
            if targetPath == sourcePath || targetPath.hasPrefix(sourcePrefix) {
                throw DirectoryTransferError.destinationInsideSource
            }
        }
        if canonicalPath(sourceURL.deletingLastPathComponent()) == targetPath {
            throw DirectoryTransferError.sameDirectory
        }

        var index = 1
        while index < 100_000 {
            let name: String
            if sourceIsDirectory {
                // Dot characters in a folder name are part of its name, not a suffix.
                name = NameConflictResolver.candidateName(baseName: sourceName,
                                                          fileExtension: "", index: index)
            } else {
                name = NameConflictResolver.candidateName(forDesiredName: sourceName, index: index)
            }
            let destination = target.appendingPathComponent(name)
            do {
                switch mode {
                case .move:
                    try fileManager.moveItem(at: sourceURL, to: destination)
                case .copy:
                    try fileManager.copyItem(at: sourceURL, to: destination)
                }
                return destination
            } catch {
                if isFileExistsError(error) {
                    index += 1
                    continue
                }
                throw DirectoryTransferError.operationFailed(error.localizedDescription)
            }
        }
        throw DirectoryTransferError.operationFailed(L10n.string(.errNoAvailableName))
    }

    private static func isFileExistsError(_ error: Error) -> Bool {
        let nsError = error as NSError
        return nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileWriteFileExistsError
    }

    /// Resolve symlinked components so a target reached through an alias is
    /// still recognized as being inside the source folder.
    private static func canonicalPath(_ url: URL) -> String {
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath().standardizedFileURL.path
        if resolved.count > 1 && resolved.hasSuffix("/") {
            return String(resolved.dropLast())
        }
        return resolved
    }
}
