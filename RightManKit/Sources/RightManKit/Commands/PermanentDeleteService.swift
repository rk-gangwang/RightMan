import Darwin
import Foundation

public enum PermanentDeleteError: LocalizedError, Equatable, Sendable {
    case itemUnavailable
    case noPermission
    case busy
    case readOnlyVolume
    case operationFailed(String)

    public var errorDescription: String? {
        switch self {
        case .itemUnavailable:
            return L10n.string(.errItemUnavailable)
        case .noPermission:
            return L10n.string(.errDeleteNoPermission)
        case .busy:
            return L10n.string(.errDeleteBusy)
        case .readOnlyVolume:
            return L10n.string(.errDeleteReadOnlyVolume)
        case .operationFailed(let reason):
            return L10n.format(.errDeleteOperationFailed, reason)
        }
    }

    /// Safe for the action log: never contains a file name or path.
    public var logCode: String {
        switch self {
        case .itemUnavailable: return "itemUnavailable"
        case .noPermission: return "noPermission"
        case .busy: return "busy"
        case .readOnlyVolume: return "readOnlyVolume"
        case .operationFailed: return "operationFailed"
        }
    }
}

public struct PermanentDeleteFailure: Equatable, Sendable {
    public let url: URL
    public let error: PermanentDeleteError

    public init(url: URL, error: PermanentDeleteError) {
        self.url = url
        self.error = error
    }
}

public struct PermanentDeleteReport: Equatable, Sendable {
    public let successes: [URL]
    public let failures: [PermanentDeleteFailure]

    public init(successes: [URL], failures: [PermanentDeleteFailure]) {
        self.successes = successes
        self.failures = failures
    }

    public var succeededCount: Int { successes.count }
    public var failedCount: Int { failures.count }
}

public enum PermanentDeletePrompt {
    public static func message(itemCount: Int) -> String {
        let key: L10nKey = itemCount == 1 ? .deleteConfirmMessageOne : .deleteConfirmMessage
        return L10n.format(key, String(itemCount))
    }

    public static var informativeText: String { L10n.string(.deleteConfirmInformative) }
}

/// The caller must obtain an explicit confirmation before calling `delete`.
/// `FileManager.removeItem` bypasses the Trash and removes folders recursively.
public enum PermanentDeleteService {
    public static func delete(_ urls: [URL]) -> PermanentDeleteReport {
        let fileManager = FileManager.default
        var successes: [URL] = []
        var failures: [PermanentDeleteFailure] = []
        for url in urls {
            do {
                try fileManager.removeItem(at: url)
                successes.append(url)
            } catch {
                failures.append(PermanentDeleteFailure(url: url, error: classify(error)))
            }
        }
        return PermanentDeleteReport(successes: successes, failures: failures)
    }

    private static func classify(_ error: Error) -> PermanentDeleteError {
        let nsError = error as NSError
        let code = nsError.code
        let posix = posixCode(in: nsError) ?? -1

        if (nsError.domain == NSCocoaErrorDomain
                && (code == NSFileNoSuchFileError || code == NSFileReadNoSuchFileError))
            || posix == ENOENT {
            return .itemUnavailable
        }
        if (nsError.domain == NSCocoaErrorDomain
                && (code == NSFileWriteNoPermissionError || code == NSFileReadNoPermissionError))
            || posix == EACCES || posix == EPERM {
            return .noPermission
        }
        if posix == EBUSY {
            return .busy
        }
        if (nsError.domain == NSCocoaErrorDomain && code == NSFileWriteVolumeReadOnlyError)
            || posix == EROFS {
            return .readOnlyVolume
        }
        return .operationFailed(nsError.localizedDescription)
    }

    private static func posixCode(in error: NSError) -> Int? {
        if error.domain == NSPOSIXErrorDomain { return error.code }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError {
            return posixCode(in: underlying)
        }
        return nil
    }
}
