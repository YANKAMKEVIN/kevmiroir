import AppKit
import MiroirCore
import MiroirMac
import SwiftUI

@main
struct KevMiroirApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("KevMiroir", id: "home") {
            HomeView()
                .environmentObject(model)
                .frame(minWidth: 880, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1040, height: 700)

        Window("Partie", id: "mirror") {
            MirrorScreen()
                .environmentObject(model)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 640)
        .commands {
            CommandMenu("Partie") {
                Button("Plein écran") { NSApp.keyWindow?.toggleFullScreen(nil) }
                    .keyboardShortcut("f", modifiers: [.command])
                Button(model.controller.mode == .game ? "Passer en mode tactile" : "Passer en mode jeu") { model.controller.toggleGameMode() }
                    .keyboardShortcut("g", modifiers: [.command])
                Button("Éditer les touches") { model.controller.toggleEditor() }
                    .keyboardShortcut("e", modifiers: [.command])
                Divider()
                Button("Retour") { model.controller.press(.back) }
                    .keyboardShortcut(.delete, modifiers: [.command])
                Button("Accueil Android") { model.controller.press(.home) }
                    .keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Applis récentes") { model.controller.press(.appSwitch) }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Button("Pivoter l'écran") { model.controller.rotate() }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                Divider()
                Button("Arrêter la partie") { model.stopSession() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
