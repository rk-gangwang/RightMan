import AppKit
import Foundation
import Darwin

public enum NewFileError: LocalizedError, Equatable, Sendable {
    case invalidExtension
    case targetUnavailable
    case notDirectory
    case targetNotWritable
    case creationFailed(Int32)
    case writeFailed(Int32)
    case templateUnavailable
    case templateMissing
    case templateTooLarge
    case noExtension
    case invalidSourceFile
    case templateReadFailed(String)
    case customDeleteNotAllowed

    public var errorDescription: String? {
        switch self {
        case .invalidExtension:
            return L10n.string(.errInvalidExtension)
        case .targetUnavailable:
            return L10n.string(.errTargetUnavailable)
        case .notDirectory:
            return L10n.string(.errNotDirectory)
        case .targetNotWritable:
            return L10n.string(.errTargetNotWritable)
        case .creationFailed(let code):
            return L10n.format(.errCreationFailed, String(code))
        case .writeFailed(let code):
            return L10n.format(.errWriteFailed, String(code))
        case .templateUnavailable:
            return L10n.string(.errTemplateUnavailable)
        case .templateMissing:
            return L10n.string(.errTemplateMissing)
        case .templateTooLarge:
            return L10n.string(.errTemplateTooLarge)
        case .noExtension:
            return L10n.string(.errNoExtension)
        case .invalidSourceFile:
            return L10n.string(.errInvalidSourceFile)
        case .templateReadFailed(let reason):
            return L10n.format(.errTemplateReadFailed, reason)
        case .customDeleteNotAllowed:
            return L10n.string(.errCustomDeleteNotAllowed)
        }
    }
}

public enum NewFileExtension {
    /// Normalize a user-entered suffix. The returned value never carries a
    /// leading dot and cannot contain path separators or extra dots.
    public static func normalized(_ raw: String) throws -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while value.hasPrefix(".") {
            value.removeFirst()
        }
        guard !value.isEmpty else { throw NewFileError.invalidExtension }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_+"))
        guard value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw NewFileError.invalidExtension
        }
        return value
    }
}

public enum NameConflictResolver {
    /// Build one candidate name. `index` starts at 1: 未命名.txt,
    /// 未命名 2.txt, 未命名 3.txt. `baseName` may itself contain dots,
    /// Chinese, spaces and emoji; it is never split again.
    public static func candidateName(baseName: String, fileExtension: String, index: Int) -> String {
        let numbered = index <= 1 ? baseName : "\(baseName) \(index)"
        return fileExtension.isEmpty ? numbered : "\(numbered).\(fileExtension)"
    }

    /// Split the requested file name at its last dot only. This keeps bases
    /// such as `报告.v1.含 空格😀` intact when a later conflict is numbered.
    public static func candidateName(forDesiredName desiredName: String, index: Int) -> String {
        let ns = desiredName as NSString
        let ext = ns.pathExtension
        let base = ext.isEmpty ? desiredName : ns.deletingPathExtension
        return candidateName(baseName: base, fileExtension: ext, index: index)
    }
}

/// Pure file-creation core for N01/N02. It never overwrites: each candidate
/// is claimed with O_CREAT | O_EXCL. If writing fails the claimed file is
/// removed, so a failed create leaves no half-written file behind.
public enum NewFileService {
    public static var defaultFileName: String { L10n.string(.defaultFileName) }

    public static func templateData(for item: NewFileItem, store: SharedConfigStore) throws -> Data {
        if item.isBuiltin {
            guard let base = NewFileTemplateResources.builtinDirectory else {
                throw NewFileError.templateUnavailable
            }
            guard let builtin = AppConfig.defaultNewFileItems.first(where: { $0.id == item.id }) else {
                throw NewFileError.templateMissing
            }
            // An isBuiltin flag plus an arbitrary id must never turn a
            // hand-edited config into a read-any-file primitive.
            let url = base.appendingPathComponent(builtin.id)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw NewFileError.templateMissing
            }
            return try Data(contentsOf: url)
        }
        guard let filename = item.templateFilename,
              let url = NewFileTemplateLibrary.templateURL(named: filename, in: store) else {
            throw NewFileError.templateMissing
        }
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NewFileError.templateMissing
        }
        return try Data(contentsOf: url)
    }

    public static func create(item: NewFileItem, in directory: URL,
                              store: SharedConfigStore) throws -> URL {
        let ext = try NewFileExtension.normalized(item.fileExtension)
        let data = try templateData(for: item, store: store)
        return try create(data: data, baseName: defaultFileName, fileExtension: ext, in: directory)
    }

    /// Creates a complete file at the first free number, using an exclusive
    /// create for each attempt. Existing files are never opened or replaced.
    public static func create(data: Data, baseName: String, fileExtension: String,
                              in directory: URL) throws -> URL {
        let ext = try NewFileExtension.normalized(fileExtension)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) else {
            throw NewFileError.targetUnavailable
        }
        guard isDirectory.boolValue else { throw NewFileError.notDirectory }

        var index = 1
        while index < 100_000 {
            let name = NameConflictResolver.candidateName(baseName: baseName,
                                                           fileExtension: ext, index: index)
            let url = directory.appendingPathComponent(name)
            let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
            if fd < 0 {
                if errno == EEXIST {
                    index += 1
                    continue
                }
                if errno == EACCES || errno == EPERM {
                    throw NewFileError.targetNotWritable
                }
                throw NewFileError.creationFailed(errno)
            }

            var writeFailed = false
            data.withUnsafeBytes { rawBuffer in
                guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
                var offset = 0
                while offset < rawBuffer.count {
                    let written = Darwin.write(fd, base.advanced(by: offset), rawBuffer.count - offset)
                    if written < 0 {
                        if errno == EINTR { continue }
                        writeFailed = true
                        return
                    }
                    offset += written
                }
            }
            if writeFailed {
                let code = errno
                Darwin.close(fd)
                Darwin.unlink(url.path)
                throw NewFileError.writeFailed(code)
            }
            Darwin.close(fd)
            return url
        }
        throw NewFileError.creationFailed(EEXIST)
    }
}

/// Requests Finder to show and select the exact URL returned by a successful
/// new-file operation. Keeping the Finder call injectable makes the selection
/// request testable without disturbing the user's real Finder windows.
public enum NewFileSelectionService {
    @discardableResult
    public static func reveal(
        _ url: URL,
        fileExists: (String) -> Bool = FileManager.default.fileExists(atPath:),
        selectInFinder: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    ) -> Bool {
        guard fileExists(url.path) else { return false }
        selectInFinder([url])
        return true
    }
}

/// Where the 12 shipped blank templates live. Keeping this lookup here lets
/// both the app and the Finder extension find the SwiftPM resource bundle.
public enum NewFileTemplateResources {
    public static var builtinDirectory: URL? {
        Bundle.module.url(forResource: "NewFileTemplates", withExtension: nil)
    }
}
