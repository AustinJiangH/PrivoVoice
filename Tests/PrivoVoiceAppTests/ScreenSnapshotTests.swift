// Offscreen snapshots of the main window, light and dark, with sample data.
//
// Opt-in: runs only when PRIVOVOICE_SNAPSHOT_DIR is set, e.g.
//   PRIVOVOICE_SNAPSHOT_DIR=/tmp/shots swift test --filter ScreenSnapshotTests
// and writes `<scene>-<light|dark>.png` there. Each scene is hosted in an
// offscreen NSWindow and captured with `cacheDisplay` (Core Animation's
// software renderer), so nothing appears on screen and the running app is
// unaffected. Behind-window materials and Liquid Glass don't render faithfully
// this way; opaque surfaces do.

import AppKit
import SwiftUI
import XCTest
@testable import PrivoVoiceApp
import PrivoVoiceKit

@MainActor
final class ScreenSnapshotTests: XCTestCase {

    private struct Scene {
        let name: String
        let size: CGSize
        let make: () throws -> AnyView
    }

    private static let window = CGSize(width: 980, height: 680)

    func testRenderScreens() throws {
        guard let dir = ProcessInfo.processInfo.environment["PRIVOVOICE_SNAPSHOT_DIR"] else {
            throw XCTSkip("Set PRIVOVOICE_SNAPSHOT_DIR to render snapshots.")
        }
        let output = URL(fileURLWithPath: dir, isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        _ = NSApplication.shared

        for scene in scenes {
            for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                try render(scene, appearance: appearance, name: "\(scene.name)-\(mode)", into: output)
            }
        }
    }

    private var scenes: [Scene] {
        let window = Self.window
        func root(_ item: SidebarItem, usage: Bool = true, onboarding: Bool = false) throws -> AnyView {
            let env = try SampleEnvironment.make(for: self, selection: item, withUsage: usage, onboarding: onboarding)
            return AnyView(RootView().environment(env))
        }
        let tall = CGSize(width: window.width, height: 1900)
        return [
            Scene(name: "dashboard", size: window) { try root(.dashboard) },
            Scene(name: "dashboard-full", size: CGSize(width: window.width, height: 1250)) { try root(.dashboard) },
            Scene(name: "dashboard-empty", size: window) { try root(.dashboard, usage: false) },
            Scene(name: "models", size: window) { try root(.models) },
            Scene(name: "models-full", size: tall) { try root(.models) },
            // The model in use near the top, to show its "In use" state.
            Scene(name: "models-in-use", size: window) {
                AnyView(RootView().environment(try SampleEnvironment.make(
                    for: self, selection: .models, selectedModel: "parakeet-tdt-0.6b-v2")))
            },
            // The model in use crashed the engine too often: the red callout
            // with "Try again" on its card, at the top of "Downloaded".
            Scene(name: "models-load-failed", size: window) {
                let env = try SampleEnvironment.make(for: self, selection: .models)
                let spec = ModelCatalog.spec(id: SampleEnvironment.selectedModelID)
                env.appState.previewModelLoadFailure(ModelLoadFailure(
                    modelID: SampleEnvironment.selectedModelID,
                    message: "\(spec?.displayName ?? "The model") failed to load: the speech engine "
                        + "stopped unexpectedly 3 times in a row. Try again, or choose another model."))
                return AnyView(RootView().environment(env))
            },
            Scene(name: "settings", size: window) { try root(.settings) },
            Scene(name: "storage", size: window) { try root(.storage) },
            Scene(name: "storage-full", size: CGSize(width: window.width, height: 1300)) { try root(.storage) },
            Scene(name: "settings-full", size: CGSize(width: window.width, height: 2000)) { try root(.settings) },
            Scene(name: "onboarding-welcome", size: window) { try root(.dashboard, onboarding: true) },
            Scene(name: "onboarding-usecase", size: window) {
                AnyView(OnboardingStepHost {
                    UseCaseStep(selectedID: .constant(UseCaseCatalog.all.first?.id), onSelect: { _ in },
                                onContinue: {}, onSkip: {}, onBack: {})
                })
            },
            Scene(name: "onboarding-model", size: window) {
                AnyView(OnboardingStepHost {
                    ModelStep(spec: ModelCatalog.spec(id: "parakeet-tdt-0.6b-v2"), state: .downloading(fraction: 0.42),
                              onDownload: {}, onContinue: {}, onBack: {})
                })
            },
            Scene(name: "onboarding-formatting", size: window) {
                AnyView(OnboardingStepHost {
                    FormattingStep(enabled: true, phase: .downloading(0.3),
                                   modelName: FormatterCatalog.displayName,
                                   sizeDescription: FormatterCatalog.approxSizeDescription,
                                   onEnable: {}, onContinue: {}, onBack: {})
                })
            },
            Scene(name: "onboarding-tryit", size: window) {
                AnyView(OnboardingStepHost {
                    TryItStep(phase: .listening, lastTranscript: "Hello from PrivoVoice.",
                              pasteAuthorized: false, hotkeyDisplay: "fn", onFinish: {}, onBack: {})
                })
            },
        ]
    }

    private func render(_ scene: Scene, appearance: NSAppearance.Name, name: String, into dir: URL) throws {
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: scene.size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: appearance)

        let host = NSHostingView(rootView: try scene.make())
        host.sizingOptions = []
        window.contentView = host
        window.setContentSize(scene.size)
        host.frame = CGRect(origin: .zero, size: scene.size)

        // Let SwiftUI lay out, run onAppear and settle animations.
        for _ in 0..<8 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            host.layoutSubtreeIfNeeded()
        }

        // Capture the theme frame so the traffic lights are in the shot.
        let target = window.contentView?.superview ?? host
        target.layoutSubtreeIfNeeded()
        let rep = try XCTUnwrap(target.bitmapImageRepForCachingDisplay(in: target.bounds), "no bitmap for \(name)")
        target.cacheDisplay(in: target.bounds, to: rep)
        let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]), "no PNG for \(name)")
        try png.write(to: dir.appending(path: "\(name).png"))
        window.close()
    }
}
