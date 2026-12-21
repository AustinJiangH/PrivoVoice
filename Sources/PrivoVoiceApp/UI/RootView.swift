// The main window: a white sidebar (Dashboard / Settings / Models / Storage) beside the
// selected pane, on the page colour.

import AppKit
import SwiftUI
import Observation
import PrivoVoiceKit

/// Sidebar destinations.
enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case dashboard, settings, models, storage
    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "Dashboard"
        case .settings: return "Settings"
        case .models: return "Models"
        case .storage: return "Storage"
        }
    }
    var systemImage: String {
        switch self {
        case .dashboard: return "chart.xyaxis.line"
        case .settings: return "gearshape"
        case .models: return "square.stack.3d.up"
        case .storage: return "internaldrive"
        }
    }
}

/// Sidebar selection, shared so the menu bar can jump straight to a pane.
@MainActor
@Observable
final class Router {
    var selection: SidebarItem = .models
    func select(_ item: SidebarItem) { selection = item }
}

struct RootView: View {
    @Environment(AppEnvironment.self) private var env
    @State private var sidebarVisible = true

    var body: some View {
        HStack(spacing: 0) {
            if sidebarVisible {
                Sidebar(onHide: toggleSidebar)
                    .frame(width: Theme.sidebarWidth)
                    .transition(.move(edge: .leading))
            }
            detail
                .frame(minWidth: 510, maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topLeading) {
                    if !sidebarVisible {
                        // Past the traffic lights, where the sidebar's own toggle sits.
                        SidebarToggleButton(action: toggleSidebar)
                            .padding(.leading, 78)
                            .padding(.top, 2)
                            .ignoresSafeArea()
                    }
                }
        }
        .pageBackground()
        .background {
            // ⌃⌘S, as for the system sidebar it replaces.
            Button("Toggle Sidebar", action: toggleSidebar)
                .keyboardShortcut("s", modifiers: [.control, .command])
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
        .onAppear { env.store.refresh() }   // rescan the models folder on open
        // First-run onboarding, full-bleed over the main UI until completed/skipped.
        .overlay {
            if !env.settings.hasCompletedOnboarding {
                OnboardingView {
                    withAnimation(.smooth) { env.settings.hasCompletedOnboarding = true }
                }
                .transition(.opacity)
            }
        }
    }

    @ViewBuilder private var detail: some View {
        switch env.route.selection {
        case .dashboard: DashboardPane()
        case .settings: SettingsPane()
        case .models: ModelsPane()
        case .storage: StoragePane()
        }
    }

    private func toggleSidebar() {
        withAnimation(Theme.Motion.slow) { sidebarVisible.toggle() }
    }
}

/// The white sidebar: app name, navigation, and the live status footer.
private struct Sidebar: View {
    @Environment(AppEnvironment.self) private var env
    let onHide: () -> Void
    @FocusState private var navFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Leaves room for the traffic lights, which float over this corner.
            HStack {
                Spacer()
                SidebarToggleButton(action: onHide)
            }
            .frame(height: 28)
            .padding(.top, 2)   // centred on the traffic lights
            .padding(.horizontal, 10)

            header
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 18)

            nav
                .padding(.horizontal, 10)

            Spacer(minLength: 12)

            StatusFooter()
                .padding(.horizontal, 20)
                .padding(.bottom, 16)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.container, edges: .top)
        .background(Theme.sidebar.ignoresSafeArea())
        .overlay(alignment: .trailing) {
            Hairline(vertical: true, color: Theme.sidebarBorder).ignoresSafeArea()
        }
    }

    private var header: some View {
        HStack(spacing: 9) {
            if let logo = BrandMark.image {
                Image(nsImage: logo)
                    .renderingMode(.template)
                    .resizable()
                    .frame(width: 24, height: 24)
                    .foregroundStyle(Theme.text)
                    .accessibilityHidden(true)
            }
            Text(AppInfo.name)
                .font(Typeface.brand)
                .foregroundStyle(Theme.text)
            if AppInfo.isDevBuild {
                DevBadge()
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    /// Navigation rows. Arrow keys move the selection while the list has
    /// keyboard focus, as in the system sidebar list it replaces.
    private var nav: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SidebarItem.allCases) { item in
                SidebarRow(item: item, isSelected: env.route.selection == item) {
                    env.route.select(item)
                }
            }
        }
        .focusable()
        .focused($navFocused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            let items = SidebarItem.allCases
            guard let index = items.firstIndex(of: env.route.selection) else { return }
            switch direction {
            case .up where index > 0: env.route.select(items[index - 1])
            case .down where index < items.count - 1: env.route.select(items[index + 1])
            default: break
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Sidebar")
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.systemImage)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(isSelected ? Theme.navText : Theme.iconIdle)
                    .frame(width: 20)
                Text(item.title)
                    .font(Typeface.nav)
                    .foregroundStyle(Theme.navText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                    .fill(isSelected ? Theme.hover : hovered ? Theme.hover.opacity(0.6) : .clear))
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
        }
        .buttonStyle(.plain)
        .focusable(false)   // the list itself takes focus (arrow keys)
        .onHover { hovered = $0 }
        .animation(Theme.Motion.fast, value: hovered)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Shows/hides the sidebar (also ⌃⌘S).
private struct SidebarToggleButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sidebar.left")
                .font(.system(size: 14))
        }
        .buttonStyle(.icon())
        .help("Show or hide the sidebar")
        .accessibilityLabel("Toggle Sidebar")
    }
}

/// The app's own mark (the menu-bar logo), drawn as a template image.
enum BrandMark {
    static let image: NSImage? = {
        guard let url = Bundle.module.url(forResource: "MenuBarLogo", withExtension: "svg"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.isTemplate = true
        return image
    }()
}

/// The model in use and the live status, at the foot of the sidebar: a status
/// dot, the model's name, and the dictation phase underneath.
private struct StatusFooter: View {
    @Environment(AppEnvironment.self) private var env

    var body: some View {
        HStack(spacing: 10) {
            StatusDot(color: modelFailed && env.appState.phase == .idle
                      ? Theme.danger : env.appState.phase.statusColor)
            VStack(alignment: .leading, spacing: 1) {
                Text(inUseModel?.displayName ?? "No model selected")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(inUseModel == nil ? Theme.textMuted : Theme.navText)
                    .lineLimit(1)
                Text(needsUpdate ? "Needs an update — see Models"
                     : modelFailed ? "Failed to load — see Models"
                     : env.appState.statusLabel)
                    .font(Typeface.caption)
                    .foregroundStyle(Theme.textMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var inUseModel: ModelSpec? {
        env.settings.selectedModelID.flatMap(ModelCatalog.spec(id:))
    }

    /// The selected model crashed the engine too often and was given up on.
    private var modelFailed: Bool {
        guard let failure = env.appState.modelLoadFailure else { return false }
        return failure.modelID == inUseModel?.id
    }

    /// The selected model only has a build from an earlier release on disk.
    private var needsUpdate: Bool {
        inUseModel.map(env.store.needsUpdate) ?? false
    }
}
