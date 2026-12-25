import Foundation

/// Identifiers shared by the app, the Finder extension, and the tests.
public enum RightManConstants {
    public static let appBundleID = "com.rightman.app"
    public static let finderBundleID = "com.rightman.app.finder"
    public static let appGroupID = "group.com.rightman.shared"
}

/// The shared data channel between the main app and the Finder Sync extension.
/// Release uses the App Group container; the local ad-hoc Debug build uses a
/// TCC-free shared directory (see the DEBUG branch below).
public enum SharedContainer {
    public static var url: URL? {
#if DEBUG
        // macOS 15+ protects App Group containers with TCC. This local ad-hoc
        // build has no Apple Team/provisioning profile, so macOS cannot
        // authorize its App Group membership and would show an App Data
        // prompt on every config read. Debug uses a shared directory that both
        // processes can access through their file-exception entitlements.
        // Release builds still use the App Group container below.
        return URL(fileURLWithPath: "/Users/Shared/RightManShared", isDirectory: true)
#else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: RightManConstants.appGroupID)
#endif
    }

}
