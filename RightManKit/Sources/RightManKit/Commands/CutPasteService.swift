import Foundation

public enum CutStateInvalidReason: Equatable, Sendable {
    case pasteboardChanged
    case sourceMissing(Int)
    case empty

    public var message: String {
        switch self {
        case .pasteboardChanged:
            return L10n.string(.cutInvalidPasteboardChanged)
        case .sourceMissing(let count):
            return L10n.format(.cutInvalidSourceMissing, String(count))
        case .empty:
            return L10n.string(.cutInvalidEmpty)
        }
    }

    /// Safe for the action log: contains only a reason and a count.
    public var logCode: String {
        switch self {
        case .pasteboardChanged: return "pasteboardChanged"
        case .sourceMissing: return "sourceMissing"
        case .empty: return "empty"
        }
    }
}

public enum CutStateValidation: Equatable, Sendable {
    case noState
    case valid(paths: [String])
    case invalid(CutStateInvalidReason)
}

/// F08's state machine input. A state is valid only while the general
/// pasteboard's changeCount is unchanged and every recorded source still
/// exists. This does not read or replace the pasteboard's contents.
public enum CutStateValidator {
    public static func check(_ state: CutState?,
                             pasteboardChangeCount: Int) -> CutStateValidation {
        guard let state else { return .noState }
        guard state.pasteboardChangeCount == pasteboardChangeCount else {
            return .invalid(.pasteboardChanged)
        }
        guard !state.paths.isEmpty else { return .invalid(.empty) }

        let missingCount = state.paths.filter {
            !FileManager.default.fileExists(atPath: $0)
        }.count
        if missingCount > 0 { return .invalid(.sourceMissing(missingCount)) }
        return .valid(paths: state.paths)
    }
}

public enum CutOperationError: LocalizedError, Equatable, Sendable {
    case noItems
    case sourceMissing(Int)
    case stateSaveFailed(String)

    public var errorDescription: String? {
        switch self {
        case .noItems:
            return L10n.string(.cutErrorNoItems)
        case .sourceMissing(let count):
            return L10n.format(.cutErrorSourceMissing, String(count))
        case .stateSaveFailed(let reason):
            return L10n.format(.cutErrorStateSaveFailed, reason)
        }
    }

    public var logCode: String {
        switch self {
        case .noItems: return "noItems"
        case .sourceMissing: return "sourceMissing"
        case .stateSaveFailed: return "stateSaveFailed"
        }
    }
}

public enum CutPasteResult: Equatable, Sendable {
    case noState
    case invalid(reason: CutStateInvalidReason, stateClearFailed: Bool)
    case moved(report: DirectoryTransferReport, remainingCount: Int,
               stateUpdateFailed: Bool)
}

/// Owns cut-state file transitions. A paste moves each source through the
/// non-overwriting DirectoryTransferService, then keeps only existing failed
/// sources in cut.json so a later paste can retry them.
public enum CutPasteService {
    public static func saveCut(urls: [URL], changeCount: Int,
                               createdAt: Date = Date(),
                               store: SharedConfigStore) -> Result<CutState, CutOperationError> {
        guard !urls.isEmpty else { return .failure(.noItems) }
        let missingCount = urls.filter {
            !FileManager.default.fileExists(atPath: $0.path)
        }.count
        guard missingCount == 0 else {
            return .failure(.sourceMissing(missingCount))
        }

        let state = CutState(paths: urls.map(\.path),
                             pasteboardChangeCount: changeCount,
                             createdAt: createdAt)
        do {
            try store.saveCutState(state)
            return .success(state)
        } catch {
            return .failure(.stateSaveFailed(error.localizedDescription))
        }
    }

    public static func paste(to target: URL, changeCount: Int,
                             store: SharedConfigStore) -> CutPasteResult {
        guard let state = store.loadCutState() else { return .noState }
        switch CutStateValidator.check(state, pasteboardChangeCount: changeCount) {
        case .noState:
            return .noState

        case .invalid(let reason):
            do {
                try store.saveCutState(nil)
                return .invalid(reason: reason, stateClearFailed: false)
            } catch {
                return .invalid(reason: reason, stateClearFailed: true)
            }

        case .valid(let paths):
            let sources = paths.map { URL(fileURLWithPath: $0) }
            let report = DirectoryTransferService.transfer(sources, to: target, mode: .move)
            let failedPaths = Set(report.failures.map {
                $0.source.standardizedFileURL.path
            })
            let remainingPaths = paths.filter { path in
                let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
                return failedPaths.contains(normalized)
                    && FileManager.default.fileExists(atPath: path)
            }
            let nextState = remainingPaths.isEmpty ? nil : CutState(
                paths: remainingPaths,
                pasteboardChangeCount: state.pasteboardChangeCount,
                createdAt: state.createdAt
            )
            do {
                try store.saveCutState(nextState)
                return .moved(report: report,
                              remainingCount: remainingPaths.count,
                              stateUpdateFailed: false)
            } catch {
                return .moved(report: report,
                              remainingCount: remainingPaths.count,
                              stateUpdateFailed: true)
            }
        }
    }
}
