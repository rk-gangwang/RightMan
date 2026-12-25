import XCTest
import RightManKit

final class RightManKitTests: XCTestCase {
    func testSharedConstantsAreStable() {
        XCTAssertEqual(RightManConstants.appBundleID, "com.rightman.app")
        XCTAssertEqual(RightManConstants.finderBundleID, "com.rightman.app.finder")
        XCTAssertEqual(RightManConstants.appGroupID, "group.com.rightman.shared")
    }

    func testDebugBuildUsesTCCFreeSharedDirectory() {
        XCTAssertEqual(SharedContainer.url?.path, "/Users/Shared/RightManShared")
    }
}
