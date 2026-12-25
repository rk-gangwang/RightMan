import Foundation

/// The state of a file "cut" operation. Stored in the App Group container and
/// invalidated when the general pasteboard changes (changeCount mismatch).
public struct CutState: Codable, Equatable, Sendable {
    public var paths: [String]
    public var pasteboardChangeCount: Int
    public var createdAt: Date

    public init(paths: [String], pasteboardChangeCount: Int, createdAt: Date = Date()) {
        self.paths = paths
        self.pasteboardChangeCount = pasteboardChangeCount
        self.createdAt = createdAt
    }
}
