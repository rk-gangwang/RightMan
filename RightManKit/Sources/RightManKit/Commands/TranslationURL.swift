import Foundation

public enum TranslationProvider: String, Sendable {
    case baidu
    case google
}

/// Builds a browser URL for a translation page. RightMan itself never sends a
/// network request: it only hands this URL to the default browser.
public enum TranslationURLBuilder {
    private static let unreserved = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
    )

    public static func url(for text: String,
                           provider: TranslationProvider,
                           interfaceLanguage: InterfaceLanguage = .current) -> URL? {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let encoded = text.addingPercentEncoding(withAllowedCharacters: unreserved)
        else { return nil }

        let target = targetLanguage(for: provider, interfaceLanguage: interfaceLanguage)
        let raw: String
        switch provider {
        case .baidu:
            // The page uses the language pair in the hash fragment. The
            // fragment itself must contain only a fully percent-encoded text.
            raw = "https://fanyi.baidu.com/translate?aldtype=16047#auto/\(target)/\(encoded)"
        case .google:
            raw = "https://translate.google.com/?sl=auto&tl=\(target)&text=\(encoded)&op=translate"
        }
        return URL(string: raw)
    }

    public static func targetLanguage(for provider: TranslationProvider,
                                      interfaceLanguage: InterfaceLanguage) -> String {
        switch (provider, interfaceLanguage) {
        case (.baidu, .simplifiedChinese): return "zh"
        case (.baidu, .english): return "en"
        case (.google, .simplifiedChinese): return "zh-CN"
        case (.google, .english): return "en"
        }
    }
}
