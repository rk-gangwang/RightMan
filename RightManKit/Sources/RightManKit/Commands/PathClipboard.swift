import Foundation

/// Plain-text content for F02. Paths are kept verbatim: in particular, a
/// Finder-supplied path through a symbolic link is not resolved to its target.
public enum PathClipboard {
    public static func text(for urls: [URL]) -> String {
        urls.map(\.path).joined(separator: "\n")
    }

    public static func text(for context: MenuContext) -> String {
        switch context {
        case .items(let urls):
            return text(for: urls)
        case .container(let url):
            return text(for: [url])
        }
    }
}
