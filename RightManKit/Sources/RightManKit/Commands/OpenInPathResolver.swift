import Foundation

/// F18's target-folder rules. A single selected folder is itself; otherwise
/// selected items use their shared parent folder. A selection spanning several
/// parent folders has no unambiguous target and returns nil.
public enum OpenInPathResolver {
    public static func targetDirectory(for context: MenuContext) -> URL? {
        switch context {
        case .container(let url):
            return url.standardizedFileURL

        case .items(let urls):
            guard !urls.isEmpty else { return nil }
            if urls.count == 1 {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: urls[0].path, isDirectory: &isDirectory),
                   isDirectory.boolValue {
                    return urls[0].standardizedFileURL
                }
            }
            let parents = Set(urls.map {
                $0.deletingLastPathComponent().standardizedFileURL.path
            })
            guard parents.count == 1, let parent = parents.first else { return nil }
            return URL(fileURLWithPath: parent, isDirectory: true)
        }
    }
}
