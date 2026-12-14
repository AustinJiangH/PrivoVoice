// Regular app while the main window is open, menu-bar accessory otherwise.
//
// An accessory app (LSUIElement) has no Dock icon and no menu bar: with its
// window in front, the top of the screen showed no "PrivoVoice" menu and no
// Edit menu, so ⌘C/⌘V/⌘W/⌘, did nothing. This controller switches the
// activation policy with the main window:
//
//   • opening it (launch, tray, menu, Dock) → `.regular` FIRST, then activate:
//     the menu bar only refreshes when the app is (re)activated after the switch;
//   • closing it → `.accessory`, and focus goes back to the app the user was in
//     before PrivoVoice came forward (the system otherwise picks one).
//
// Only the main window counts: the HUD panels, the About panel and the status
// item's own windows are ignored. A minimised main window still counts, so it
// can be restored from the Dock.

import AppKit
import SwiftUI
import PrivoVoiceKit

@MainActor
final class ActivationPolicyController {
    static let shared = ActivationPolicyController()

    /// The last other app that was frontmost: where focus returns on close.
    private var previousApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// Call from `applicationWillFinishLaunching`: the main window opens at
    /// launch, and starting regular lets SwiftUI build its menus.
    func start() {
        guard observers.isEmpty else { return }
        NSApp.setActivationPolicy(.regular)

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, Self.isMainWindow(window) else { return }
                self?.becomeRegular()
            }
        })
        observers.append(center.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { [weak self] note in
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, Self.isMainWindow(window) else { return }
                // The closing window is still visible now: decide afterwards.
                DispatchQueue.main.async { self?.settle() }
            }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let app, app != NSRunningApplication.current else { return }
                self?.previousApp = app
            }
        })
        // If the window did not come up at launch (e.g. not restored), fall
        // back to a pure menu-bar app.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.settle() }
    }

    /// Bring the main window forward on `page` (tray, menus). The policy
    /// switch comes before activation so the menu bar is rebuilt for us.
    func showMainWindow(_ page: SidebarItem? = nil, openWindow: OpenWindowAction) {
        becomeRegular()
        if let page { AppEnvironment.shared.route.select(page) }
        openWindow(id: WindowID.main)
        NSApp.activate(ignoringOtherApps: true)
        // `openWindow` may create the window on the next turn of the run loop.
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            Self.mainWindows.first?.makeKeyAndOrderFront(nil)
        }
    }

    // MARK: Policy

    private func becomeRegular() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        // The menu bar only switches to our menus on (re)activation. No
        // deactivate/reactivate dance: under cooperative activation a
        // self-deactivated app may not get focus back.
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
    }

    /// Back to accessory when no main window is left (visible or minimised).
    private func settle() {
        guard Self.mainWindows.isEmpty, NSApp.activationPolicy() != .accessory else { return }
        let wasActive = NSApp.isActive
        NSApp.setActivationPolicy(.accessory)
        // Hand focus back to where the user was, not to whatever app the
        // system picks next. Only when we were in front: closing the window
        // from the background must not steal focus from the current app.
        if wasActive, let previousApp, !previousApp.isTerminated {
            previousApp.activate()
        }
    }

    // MARK: Which windows count

    /// Open main windows: on screen, minimised, or hidden with the app (⌘H).
    static var mainWindows: [NSWindow] {
        NSApp.windows.filter {
            isMainWindow($0) && ($0.isVisible || $0.isMiniaturized || NSApp.isHidden)
        }
    }

    /// The SwiftUI main window: its identifier carries the scene id. Panels
    /// (HUD, About) and the status item's windows are never it.
    static func isMainWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel) else { return false }
        return window.identifier?.rawValue.hasPrefix(WindowID.main) == true
    }
}

