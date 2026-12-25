import AppKit
import Vision
import XCTest
import RightManKit

final class MenuIconTests: XCTestCase {
    private let itemsContext = MenuContext.items(urls: [URL(fileURLWithPath: "/tmp/a")])
    private let containerContext = MenuContext.container(url: URL(fileURLWithPath: "/tmp"))

    private func icon(_ id: String, config: AppConfig = .defaults()) -> MenuIcon? {
        MenuIconResolver.icon(forActionID: id, config: config)
    }

    func testTopLevelIconsMatchTheApprovedProposal() {
        XCTAssertEqual(icon("sendTo"), .symbol("arrow.up.doc.on.clipboard"))
        XCTAssertEqual(icon("copyTo"), .symbol("doc.on.doc"))
        XCTAssertEqual(icon("favorites"), .symbol("star"))
        XCTAssertEqual(icon("copyPath"), .symbol("link"))
        XCTAssertEqual(icon("cut"), .symbol("scissors"))
        XCTAssertEqual(icon("hideSelected"), .symbol("eye.slash"))
        XCTAssertEqual(icon("showSelected"), .symbol("eye"))
        XCTAssertEqual(icon("hideAll"), .symbol("eye.slash.circle"))
        XCTAssertEqual(icon("showAll"), .symbol("eye.circle"))
        XCTAssertEqual(icon("openInPath"), .symbol("arrow.up.forward.app"))
        XCTAssertEqual(icon("delete"), .symbol("trash.slash"))
        XCTAssertEqual(icon("newFile"), .symbol("doc.badge.plus"))
        XCTAssertEqual(icon("paste"), .symbol("doc.on.clipboard"))
    }

    func testDirectorySubmenusUseAFolderForEveryChild() {
        XCTAssertEqual(icon("sendTo.destination-id"), .symbol("folder"))
        XCTAssertEqual(icon("copyTo.destination-id"), .symbol("folder"))
        XCTAssertEqual(icon("favorites.favorite-id"), .symbol("folder"))
    }

    func testCustomDestinationActionsUseFolderWithPlus() {
        XCTAssertEqual(icon(TransferMenuActions.sendToCustomDestination),
                       .symbol("folder.badge.plus"))
        XCTAssertEqual(icon(TransferMenuActions.copyToCustomDestination),
                       .symbol("folder.badge.plus"))
    }

    func testOpenInChildrenUseTheInstalledAppIconKeyedByAppID() {
        for app in OpenInApps.supported {
            XCTAssertEqual(icon("openIn.\(app.id)"), .application(app.id))
        }
        XCTAssertNil(icon("openIn.not-an-app"))
    }

    func testNewFileIconsFollowTheExtensionNotTheDisplayName() {
        var config = AppConfig.defaults()
        XCTAssertEqual(icon("newFile.builtin.pages", config: config), .fileType("pages"))
        XCTAssertEqual(icon("newFile.builtin.word", config: config), .fileType("docx"))

        // Renaming and changing the suffix must change/rekey the icon inputs
        // exactly as the settings page would change the created file.
        config.newFileItems[0].title = "Custom display name"
        config.newFileItems[0].fileExtension = "dat"
        XCTAssertEqual(icon("newFile.builtin.txt", config: config), .fileType("dat"))

        let custom = NewFileItem(id: "custom.id", title: "我的模板",
                                 fileExtension: "md", isBuiltin: false)
        config.newFileItems.append(custom)
        XCTAssertEqual(icon("newFile.custom.id", config: config), .fileType("md"))
        XCTAssertNil(icon("newFile.missing", config: config))
    }

    func testEveryVisibleMenuNodeHasAnIcon() {
        var config = AppConfig.defaults()
        config.sendDestinations = [SendDestination(id: "d1", title: "下载", path: "/tmp/d")]
        config.favoriteDirectories = [FavoriteDirectory(id: "f1", title: "项目", path: "/tmp/p")]
        config.newFileItems.append(NewFileItem(id: "custom.c1", title: "自定义模板",
                                               fileExtension: "pdex", isBuiltin: false))
        let environment = MenuEnvironment(
            cutItemCount: 2,
            installedOpenInAppIDs: ["terminal", "vscode"])

        for context in [itemsContext, containerContext] {
            let plan = MenuPlanBuilder.build(config: config, context: context,
                                             environment: environment)
            var visited = 0
            var missing: [String] = []
            for node in plan {
                switch node {
                case .action(let id, _):
                    visited += 1
                    if icon(id, config: config) == nil { missing.append(id) }
                case .submenu(let id, _, let children):
                    visited += 1
                    if icon(id, config: config) == nil { missing.append(id) }
                    for case .action(let childID, _) in children {
                        visited += 1
                        if icon(childID, config: config) == nil { missing.append(childID) }
                    }
                case .separator:
                    break
                }
            }
            XCTAssertGreaterThan(visited, 0)
            XCTAssertEqual(missing, [], "Missing icon mapping: \(missing)")
        }
    }

    func testAllMappedSymbolsAndSystemIconsProduceUniformMenuImages() {
        var identifiers = ["sendTo", "copyTo", "favorites", "copyPath", "cut",
                           "hideSelected", "showSelected", "hideAll", "showAll",
                           "openInPath", "delete", "newFile", "paste", "sendTo.d1",
                           "favorites.f1", "openIn.terminal", "openIn.vscode",
                           TransferMenuActions.sendToCustomDestination,
                           TransferMenuActions.copyToCustomDestination]
        identifiers += AppConfig.defaultNewFileItems.map { "newFile.\($0.id)" }
        var config = AppConfig.defaults()
        config.newFileItems.append(NewFileItem(id: "custom.c1", title: "自定义模板",
                                               fileExtension: "txt", isBuiltin: false))
        identifiers.append("newFile.custom.c1")

        for identifier in identifiers {
            guard let icon = icon(identifier, config: config) else {
                XCTFail("No icon descriptor for \(identifier)")
                continue
            }
            guard let image = MenuIconImageFactory.image(for: icon) else {
                XCTFail("No menu image for \(identifier) / \(icon)")
                continue
            }
            XCTAssertEqual(image.size, NSSize(width: 16, height: 16),
                           "Menu images must share one column size: \(identifier)")
        }
    }

    func testInvalidOrUnknownIdentifiersHaveNoIcon() {
        XCTAssertNil(icon(""))
        XCTAssertNil(icon("unknownAction"))
        XCTAssertNil(icon("newFile.unknown"))
    }

    func testSidebarBrandLogoIsTheApproved38ptTransparentAsset() throws {
        let image = try XCTUnwrap(BrandAssets.sidebarBrandLogo)
        XCTAssertEqual(image.size, NSSize(width: 38, height: 38))
        let rep = try XCTUnwrap(image.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(rep.pixelsWide, 114)
        XCTAssertEqual(rep.pixelsHigh, 114)
        XCTAssertTrue(rep.hasAlpha)
        XCTAssertEqual(rep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01)
        XCTAssertEqual(rep.colorAt(x: 57, y: 57)?.alphaComponent ?? 0, 1, accuracy: 0.01,
                       "The unified sidebar mark is the full ink artwork, not the old transparent cutout")
        var visiblePixels = 0
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide
            where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.05 {
                visiblePixels += 1
            }
        }
        XCTAssertGreaterThan(visiblePixels, 9000, "The sidebar mark must not be an empty transparent square")
    }

    func testWeChatContactQRCodeIsPackagedAndDecodes() throws {
        let image = try XCTUnwrap(BrandAssets.wechatContactQRCode)
        XCTAssertEqual(image.size, NSSize(width: 156, height: 156))
        let rep = try XCTUnwrap(image.representations.first as? NSBitmapImageRep)
        XCTAssertEqual(rep.pixelsWide, 512)
        XCTAssertEqual(rep.pixelsHigh, 512)
        XCTAssertEqual(rep.colorAt(x: 0, y: 0)?.alphaComponent ?? 0, 1, accuracy: 0.01)

        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: try XCTUnwrap(rep.cgImage), options: [:]).perform([request])
        let payloads = (request.results ?? []).compactMap(\.payloadStringValue)
        XCTAssertEqual(payloads.count, 1)
        XCTAssertTrue(payloads.first?.hasPrefix("https://u.wechat.com/") ?? false,
                      "The contact QR must remain a scannable WeChat link")
    }
}
