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
products.append(.executable(name: "KevPlay", targets: ["KevPlay"]))
products.append(.executable(name: "KevPlaySmoke", targets: ["KevPlaySmoke"]))
targets += [
    .target(name: "MiroirMac", dependencies: ["MiroirCore"],
            resources: [.copy("Resources/kevplay-server.jar"), .copy("Resources/SCRCPY-LICENSE.txt")]),
    .executableTarget(name: "KevPlay", dependencies: ["MiroirCore", "MiroirMac"]),
    // Parcours complet automatisé sur un vrai téléphone ou un émulateur (sans interface).
    .executableTarget(name: "KevPlaySmoke", dependencies: ["MiroirCore", "MiroirMac"]),
    .testTarget(name: "MiroirMacTests", dependencies: ["MiroirMac", "MiroirCore"]),
]
#endif

let package = Package(
    name: "KevPlay",
    defaultLocalization: "fr",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
