// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "RightManKit",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "RightManKit", targets: ["RightManKit"])
    ],
    targets: [
        .target(
            name: "RightManKit",
            resources: [
                .copy("Resources/NewFileTemplates"),
                .copy("Resources/SidebarBrandLogo.png"),
                .copy("Resources/WeChatContactQRCode.png"),
                .process("Resources/Localizable.xcstrings")
            ]
        )
    ]
)
