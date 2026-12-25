import Foundation

/// Import/delete operations for N05. The caller is responsible for adding the
/// returned item to `AppConfig` and persisting it.
public enum NewFileTemplateLibrary {
    public static let maximumTemplateBytes = 20 * 1024 * 1024

    /// Resolve a template file inside the managed Templates directory.
    /// `"."` and `".."` both pass a `lastPathComponent` check but resolve to
    /// directories; deleting them would remove the shared store itself.
    static func templateURL(named filename: String,
                            in store: SharedConfigStore) -> URL? {
        guard !filename.isEmpty,
              filename != ".",
              filename != "..",
              filename == (filename as NSString).lastPathComponent else { return nil }
        let directory = store.templatesDirectoryURL.standardizedFileURL
        let url = directory.appendingPathComponent(filename).standardizedFileURL
        guard url.deletingLastPathComponent().standardizedFileURL.path == directory.path else {
            return nil
        }
        return url
    }

    public static func importTemplate(from source: URL,
                                      into store: SharedConfigStore) throws -> NewFileItem {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: source.path, isDirectory: &isDirectory),
              !isDirectory.boolValue else {
            throw NewFileError.invalidSourceFile
        }

        let rawExtension = source.pathExtension
        guard !rawExtension.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw NewFileError.noExtension
        }
        let ext = try NewFileExtension.normalized(rawExtension)

        let values = try? source.resourceValues(forKeys: [.fileSizeKey])
        guard let size = values?.fileSize else { throw NewFileError.invalidSourceFile }
        guard size <= maximumTemplateBytes else { throw NewFileError.templateTooLarge }

        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            throw NewFileError.templateReadFailed(error.localizedDescription)
        }
        guard data.count <= maximumTemplateBytes else { throw NewFileError.templateTooLarge }

        let id = "custom.\(UUID().uuidString.lowercased())"
        let filename = "\(id).\(ext)"
        let destination = store.templatesDirectoryURL.appendingPathComponent(filename)
        do {
            try FileManager.default.createDirectory(at: store.templatesDirectoryURL,
                                                    withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
        } catch {
            throw NewFileError.templateReadFailed(error.localizedDescription)
        }

        let rawTitle = source.deletingPathExtension().lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = rawTitle.isEmpty ? L10n.string(.customTemplateFallbackTitle) : rawTitle
        return NewFileItem(id: id, title: title, fileExtension: ext, enabled: true,
                           symbolName: "doc", isBuiltin: false, templateFilename: filename)
    }

    /// Remove the copied template, never the user's original source file.
    public static func removeTemplate(for item: NewFileItem, from store: SharedConfigStore) throws {
        guard !item.isBuiltin else { throw NewFileError.customDeleteNotAllowed }
        guard let filename = item.templateFilename,
              let url = templateURL(named: filename, in: store) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
