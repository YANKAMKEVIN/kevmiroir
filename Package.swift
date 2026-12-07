// swift-tools-version:5.9
import PackageDescription

// MiroirCore est du Swift pur (compile et se teste aussi sous Linux, en CI).
// MiroirMac (adb, sockets, VideoToolbox, audio) et l'app SwiftUI n'existent que sur macOS.
var products: [Product] = [.library(name: "MiroirCore", targets: ["MiroirCore"])]
var targets: [Target] = [
    .target(name: "MiroirCore"),
    .testTarget(name: "MiroirCoreTests", dependencies: ["MiroirCore"]),
]

#if os(macOS)
products.append(.executable(name: "KevMiroir", targets: ["KevMiroir"]))
products.append(.executable(name: "KevMiroirSmoke", targets: ["KevMiroirSmoke"]))
targets += [
    .target(name: "MiroirMac", dependencies: ["MiroirCore"],
            resources: [.copy("Resources/kevmiroir-server.jar"), .copy("Resources/SCRCPY-LICENSE.txt")]),
    .executableTarget(name: "KevMiroir", dependencies: ["MiroirCore", "MiroirMac"]),
    // Parcours complet automatisé sur un vrai téléphone ou un émulateur (sans interface).
    .executableTarget(name: "KevMiroirSmoke", dependencies: ["MiroirCore", "MiroirMac"]),
    .testTarget(name: "MiroirMacTests", dependencies: ["MiroirMac", "MiroirCore"]),
]
#endif

let package = Package(
    name: "KevMiroir",
    defaultLocalization: "fr",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
