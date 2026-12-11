// swift-tools-version:6.0
import PackageDescription

// Aki is a shared core plus one shell per system (see docs/ARCHITECTURE.md):
//   AkiCore    marks, the local server, sessions: no UI, builds everywhere
//   AkiText    the texts in every language: builds everywhere
//   AkiSidebar the sidebar itself (layout, rings, buttons, cards, menus, its look): what every
//              system shows, worked out once; each shell only draws it: builds everywhere
//   AkiCLI     the `aki` command and the MCP server, on top of the core: builds everywhere
//   Aki        the Mac app (menu bar, sidebar, marking), also the `aki` command on the Mac
//   AkiLinux   the `aki` command on Linux (the desktop shell comes later)
// Each system builds only its own shell, so this manifest picks them by the system it runs on.

var dependencies: [Package.Dependency] = [
    // swift-crypto (Apache-2.0): CryptoKit's API where there's no CryptoKit (Linux).
    .package(url: "https://github.com/apple/swift-crypto", "3.0.0"..<"6.0.0"),
]

var products: [Product] = []

var targets: [Target] = [
    // Zstandard's decoder (BSD-3-Clause, vendored): the Claude app's cache is zstd.
    .target(name: "CZstd"),
    .target(
        name: "AkiCore",
        dependencies: [
            "CZstd",
            .product(name: "Crypto", package: "swift-crypto", condition: .when(platforms: [.linux])),
        ]),
    // Swift 5 mode, like the Mac app it came from (it touches C's `stdout`).
    // Aki's texts and their translations, the same on every system.
    .target(name: "AkiText"),
    .target(name: "AkiSidebar", dependencies: ["AkiCore", "AkiText"]),
    .target(name: "AkiCLI", dependencies: ["AkiCore", "AkiText", "AkiSidebar"], swiftSettings: [.swiftLanguageMode(.v5)]),
    // No XCTest/Testing without full Xcode, so checks run as an executable: `swift run AkiChecks`.
    .executableTarget(name: "AkiChecks", dependencies: ["AkiCore", "AkiCLI", "AkiSidebar"], path: "Tests/AkiChecks"),
]

#if os(macOS)
// Sparkle (MIT): in-app updates from the appcast on the site, signed with Aki's own key.
dependencies.append(.package(url: "https://github.com/sparkle-project/Sparkle", from: "2.10.0"))
products.append(.executable(name: "aki", targets: ["Aki"]))
targets.append(
    .executableTarget(
        name: "Aki", dependencies: ["AkiCore", "AkiCLI", "AkiText", "AkiSidebar", .product(name: "Sparkle", package: "Sparkle")],
        // Swift 5 mode: the views adapted from Codenotch were written for it.
        swiftSettings: [.swiftLanguageMode(.v5)]))
#else
products.append(.executable(name: "aki", targets: ["AkiLinux"]))
targets.append(.executableTarget(name: "AkiLinux", dependencies: ["AkiCore", "AkiCLI"], swiftSettings: [.swiftLanguageMode(.v5)]))
#endif

let package = Package(
    name: "Aki",
    platforms: [.macOS(.v14)],
    products: products,
    dependencies: dependencies,
    targets: targets
)
