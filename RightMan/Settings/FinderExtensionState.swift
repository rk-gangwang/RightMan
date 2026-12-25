import AppKit
import FinderSync
import Foundation
import os
import RightManKit

/// Environment checks shown by the settings window.
///
/// `FIFinderSyncController.isExtensionEnabled` is the documented query, but on
/// macOS 12+ it is known to return false from the containing app even when the
/// extension is enabled. A Finder Sync extension runs as its own process, so
/// the process list is a reliable secondary signal on the local development
/// build. We never invoke the unsandboxed `pluginkit` CLI from the app.
enum FinderExtensionState {
    private static let logger = Logger(subsystem: "com.rightman.app", category: "environment")

    static func enabledState() -> Bool? {
        if FIFinderSyncController.isExtensionEnabled {
            logger.notice("Finder extension enabled via FIFinderSyncController")
            return true
        }
        let processRunning = NSWorkspace.shared.runningApplications.contains {
            $0.bundleIdentifier == RightManConstants.finderBundleID
        }
        logger.notice("FIFinderSyncController false; extension process running=\(processRunning, privacy: .public)")
        return processRunning
    }
}

enum FullDiskAccessStatus: Equatable, Sendable {
    case likelyGranted
    case likelyDenied
    case unknown

    var displayName: String {
        switch self {
        case .likelyGranted: return L10n.string(.likelyGranted)
        case .likelyDenied: return L10n.string(.likelyDenied)
        case .unknown: return L10n.string(.unknown)
        }
    }
}

/// There is no supported Full Disk Access query API. Probe two TCC-protected
/// SQLite databases for their required magic header. A readable header means
/// access was granted; EPERM/EACCES means it was not. Other failures stay
/// "unknown" so the UI never claims a permission state we could not measure.
enum FullDiskAccessProbe {
    private static let logger = Logger(subsystem: "com.rightman.app", category: "environment")
    private static let sqliteHeader = Data("SQLite format 3\0".utf8)

    private static let probes: [(name: String, path: String)] = [
        ("system", "/Library/Application Support/com.apple.TCC/TCC.db"),
        ("user", NSHomeDirectory() + "/Library/Application Support/com.apple.TCC/TCC.db")
    ]

    static func check() -> FullDiskAccessStatus {
        var sawPermissionDenial = false
        for probe in probes {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: probe.path))
                if data.starts(with: sqliteHeader) {
                    logger.notice("Full Disk Access probe \(probe.name, privacy: .public): readable")
                    return .likelyGranted
                }
                logger.error("Full Disk Access probe \(probe.name, privacy: .public): no SQLite header")
            } catch {
                let nsError = error as NSError
                let posixDenied = nsError.domain == NSPOSIXErrorDomain &&
                    (nsError.code == Int(EACCES) || nsError.code == Int(EPERM))
                let cocoaDenied = nsError.domain == NSCocoaErrorDomain &&
                    nsError.code == NSFileReadNoPermissionError
                if posixDenied || cocoaDenied {
                    sawPermissionDenial = true
                    logger.notice("Full Disk Access probe \(probe.name, privacy: .public): permission denied")
                } else {
                    logger.error("Full Disk Access probe \(probe.name, privacy: .public) failed: \(nsError.code)")
                }
            }
        }
        return sawPermissionDenial ? .likelyDenied : .unknown
    }
}
