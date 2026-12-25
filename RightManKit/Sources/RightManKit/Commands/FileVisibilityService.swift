import Foundation

public enum FileVisibilityAction: Equatable, Sendable {
    case hide
    case show

    public var desiredIsHidden: Bool { self == .hide }
    public var verb: String {
        L10n.string(self == .hide ? .visibilityHideVerb : .visibilityShowVerb)
    }
}

public enum FileVisibilityError: LocalizedError, Equatable, Sendable {
    case itemUnavailable
    case symbolicLinkUnsupported
    case readFailed(String)
    case directoryUnavailable
    case directoryUnreadable(String)
    case writeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .itemUnavailable:
            return L10n.string(.errItemUnavailable)
        case .symbolicLinkUnsupported:
            return L10n.string(.errSymbolicLinkUnsupported)
        case .readFailed(let reason):
            return L10n.format(.errReadFailed, reason)
        case .directoryUnavailable:
            return L10n.string(.errDirectoryUnavailable)
        case .directoryUnreadable(let reason):
            return L10n.format(.errDirectoryUnreadable, reason)
        case .writeFailed(let reason):
            return L10n.format(.errVisibilityWriteFailed, reason)
        }
    }

    /// Safe for the action log: never contains a file name or path.
    public var logCode: String {
        switch self {
        case .itemUnavailable: return "itemUnavailable"
        case .symbolicLinkUnsupported: return "symbolicLinkUnsupported"
        case .readFailed: return "readFailed"
        case .directoryUnavailable: return "directoryUnavailable"
        case .directoryUnreadable: return "directoryUnreadable"
        case .writeFailed: return "writeFailed"
        }
    }
}

public struct FileVisibilityFailure: Equatable, Sendable {
    public let url: URL
    public let error: FileVisibilityError

    public init(url: URL, error: FileVisibilityError) {
        self.url = url
        self.error = error
    }
}

public struct FileVisibilityReport: Equatable, Sendable {
    public let successes: [URL]
    public let failures: [FileVisibilityFailure]

    public init(successes: [URL], failures: [FileVisibilityFailure]) {
        self.successes = successes
        self.failures = failures
    }

    public var succeededCount: Int { successes.count }
    public var failedCount: Int { failures.count }
}

/// Applies Finder's `isHidden` resource value, one item at a time. Symbolic
/// links are rejected instead of following the link and changing its target.
public enum FileVisibilityService {
    public static func set(_ action: FileVisibilityAction,
                           for urls: [URL]) -> FileVisibilityReport {
        var successes: [URL] = []
        var failures: [FileVisibilityFailure] = []
        for url in urls {
            if let error = setOne(url, action: action) {
                failures.append(FileVisibilityFailure(url: url, error: error))
            } else {
                successes.append(url)
            }
        }
        return FileVisibilityReport(successes: successes, failures: failures)
    }

    /// F11 only visits direct children. Passing an empty options set is
    /// intentional: dot-prefixed children must be included, and no child
    /// directory is descended into.
    public static func setDirectChildren(of directory: URL,
                                         action: FileVisibilityAction) -> FileVisibilityReport {
        let fileManager = FileManager.default
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            return FileVisibilityReport(
                successes: [],
                failures: [FileVisibilityFailure(url: directory, error: .directoryUnavailable)]
            )
        }

        do {
            let values = try directory.resourceValues(forKeys: [.isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                return FileVisibilityReport(
                    successes: [],
                    failures: [FileVisibilityFailure(url: directory,
                                                     error: .symbolicLinkUnsupported)]
                )
            }
            let children = try fileManager.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: []
            ).sorted { $0.lastPathComponent < $1.lastPathComponent }
            return set(action, for: children)
        } catch {
            return FileVisibilityReport(
                successes: [],
                failures: [FileVisibilityFailure(
                    url: directory,
                    error: .directoryUnreadable(error.localizedDescription)
                )]
            )
        }
    }

    private static func setOne(_ url: URL,
                               action: FileVisibilityAction) -> FileVisibilityError? {
        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isSymbolicLinkKey])
        } catch {
            if isMissingFileError(error) { return .itemUnavailable }
            return .readFailed(error.localizedDescription)
        }
        if values.isSymbolicLink == true {
            return .symbolicLinkUnsupported
        }

        do {
            var changed = URLResourceValues()
            changed.isHidden = action.desiredIsHidden
            var target = url
            try target.setResourceValues(changed)
            return nil
        } catch {
            if isMissingFileError(error) {
                return .itemUnavailable
            }
            return .writeFailed(error.localizedDescription)
        }
    }

    private static func isMissingFileError(_ error: Error) -> Bool {
        let error = error as NSError
        guard error.domain == NSCocoaErrorDomain else { return false }
        return error.code == NSFileNoSuchFileError || error.code == NSFileReadNoSuchFileError
    }
}
