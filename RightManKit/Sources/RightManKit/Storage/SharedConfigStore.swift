import Foundation
import os

/// Tells the settings window whether the config it received is the normal
/// file, a recovery copy, or a clean fallback after the file was unreadable.
public enum ConfigLoadOutcome: Equatable, Sendable {
    case loaded(AppConfig)
    case recoveredFromBackup(AppConfig)
    case resetToDefaults(AppConfig)

    public var config: AppConfig {
        switch self {
        case .loaded(let config), .recoveredFromBackup(let config), .resetToDefaults(let config):
            return config
        }
    }

}

/// Reads and writes the App Group JSON files shared by the app and the Finder
/// Sync extension. Every call reads the file, so settings changes are visible
/// to the extension on the next `menu(for:)` without any caching layer.
public struct SharedConfigStore: Sendable {
    public let directoryURL: URL

    public init(directoryURL: URL) {
        self.directoryURL = directoryURL
    }

    public static func defaultStore() -> SharedConfigStore? {
        guard let url = SharedContainer.url else { return nil }
        return SharedConfigStore(directoryURL: url)
    }

    public var configURL: URL { directoryURL.appendingPathComponent("config.json") }
    public var backupURL: URL { directoryURL.appendingPathComponent("config.backup.json") }
    public var cutStateURL: URL { directoryURL.appendingPathComponent("cut.json") }
    public var templatesDirectoryURL: URL { directoryURL.appendingPathComponent("Templates", isDirectory: true) }

    private static let logger = Logger(subsystem: "com.rightman.app", category: "config")

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    public func ensureDirectory() throws {
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    // MARK: Config

    public func loadConfig() -> AppConfig {
        loadConfigOutcome().config
    }

    /// Unlike `loadConfig()`, this keeps the fallback reason so the main app
    /// can show the "configuration was damaged" notice required by M06.
    public func loadConfigOutcome() -> ConfigLoadOutcome {
        let configExists = FileManager.default.fileExists(atPath: configURL.path)
        if configExists,
           let data = try? Data(contentsOf: configURL),
           let config = decodeConfig(data) {
            return .loaded(config)
        }

        if let data = try? Data(contentsOf: backupURL), let config = decodeConfig(data) {
            if configExists {
                Self.logger.error("config.json unreadable; recovered from config.backup.json")
                return .recoveredFromBackup(config)
            }
            Self.logger.error("config.json missing; recovered from config.backup.json")
            return .recoveredFromBackup(config)
        }

        if configExists {
            Self.logger.error("config.json and backup unreadable; reset to defaults")
            return .resetToDefaults(.defaults())
        }
        return .loaded(.defaults())
    }

    private func decodeConfig(_ data: Data) -> AppConfig? {
        guard let config = try? Self.decoder.decode(AppConfig.self, from: data),
              config.schemaVersion == AppConfig.currentSchemaVersion else {
            Self.logger.error("config data decode failed or unsupported schema")
            return nil
        }
        return config.normalized()
    }

    public func saveConfig(_ config: AppConfig) throws {
        let previousData = try? Data(contentsOf: configURL)
        let previous = previousData.flatMap(decodeConfig)
        // Settings fields commit on every keystroke / focus loss in several
        // places. A semantically identical save must not touch the config or
        // rotate the only recovery copy, so make the storage layer idempotent.
        if previous == config.normalized() { return }

        // Keep one generation of the previous valid file as a recovery copy.
        try ensureDirectory()
        let data = try Self.encoder.encode(config)
        if let previousData, previous != nil {
            // Do not report success or replace the current file when the
            // promised recovery copy could not be written.
            try previousData.write(to: backupURL, options: .atomic)
        }
        try data.write(to: configURL, options: .atomic)
    }

    // MARK: Cut state

    public func loadCutState() -> CutState? {
        guard let data = try? Data(contentsOf: cutStateURL) else { return nil }
        return try? Self.decoder.decode(CutState.self, from: data)
    }

    public func saveCutState(_ state: CutState?) throws {
        if let state {
            try ensureDirectory()
            let data = try Self.encoder.encode(state)
            try data.write(to: cutStateURL, options: .atomic)
        } else if FileManager.default.fileExists(atPath: cutStateURL.path) {
            try FileManager.default.removeItem(at: cutStateURL)
        }
    }
}
