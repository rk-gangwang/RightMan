import Foundation

/// The two interface languages supported by v1.0. The raw value is also the
/// localization folder name inside the shared resource bundle.
public enum InterfaceLanguage: String, CaseIterable, Sendable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    /// Resolved once per process from the app's preferred localizations. A
    /// system language change takes effect when the affected app/extension is
    /// relaunched, which is also when macOS reloads its localization tables.
    public static var current: InterfaceLanguage {
        let preferred = Bundle.module.preferredLocalizations.first
            ?? Locale.preferredLanguages.first
            ?? InterfaceLanguage.simplifiedChinese.rawValue
        if preferred.lowercased().hasPrefix("en") { return .english }
        return .simplifiedChinese
    }
}

/// One lookup path for every target. Keeping all keys in `L10nKey` lets the
/// localization audit iterate every case in both languages and fail a missing
/// entry before shipping.
public enum L10n {
    private static let missingMarker = "__RIGHTMAN_MISSING_LOCALIZATION__"

    public static func string(_ key: L10nKey,
                              language: InterfaceLanguage = .current) -> String {
        lookup(key, language: language) ?? key.rawValue
    }

    public static func format(_ key: L10nKey,
                              language: InterfaceLanguage = .current,
                              _ arguments: CVarArg...) -> String {
        let template = string(key, language: language)
        let locale = Locale(identifier: language == .english ? "en_US" : "zh_CN")
        return String(format: template, locale: locale, arguments: arguments)
    }

    /// Keys that have no translation in a specific language. An absent key
    /// must be a test failure, not a silent fallback to the identifier.
    public static func missingKeys(for language: InterfaceLanguage) -> [L10nKey] {
        L10nKey.allCases.filter { lookup($0, language: language) == nil }
    }

    private static func lookup(_ key: L10nKey,
                               language: InterfaceLanguage) -> String? {
        let localizedBundle = bundle(for: language)
        let value = localizedBundle.localizedString(forKey: key.rawValue,
                                                     value: missingMarker,
                                                     table: "Localizable")
        return value == missingMarker ? nil : value
    }

    private static func bundle(for language: InterfaceLanguage) -> Bundle {
        cachedBundles[language] ?? Bundle.module
    }

    /// Resolving a localized `.lproj` bundle touches the filesystem. Menu
    /// builds call `L10n.string` dozens of times, so resolve each language
    /// once per process instead of doing that on every lookup.
    private static let cachedBundles: [InterfaceLanguage: Bundle] = {
        Dictionary(uniqueKeysWithValues: InterfaceLanguage.allCases.map {
            ($0, locateBundle(for: $0))
        })
    }()

    private static func locateBundle(for language: InterfaceLanguage) -> Bundle {
        let root = Bundle.module
        // Xcode builds resource bundles as macOS bundles (Contents/Resources),
        // while `swift build` leaves the localization folders at the root.
        // Try both layouts so the audit works under either build system.
        var bases: [URL] = []
        if let resourceURL = root.resourceURL { bases.append(resourceURL) }
        bases.append(root.bundleURL)
        for base in bases {
            let localizedPath = base.appendingPathComponent("\(language.rawValue).lproj")
            if let localized = Bundle(path: localizedPath.path) { return localized }
        }
        return root
    }
}
