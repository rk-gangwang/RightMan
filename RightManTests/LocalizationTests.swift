import XCTest
import Foundation
import AppKit
import RightManKit

final class LocalizationTests: XCTestCase {
    func testEveryKeyHasBothLocalizations() {
        for language in InterfaceLanguage.allCases {
            let missing = L10n.missingKeys(for: language).map(\.rawValue)
            XCTAssertTrue(missing.isEmpty,
                          "Missing \(language.rawValue) localizations: \(missing.joined(separator: ", "))")
        }
    }

    func testLocalizedStringsAreNotIdentifiersOrEmpty() {
        for language in InterfaceLanguage.allCases {
            for key in L10nKey.allCases {
                let value = L10n.string(key, language: language)
                XCTAssertFalse(value.isEmpty, "Empty \(language.rawValue) value for \(key.rawValue)")
                XCTAssertNotEqual(value, key.rawValue,
                                  "Unlocalized \(language.rawValue) value for \(key.rawValue)")
            }
        }
    }

    func testFormatPlaceholdersMatchAndRender() {
        for key in L10nKey.allCases {
            let zh = L10n.string(key, language: .simplifiedChinese)
            let en = L10n.string(key, language: .english)
            let zhCount = zh.components(separatedBy: "%@").count - 1
            let enCount = en.components(separatedBy: "%@").count - 1
            XCTAssertEqual(zhCount, enCount, "Placeholder count differs for \(key.rawValue)")
            guard zhCount > 0 else { continue }
            let arguments: [CVarArg] = Array(repeating: "X", count: zhCount)
            let renderedZh = String(format: zh, locale: nil, arguments: arguments)
            let renderedEn = String(format: en, locale: nil, arguments: arguments)
            XCTAssertFalse(renderedZh.contains("%@"), "Unresolved placeholder in \(key.rawValue)")
            XCTAssertFalse(renderedEn.contains("%@"), "Unresolved placeholder in \(key.rawValue)")
        }
    }

    func testBothInterfaceLanguagesLoadKnownValues() {
        XCTAssertEqual(L10n.string(.appName, language: .simplifiedChinese), "右键侠")
        XCTAssertEqual(L10n.string(.appName, language: .english), "RightMan")
        XCTAssertEqual(L10n.string(.toolSendTo, language: .simplifiedChinese), "移动文件到")
        XCTAssertEqual(L10n.string(.toolSendTo, language: .english), "Move Files To")
        XCTAssertEqual(L10n.string(.sectionSendTo, language: .simplifiedChinese), "移动/复制文件到")
        XCTAssertEqual(L10n.string(.sectionSendTo, language: .english), "Move / Copy Files To")
        XCTAssertEqual(L10n.string(.sectionMenuItems, language: .simplifiedChinese), "菜单项")
        XCTAssertEqual(L10n.string(.toolNewFile, language: .simplifiedChinese), "新建文件")
        XCTAssertEqual(L10n.string(.toolPaste, language: .english), "Paste")
        XCTAssertEqual(L10n.string(.customMenuName, language: .simplifiedChinese), "自定义菜单名称")
        XCTAssertEqual(L10n.string(.sortColumn, language: .simplifiedChinese), "排序")
        XCTAssertEqual(L10n.string(.customDestinationMenuTitle,
                                   language: .simplifiedChinese), "自定义路径…")
        XCTAssertEqual(L10n.string(.customDestinationMenuTitle, language: .english), "Custom Path…")
        XCTAssertTrue(L10n.string(.sendDirsIntro, language: .simplifiedChinese).contains("移动文件到"))
        XCTAssertFalse(L10n.string(.sendDirsIntro, language: .simplifiedChinese).contains("发送文件到"))
        XCTAssertEqual(L10n.string(.defaultFileName, language: .simplifiedChinese), "未命名")
        XCTAssertEqual(L10n.string(.defaultFileName, language: .english), "Untitled")
        XCTAssertEqual(L10n.string(.builtinWPSWriter, language: .english), "WPS Writer")
        XCTAssertEqual(L10n.string(.serviceQRGenerationFailed, language: .english),
                       "Couldn’t generate a QR code. Try again with less text.")
        XCTAssertEqual(L10n.string(.deleteConfirmMessageOne, language: .english),
                       "Permanently delete 1 item? This cannot be undone.")
        XCTAssertEqual(L10n.string(.sendToCount, language: .english), "Destination folders: %@")
        XCTAssertEqual(L10n.string(.toolHideSelected, language: .simplifiedChinese), "隐藏选中文件")
        XCTAssertEqual(L10n.string(.toolShowSelected, language: .simplifiedChinese), "显示选中文件")
        XCTAssertEqual(L10n.string(.toolHideAll, language: .simplifiedChinese), "隐藏全部文件")
        XCTAssertEqual(L10n.string(.toolShowAll, language: .simplifiedChinese), "显示全部文件")
        XCTAssertEqual(L10n.string(.toolHideSelected, language: .english), "Hide Selected Files")
        XCTAssertEqual(L10n.string(.toolShowSelected, language: .english), "Show Selected Files")
        XCTAssertEqual(L10n.string(.toolHideAll, language: .english), "Hide All Files")
        XCTAssertEqual(L10n.string(.toolShowAll, language: .english), "Show All Files")
        XCTAssertEqual(L10n.string(.sidebarBrandName, language: .simplifiedChinese), "右键侠RightMan")
        XCTAssertEqual(L10n.string(.sidebarBrandName, language: .english), "右键侠RightMan")
        XCTAssertEqual(L10n.format(.sidebarVersionLabel, language: .simplifiedChinese, "1.0.9"),
                       "版本号：v1.0.9")
        XCTAssertEqual(L10n.format(.sidebarVersionLabel, language: .english, "1.0.9"),
                       "Version: v1.0.9")
        XCTAssertEqual(L10n.string(.contactTitle, language: .simplifiedChinese), "联系方式")
        XCTAssertEqual(L10n.string(.contactTitle, language: .english), "Contact")
        XCTAssertEqual(L10n.string(.contactWeChatPrompt, language: .simplifiedChinese),
                       "合作交流请扫码加我微信")
        XCTAssertEqual(L10n.string(.contactWeChatPrompt, language: .english),
                       "For collaboration, scan the QR code to add me on WeChat.")
        XCTAssertTrue(InterfaceLanguage.allCases.contains(InterfaceLanguage.current))
    }

    func testBuiltinWPSTitlesFollowLocalizationWithoutChangingCustomNames() {
        let wps = NewFileItem(id: "builtin.wps", title: "WPS 文字",
                              fileExtension: "wps", isBuiltin: true)
        let renamed = NewFileItem(id: "builtin.wps", title: "我的 WPS",
                                  fileExtension: "wps", isBuiltin: true)
        XCTAssertEqual(wps.localizedDisplayTitle, L10n.string(.builtinWPSWriter))
        XCTAssertEqual(renamed.localizedDisplayTitle, "我的 WPS")
        XCTAssertNotEqual(L10n.string(.builtinWPSWriter, language: .simplifiedChinese),
                          L10n.string(.builtinWPSWriter, language: .english))
    }

    // MARK: Built product contract: Info.plist / ServicesMenu / InfoPlist.strings

    private func builtAppURL() -> URL {
        Bundle(for: LocalizationTests.self).bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("RightMan.app", isDirectory: true)
    }

    private func stringsDictionary(_ url: URL) throws -> [String: String] {
        let object = try XCTUnwrap(NSDictionary(contentsOf: url), "Cannot read \(url.path)")
        return Dictionary(uniqueKeysWithValues: object.map { ("\($0.key)", "\($0.value)") })
    }

    func testServicesDeclarationAndLocalizedNamesInBuiltApp() throws {
        let appURL = builtAppURL()
        let plistData = try Data(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        let root = try XCTUnwrap(try PropertyListSerialization.propertyList(from: plistData,
                                                                             format: nil) as? [String: Any])
        let services = try XCTUnwrap(root["NSServices"] as? [[String: Any]])
        XCTAssertEqual(services.count, 3)

        var messages: [String] = []
        var titles: [String] = []
        for service in services {
            let message = try XCTUnwrap(service["NSMessage"] as? String)
            messages.append(message)
            XCTAssertEqual(service["NSPortName"] as? String, "RightMan")
            XCTAssertEqual(service["NSSendTypes"] as? [String], ["public.utf8-plain-text"])
            XCTAssertNotNil(service["NSRequiredContext"],
                            "NSRequiredContext is required for Services menu visibility")
            let item = try XCTUnwrap(service["NSMenuItem"] as? [String: String])
            titles.append(try XCTUnwrap(item["default"]))
        }
        XCTAssertEqual(Set(messages), ["doBaiduTranslate", "doGoogleTranslate", "doMakeQRCode"])
        XCTAssertEqual(Set(titles), ["百度翻译（右键侠）", "谷歌翻译（右键侠）", "转二维码（右键侠）"])

        let resources = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        let zh = try stringsDictionary(resources.appendingPathComponent("zh-Hans.lproj/ServicesMenu.strings"))
        let en = try stringsDictionary(resources.appendingPathComponent("en.lproj/ServicesMenu.strings"))
        for title in titles {
            XCTAssertEqual(zh[title], title, "Chinese service title missing for \(title)")
            XCTAssertNotNil(en[title], "English service title missing for \(title)")
            XCTAssertNotEqual(en[title], title, "English service title was not translated: \(title)")
        }
        XCTAssertEqual(en["百度翻译（右键侠）"], "Baidu Translate (RightMan)")
        XCTAssertEqual(en["谷歌翻译（右键侠）"], "Google Translate (RightMan)")
        XCTAssertEqual(en["转二维码（右键侠）"], "Text to QR Code (RightMan)")

        let appZh = try stringsDictionary(resources.appendingPathComponent("zh-Hans.lproj/InfoPlist.strings"))
        let appEn = try stringsDictionary(resources.appendingPathComponent("en.lproj/InfoPlist.strings"))
        XCTAssertEqual(appZh["CFBundleDisplayName"], "右键侠")
        XCTAssertEqual(appEn["CFBundleDisplayName"], "RightMan")

        let extensionResources = appURL.appendingPathComponent(
            "Contents/PlugIns/RightManFinder.appex/Contents/Resources", isDirectory: true)
        let extensionZh = try stringsDictionary(extensionResources
            .appendingPathComponent("zh-Hans.lproj/InfoPlist.strings"))
        let extensionEn = try stringsDictionary(extensionResources
            .appendingPathComponent("en.lproj/InfoPlist.strings"))
        XCTAssertNotNil(extensionZh["CFBundleDisplayName"])
        XCTAssertNotNil(extensionEn["CFBundleDisplayName"])
        XCTAssertNotEqual(extensionZh["CFBundleDisplayName"], extensionEn["CFBundleDisplayName"])
    }

    func testBuiltAppDeclaresAndShipsCompleteAppIcon() throws {
        let appURL = builtAppURL()
        let plistData = try Data(contentsOf: appURL.appendingPathComponent("Contents/Info.plist"))
        let root = try XCTUnwrap(try PropertyListSerialization.propertyList(from: plistData,
                                                                             format: nil) as? [String: Any])
        XCTAssertEqual(root["CFBundleIconFile"] as? String, "AppIcon")

        let iconURL = appURL.appendingPathComponent("Contents/Resources/AppIcon.icns")
        let icon = try XCTUnwrap(NSImage(contentsOf: iconURL), "AppIcon.icns is missing from the built app")
        let bitmaps = icon.representations.compactMap { $0 as? NSBitmapImageRep }
        let dimensions = Set(bitmaps.map { "\($0.pixelsWide)x\($0.pixelsHigh)" })
        XCTAssertTrue(dimensions.isSuperset(of: ["16x16", "32x32", "64x64", "128x128",
                                                  "256x256", "512x512", "1024x1024"]),
                      "The .icns is missing compact, Retina or 1024px representations: \(dimensions)")

        let largest = try XCTUnwrap(bitmaps.first { $0.pixelsWide == 1024 && $0.pixelsHigh == 1024 })
        XCTAssertTrue(largest.hasAlpha)
        XCTAssertEqual(largest.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01,
                       "The macOS icon’s rounded corners must be transparent")
        XCTAssertEqual(largest.colorAt(x: 512, y: 512)?.alphaComponent ?? 0, 1, accuracy: 0.01)
    }

    func testBuiltAppAndFinderExtensionDeclareTheCurrentVersion() throws {
        let appURL = builtAppURL()
        let extensionURL = appURL.appendingPathComponent(
            "Contents/PlugIns/RightManFinder.appex/Contents/Info.plist")

        for plistURL in [appURL.appendingPathComponent("Contents/Info.plist"), extensionURL] {
            let data = try Data(contentsOf: plistURL)
            let root = try XCTUnwrap(try PropertyListSerialization.propertyList(from: data,
                                                                                 format: nil) as? [String: Any])
            XCTAssertEqual(root["CFBundleShortVersionString"] as? String, "1.0.9")
            XCTAssertEqual(root["CFBundleVersion"] as? String, "9")
        }
    }
}
