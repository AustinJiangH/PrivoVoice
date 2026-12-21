// The tray menu: the status mapping for every state, and the real menu that
// SwiftUI builds from `MenuBarContent` (via `NSHostingMenu`, the same
// SwiftUI → NSMenu conversion a menu-style `MenuBarExtra` uses).

import AppKit
import SwiftUI
import XCTest
@testable import PrivoVoiceApp
import PrivoVoiceKit

@MainActor
final class TrayMenuTests: XCTestCase {

    // MARK: Status mapping

    /// Ready baseline: a selected, installed model with Accessibility granted.
    private let ready = TrayStatus.Inputs(
        hasSelection: true, isInstalled: true, needsUpdate: false,
        accessibilityGranted: true, shortcutActive: true,
        phase: .idle, isModelWarming: false)

    private func status(_ change: (inout TrayStatus.Inputs) -> Void) -> TrayStatus {
        var inputs = ready
        change(&inputs)
        return TrayStatus.make(inputs)
    }

    func testReady() {
        XCTAssertEqual(TrayStatus.make(ready), TrayStatus(label: "Ready", tone: .ready))
    }

    func testNoModelSelected() {
        XCTAssertEqual(status { $0.hasSelection = false; $0.isInstalled = false },
                       TrayStatus(label: "No model selected", tone: .neutral))
        // Nothing selected outranks the permission problem.
        XCTAssertEqual(status { $0.hasSelection = false; $0.accessibilityGranted = false }.tone, .neutral)
    }

    func testNotInstalled() {
        XCTAssertEqual(status { $0.isInstalled = false },
                       TrayStatus(label: "Not installed", tone: .attention))
    }

    func testNeedsUpdate() {
        XCTAssertEqual(status { $0.isInstalled = false; $0.needsUpdate = true },
                       TrayStatus(label: "Needs an update", tone: .attention))
    }

    func testAccessibilityMissing() {
        XCTAssertEqual(status { $0.accessibilityGranted = false; $0.shortcutActive = false },
                       TrayStatus(label: "Shortcut off — needs Accessibility", tone: .attention))
    }

    func testShortcutPaused() {
        XCTAssertEqual(status { $0.shortcutActive = false },
                       TrayStatus(label: "Shortcut paused", tone: .working))
    }

    func testListening() {
        XCTAssertEqual(status { $0.phase = .listening },
                       TrayStatus(label: "Listening…", tone: .recording))
        // Speaking while the model loads is still listening.
        XCTAssertEqual(status { $0.phase = .listening; $0.isModelWarming = true }.label, "Listening…")
    }

    func testWarmingUp() {
        XCTAssertEqual(status { $0.phase = .transcribing; $0.isModelWarming = true },
                       TrayStatus(label: "Warming up…", tone: .working))
    }

    /// Idle while the model is prepared again (Storage → Clear model cache).
    func testWarmingUpWhileIdleAfterCacheClear() {
        XCTAssertEqual(status { $0.isModelWarming = true },
                       TrayStatus(label: "Warming up…", tone: .working))
    }

    func testTranscribing() {
        XCTAssertEqual(status { $0.phase = .transcribing },
                       TrayStatus(label: "Transcribing…", tone: .working))
    }

    func testPolishing() {
        XCTAssertEqual(status { $0.phase = .polishing },
                       TrayStatus(label: "Polishing…", tone: .working))
    }

    func testModelFailedToLoadIsRedAndOutranksTheRest() {
        XCTAssertEqual(status { $0.modelFailed = true },
                       TrayStatus(label: "Model failed to load", tone: .attention))
        XCTAssertEqual(status { $0.modelFailed = true; $0.shortcutActive = false }.label,
                       "Model failed to load")
        XCTAssertEqual(status { $0.modelFailed = true; $0.isRecoveringModel = true }.tone, .attention)
        // A press in flight still shows its phase, never a stale warming label.
        XCTAssertEqual(status { $0.modelFailed = true; $0.phase = .transcribing }.label, "Transcribing…")
    }

    func testReloadingAfterACrash() {
        XCTAssertEqual(status { $0.isRecoveringModel = true },
                       TrayStatus(label: "Reloading model…", tone: .working))
    }

    /// The tray uses the window's status palette, as `DictationPhase.statusColor` does.
    func testTonesUseTheStatusPalette() {
        XCTAssertEqual(TrayStatus.Tone.neutral.token.light, Palette.iconIdle.light)
        XCTAssertEqual(TrayStatus.Tone.ready.token.light, Palette.success.light)
        XCTAssertEqual(TrayStatus.Tone.recording.token.light, Palette.success.light)
        XCTAssertEqual(TrayStatus.Tone.attention.token.light, Palette.danger.light)
        XCTAssertEqual(TrayStatus.Tone.working.token.light, Palette.warning.light)
        XCTAssertEqual(TrayStatus.Tone.working.token.dark, Palette.warning.dark)
    }

    /// The dot is a coloured, non-template image (a menu would draw a
    /// template image in the text colour).
    func testDotIsColouredAndNotTemplate() throws {
        for (tone, expected) in [(TrayStatus.Tone.ready, Palette.success.light),
                                 (.attention, Palette.danger.light),
                                 (.working, Palette.warning.light),
                                 (.neutral, Palette.iconIdle.light)] {
            let image = tone.dotImage
            XCTAssertFalse(image.isTemplate)
            let pixel = try centrePixel(of: image, appearance: NSAppearance(named: .aqua)!)
            XCTAssertEqual(pixel.red, expected.red, accuracy: 0.02, "\(tone)")
            XCTAssertEqual(pixel.green, expected.green, accuracy: 0.02, "\(tone)")
            XCTAssertEqual(pixel.blue, expected.blue, accuracy: 0.02, "\(tone)")
        }
        let dark = try centrePixel(of: TrayStatus.Tone.attention.dotImage,
                                   appearance: NSAppearance(named: .darkAqua)!)
        XCTAssertEqual(dark.green, Palette.danger.dark.green, accuracy: 0.02)
        XCTAssertEqual(dark.red, Palette.danger.dark.red, accuracy: 0.02)
    }

    private func centrePixel(of image: NSImage, appearance: NSAppearance) throws -> RGB {
        let size = 20
        var bytes = [UInt8](repeating: 0, count: size * size * 4)
        try bytes.withUnsafeMutableBytes { buffer in
            let cg = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: size, height: size, bitsPerComponent: 8,
                bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: false)
            appearance.performAsCurrentDrawingAppearance {
                image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        let i = (size / 2 * size + size / 2) * 4
        return RGB(red: Double(bytes[i]) / 255, green: Double(bytes[i + 1]) / 255,
                   blue: Double(bytes[i + 2]) / 255)
    }

    // MARK: The menu SwiftUI builds

    func testMenuHasExactlyTheFourItems() throws {
        let env = try SampleEnvironment.make(for: self, selection: .dashboard, withUsage: false)
        env.appState.setPasteAuthorized(true)
        let menu = NSHostingMenu(rootView: MenuBarContent().environment(env))
        menu.update()
        let items = menu.items

        let titles = items.map { $0.isSeparatorItem ? "---" : $0.title }
        let spec = try XCTUnwrap(ModelCatalog.spec(id: SampleEnvironment.selectedModelID))
        XCTAssertEqual(titles, ["Dashboard", "Settings", "---", spec.displayName, "---", "Quit PrivoVoice"])
        XCTAssertEqual(items[3].subtitle, "Ready")
        XCTAssertTrue(items[3].isEnabled)
        let dot = try XCTUnwrap(items[3].image)
        XCTAssertFalse(dot.isTemplate, "the status dot must keep its colour")
        XCTAssertNotNil(items[0].image)
        XCTAssertNotNil(items[1].image)
        XCTAssertNotNil(items[5].image)
        XCTAssertEqual(items[5].keyEquivalent, "q")
        XCTAssertEqual(items[5].keyEquivalentModifierMask, .command)
    }

    /// After the model failed to load: a red "Model failed to load" row and a
    /// "Try again" item under it.
    func testMenuOffersTryAgainWhenTheModelFailed() throws {
        let env = try SampleEnvironment.make(for: self, selection: .dashboard, withUsage: false)
        env.appState.setPasteAuthorized(true)
        env.appState.previewModelLoadFailure(ModelLoadFailure(
            modelID: SampleEnvironment.selectedModelID, message: "It crashed."))
        let menu = NSHostingMenu(rootView: MenuBarContent().environment(env))
        menu.update()
        let titles = menu.items.map { $0.isSeparatorItem ? "---" : $0.title }
        let spec = try XCTUnwrap(ModelCatalog.spec(id: SampleEnvironment.selectedModelID))
        XCTAssertEqual(titles, ["Dashboard", "Settings", "---", spec.displayName,
                                "Try Loading the Model Again", "---", "Quit PrivoVoice"])
        XCTAssertEqual(menu.items[3].subtitle, "Model failed to load")
    }
}
