import Foundation

/// The five apps supported by v1.0 F18 ("进入路径").
public struct OpenInApp: Identifiable, Equatable, Sendable {
    public let id: String
    public let bundleIdentifiers: [String]

    public init(id: String, bundleIdentifiers: [String]) {
        self.id = id
        self.bundleIdentifiers = bundleIdentifiers
    }

    public var title: String {
        switch id {
        case "terminal": return L10n.string(.openInTerminal)
        case "iterm2": return "iTerm2"
        case "vscode": return "VS Code"
        case "sublime": return "Sublime Text"
        case "emacs": return "Emacs"
        default: return id
        }
    }
}

public enum OpenInApps {
    public static let supported: [OpenInApp] = [
        OpenInApp(id: "terminal", bundleIdentifiers: ["com.apple.Terminal"]),
        OpenInApp(id: "iterm2", bundleIdentifiers: ["com.googlecode.iterm2"]),
        OpenInApp(id: "vscode", bundleIdentifiers: ["com.microsoft.VSCode"]),
        OpenInApp(id: "sublime",
                  bundleIdentifiers: ["com.sublimetext.4", "com.sublimetext.3"]),
        OpenInApp(id: "emacs", bundleIdentifiers: ["org.gnu.Emacs"])
    ]

    public static func app(id: String) -> OpenInApp? {
        supported.first { $0.id == id }
    }
}
