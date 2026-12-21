// The system-tray menu: Dashboard, Settings, the model in use with its live
// status (opens the Models page), and Quit — plus "Try Loading the Model
// Again" while the model in use has failed to load.

import SwiftUI
import AppKit
import PrivoVoiceKit

struct MenuBarContent: View {
    @Environment(AppEnvironment.self) private var env
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            show(.dashboard)
        } label: {
            Label(SidebarItem.dashboard.title, systemImage: SidebarItem.dashboard.systemImage)
        }
        Button {
            show(.settings)
        } label: {
            Label(SidebarItem.settings.title, systemImage: SidebarItem.settings.systemImage)
        }

        Divider()

        // The model in use and its status, behind a dot in the status colour.
        // Image + two Texts is what SwiftUI turns into an NSMenuItem with an
        // image, a title and a subtitle (a second line); a `Label` with two
        // Texts drops the second. The dot is a non-template image, so the
        // menu keeps its colour.
        Button {
            show(.models)
        } label: {
            Image(nsImage: status.tone.dotImage)
            Text(selectedSpec?.displayName ?? "Speech model")
            Text(status.label)
        }
        // Only after the model crashed the engine too often: the way back,
        // without opening the window.
        if modelFailed {
            Button {
                env.dictation.retryModelLoad()
            } label: {
                Label("Try Loading the Model Again", systemImage: "arrow.clockwise")
            }
        }

        Divider()

        Button {
            NSApp.terminate(nil)
        } label: {
            Label("Quit \(AppInfo.name)", systemImage: "power")
        }
        .keyboardShortcut("q")
    }

    private func show(_ page: SidebarItem) {
        ActivationPolicyController.shared.showMainWindow(page, openWindow: openWindow)
    }

    private var selectedSpec: ModelSpec? {
        env.settings.selectedModelID.flatMap(ModelCatalog.spec(id:))
    }

    /// The selected model is the one that failed to load.
    private var modelFailed: Bool {
        guard let failure = env.appState.modelLoadFailure else { return false }
        return failure.modelID == env.settings.selectedModelID
    }

    private var status: TrayStatus {
        TrayStatus.make(.init(
            hasSelection: selectedSpec != nil,
            isInstalled: selectedSpec.map(env.store.isInstalled) ?? false,
            needsUpdate: selectedSpec.map(env.store.needsUpdate) ?? false,
            accessibilityGranted: env.appState.pasteAuthorized,
            shortcutActive: env.appState.hotkeyActive,
            phase: env.appState.phase,
            isModelWarming: env.appState.isModelWarming,
            modelFailed: modelFailed,
            isRecoveringModel: env.appState.isRecoveringModel))
    }
}
