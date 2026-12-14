// The macOS menu bar shown while the main window is open (the app is then a
// regular app; see `ActivationPolicyController`). SwiftUI supplies the
// standard Edit and Window menus and Hide / Hide Others / Show All / Quit;
// this adjusts the rest:
//
//   App   About PrivoVoice, Settings… ⌘, (the Settings page)
//   File  Close Window ⌘W only — no "New Window" (there is one main window)
//   View  Dashboard ⌘1, Settings ⌘2, Models ⌘3 — the sidebar's order
//   Help  PrivoVoice Website

import AppKit
import SwiftUI
import PrivoVoiceKit

struct AppCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    static let websiteURL = URL(string: "https://privovoice.com")!

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(AppInfo.displayName)") {
                NSApp.activate(ignoringOtherApps: true)
                NSApp.orderFrontStandardAboutPanel(options: [
                    .applicationName: AppInfo.displayName,
                    .applicationVersion: AppInfo.versionDescription,
                ])
            }
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { show(.settings) }
                .keyboardShortcut(",", modifiers: .command)
        }
        // Replaces "New Window"; SwiftUI drops the File menu if it is empty.
        CommandGroup(replacing: .newItem) {
            Button("Close Window") {
                (NSApp.keyWindow ?? NSApp.mainWindow)?.performClose(nil)
            }
            .keyboardShortcut("w", modifiers: .command)
        }
        CommandGroup(before: .sidebar) {
            ForEach(Array(SidebarItem.allCases.enumerated()), id: \.element) { index, item in
                Button(item.title) { show(item) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        CommandGroup(replacing: .help) {
            Button("\(AppInfo.name) Website") {
                NSWorkspace.shared.open(Self.websiteURL)
            }
        }
    }

    private func show(_ page: SidebarItem) {
        ActivationPolicyController.shared.showMainWindow(page, openWindow: openWindow)
    }
}
