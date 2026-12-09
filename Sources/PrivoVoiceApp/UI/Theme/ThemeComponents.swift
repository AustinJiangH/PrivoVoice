// Reusable pieces in the window's style: buttons, cards, chips, callouts,
// progress, page headers, settings groups/rows and filled inputs. Screens are
// built from these rather than styling each call site by hand.

import SwiftUI

// MARK: - Tones

/// Semantic tint for chips, dots, icons and callouts.
enum Tone: Sendable {
    case neutral, accent, success, warning, danger, info

    fileprivate var adaptive: Adaptive? {
        switch self {
        case .neutral: return nil
        case .accent, .success: return Palette.accent
        case .warning: return Palette.warning
        case .danger: return Palette.danger
        case .info: return Palette.info
        }
    }

    /// The tone's colour as-is (dots, bars, large glyphs).
    var color: Color { adaptive?.color ?? Theme.textMuted }

    /// Text/glyph colour for this tone on its own tinted fill (≥ 4.5:1).
    var ink: Color {
        guard let adaptive else { return Theme.textOnFill }
        return Self.inks[self] ?? Palette.chipInk(adaptive).color
    }

    /// The tinted fill behind a chip or callout.
    var fill: Color {
        guard let adaptive else { return Theme.fillSecondary }
        return adaptive.color.opacity(Palette.tintAmount)
    }

    private static let inks: [Tone: Color] = {
        var map: [Tone: Color] = [:]
        for tone in [Tone.accent, .success, .warning, .danger, .info] {
            if let a = tone.adaptive { map[tone] = Palette.chipInk(a).color }
        }
        return map
    }()
}

// MARK: - Buttons

enum ButtonKind {
    /// Accent fill — the one main action in a place.
    case primary
    /// Grey fill (Studio's default button).
    case secondary
    /// No fill until hovered.
    case ghost
    /// Destructive: danger text on a 10 % danger fill.
    case destructive
}

enum ButtonSize {
    case small, regular, large

    var height: CGFloat {
        switch self { case .small: return 26; case .regular: return 30; case .large: return 36 }
    }
    var font: Font {
        switch self {
        case .small: return .system(size: 12, weight: .medium)
        case .regular: return .system(size: 13, weight: .medium)
        case .large: return .system(size: 13.5, weight: .semibold)
        }
    }
    var padding: CGFloat {
        switch self { case .small: return 10; case .regular: return 13; case .large: return 18 }
    }
    var radius: CGFloat { self == .small ? Theme.Radius.sm : Theme.Radius.row }
}

/// Rounded text button in one of the theme's kinds. Keyboard focus keeps the
/// system focus ring; disabled buttons fade.
struct ThemedButtonStyle: ButtonStyle {
    var kind: ButtonKind = .secondary
    var size: ButtonSize = .regular

    func makeBody(configuration: Configuration) -> some View {
        StyledLabel(configuration: configuration, kind: kind, size: size, square: nil)
    }

    fileprivate struct StyledLabel: View {
        let configuration: Configuration
        let kind: ButtonKind
        let size: ButtonSize
        /// Icon-only: a fixed square instead of padded text.
        let square: CGFloat?
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovered = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: size.radius, style: .continuous)
            configuration.label
                .font(size.font)
                .labelStyle(TightLabelStyle())
                .foregroundStyle(foreground)
                .padding(.horizontal, square == nil ? size.padding : 0)
                .frame(width: square, height: square)
                .frame(minHeight: square == nil ? size.height : nil)
                .background(fill, in: shape)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : 0.45)
                .onHover { hovered = $0 }
                .animation(Theme.Motion.fast, value: hovered)
        }

        private var active: Bool { hovered && isEnabled }

        private var fill: Color {
            let pressed = configuration.isPressed
            switch kind {
            case .primary:
                // Deepen (never lighten) on hover/press so the white label keeps its contrast.
                return pressed ? Theme.accentFill.mix(with: .black, by: 0.16)
                    : active ? Theme.accentFill.mix(with: .black, by: 0.08) : Theme.accentFill
            case .secondary:
                return pressed || active ? Theme.hover : Theme.fillSecondary
            case .ghost:
                return pressed || active ? Theme.hover : .clear
            case .destructive:
                return Theme.danger.opacity(pressed ? 0.2 : active ? 0.15 : 0.1)
            }
        }

        private var foreground: Color {
            switch kind {
            case .primary: return Theme.onAccent
            case .secondary: return Theme.text
            case .ghost: return active ? Theme.text : Theme.textMuted
            case .destructive: return Tone.danger.ink
            }
        }
    }
}

/// Square icon-only button (refresh, delete, clear, sidebar toggle).
struct IconButtonStyle: ButtonStyle {
    var kind: ButtonKind = .ghost
    var side: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        ThemedButtonStyle.StyledLabel(configuration: configuration, kind: kind, size: .small, square: side)
    }
}

extension ButtonStyle where Self == ThemedButtonStyle {
    static func themed(_ kind: ButtonKind = .secondary, size: ButtonSize = .regular) -> ThemedButtonStyle {
        ThemedButtonStyle(kind: kind, size: size)
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    static func icon(_ kind: ButtonKind = .ghost, side: CGFloat = 28) -> IconButtonStyle {
        IconButtonStyle(kind: kind, side: side)
    }
}

/// Icon + title with a tighter gap than the default label.
struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
            configuration.title
        }
    }
}

// MARK: - Containers

extension View {
    /// Flat bordered card: surface fill, hairline border, no shadow.
    func card(padding: CGFloat = Theme.Space.lg, radius: CGFloat = Theme.Radius.lg,
              stroke: Color = Theme.border, lineWidth: CGFloat = Theme.hairline) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self
            .padding(padding)
            .background(Theme.surface, in: shape)
            .overlay(shape.strokeBorder(stroke, lineWidth: lineWidth))
    }

    /// A page's content column: Voxtine's proportions — a readable width,
    /// centred, with generous margins and the title clear of the title bar.
    func pageColumn(maxWidth: CGFloat = Theme.readableWidth) -> some View {
        self
            .padding(.horizontal, Theme.pagePadding)
            .padding(.top, 20)
            .padding(.bottom, 40)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
    }

    /// Full-window page: the page colour behind everything, under the title bar.
    func pageBackground() -> some View {
        background(Theme.background.ignoresSafeArea())
    }

    /// Filled input chrome: input fill, row radius, optional ring.
    func filledInput(ring: Color? = nil) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
        return self
            .background(Theme.fillInput, in: shape)
            .overlay(shape.strokeBorder(ring ?? .clear, lineWidth: 1.5))
    }
}

/// 1 px hairline.
struct Hairline: View {
    var vertical = false
    var color: Color = Theme.border

    var body: some View {
        Rectangle()
            .fill(color)
            .frame(width: vertical ? Theme.hairline : nil, height: vertical ? nil : Theme.hairline)
            .accessibilityHidden(true)
    }
}

/// Page title row with optional trailing controls.
struct PageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.md) {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title)
                    .font(Typeface.pageTitle)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(Typeface.callout)
                        .foregroundStyle(Theme.textMuted)
                }
            }
            Spacer(minLength: Theme.Space.md)
            trailing
        }
    }
}

// MARK: - Small pieces

/// Coloured status dot.
struct StatusDot: View {
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Small rounded chip: neutral grey by default, or tinted by a tone.
struct Chip: View {
    let text: String
    var systemImage: String?
    var tone: Tone = .neutral

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 9.5, weight: .medium))
            }
            Text(text)
                .font(Typeface.chip)
        }
        .foregroundStyle(tone.ink)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(tone.fill, in: Capsule(style: .continuous))
    }
}

/// Thin rounded progress bar (Studio's `bg-control-accent` on a 6 % wash).
struct ThemedProgressBar: View {
    var value: Double
    var tint: Color = Theme.accent
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.text.opacity(0.07))
                Capsule()
                    .fill(tint)
                    .frame(width: max(height, geo.size.width * min(1, max(0, value))))
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityValue("\(Int(min(1, max(0, value)) * 100)) percent")
        .accessibilityAddTraits(.updatesFrequently)
    }
}

/// An inline note: a tinted box with an icon, the message in normal text, and an
/// optional action.
struct Callout: View {
    let message: String
    var tone: Tone = .warning
    var systemImage: String = "exclamationmark.triangle.fill"
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.sm) {
            Image(systemName: systemImage)
                .foregroundStyle(tone.ink)
            Text(message)
                .font(Typeface.callout)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.themed(.secondary, size: .small))
            }
        }
        .padding(.horizontal, Theme.Space.md)
        .padding(.vertical, 10)
        .background(tone.fill, in: shape)
        .overlay(shape.strokeBorder(tone.color.opacity(0.3), lineWidth: Theme.hairline))
    }
}

/// A thin line glyph in a soft round disc (feature rows, stat cards,
/// onboarding choices). Neutral by default.
struct IconDisc: View {
    let systemImage: String
    var tint: Color = Theme.navText
    var background: Color = Theme.fillSecondary
    var side: CGFloat = 32

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: side * 0.44, weight: .light))
            .foregroundStyle(tint)
            .frame(width: side, height: side)
            .background(background, in: Circle())
            .accessibilityHidden(true)
    }
}

/// The outline variant of an SF Symbol name ("bolt.fill" → "bolt"): the
/// window uses thin line glyphs throughout, as Studio does.
func lineGlyph(_ systemImage: String) -> String {
    systemImage.hasSuffix(".fill") ? String(systemImage.dropLast(5)) : systemImage
}

/// A 1–3 rating as a small label and three dots (Speed ●●○).
struct DotMeter: View {
    let label: String
    let value: Int
    var detail: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(label)
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
            HStack(spacing: 3) {
                ForEach(1...3, id: \.self) { i in
                    Circle()
                        .fill(i <= value ? Theme.accent : Theme.text.opacity(0.12))
                        .frame(width: 6, height: 6)
                }
            }
        }
        .help(detail.map { "\(label): \($0)" } ?? label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(detail ?? "\(value) of 3")")
    }
}

/// Small outlined "DEV" pill next to the app name in development builds.
struct DevBadge: View {
    var body: some View {
        Text("DEV")
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Tone.warning.ink)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            // `.circular`: the snapshot renderer draws stray ticks at the ends
            // of a stroked continuous capsule.
            .overlay(Capsule(style: .circular).strokeBorder(Theme.border, lineWidth: Theme.hairline))
            .help("Development build")
            .accessibilityLabel("Development build")
    }
}


// MARK: - Settings groups

extension ContainerValues {
    /// Marks a settings-group child as a note (no divider above it).
    @Entry var isSettingsNote: Bool = false
}

/// A titled group of rows: muted title above a bordered card whose rows are
/// separated by hairlines (notes attach to the row above without one).
struct SettingsGroup<Content: View>: View {
    let title: String?
    var footer: String?
    @ViewBuilder var content: Content

    init(_ title: String? = nil, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(Typeface.cardTitle)
                    .foregroundStyle(Theme.text)
                    .padding(.leading, 2)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(subviews.indices, id: \.self) { index in
                        let subview = subviews[index]
                        if index > 0 && !subview.containerValues.isSettingsNote {
                            Hairline().padding(.horizontal, Theme.Space.lg)
                        }
                        subview
                    }
                }
            }
            .padding(.vertical, Theme.Space.xs)
            .card(padding: 0)
            if let footer {
                SettingsFooter(footer)
            }
        }
    }
}

/// Muted explanatory text under a settings group, outside its card.
struct SettingsFooter: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Typeface.caption)
            .foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 2)
    }
}

/// One settings row: title (and optional description) on the left, the
/// control on the right. Built on `LabeledContent` so the control keeps its
/// accessibility label.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder var control: Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control()
    }

    var body: some View {
        LabeledContent {
            control
        } label: {
            VStack(alignment: .leading, spacing: Theme.Space.xxs) {
                Text(title)
                    .font(Typeface.body)
                    .foregroundStyle(Theme.text)
                if let detail {
                    Text(detail)
                        .font(Typeface.caption)
                        .lineSpacing(1)
                        .foregroundStyle(Theme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .labeledContentStyle(SettingsRowStyle())
    }
}

/// A switch row: title + description on the left, the switch on the right.
struct SettingsToggle: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        SettingsRow(title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
    }
}

/// Muted explanatory text inside a settings group.
struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(Typeface.caption)
            .foregroundStyle(Theme.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.lg)
            .padding(.top, -Theme.Space.xs)
            .padding(.bottom, Theme.Space.md)
            .containerValue(\.isSettingsNote, true)
    }
}

/// Free-form content inside a settings group, padded like a row.
struct SettingsBlock<Content: View>: View {
    var isNote = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.lg)
            .padding(.vertical, isNote ? 0 : Theme.Space.md)
            .padding(.bottom, isNote ? Theme.Space.md : 0)
            .containerValue(\.isSettingsNote, isNote)
    }
}

struct SettingsRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.lg) {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
            // Controls take their natural width; the label gets the rest.
            configuration.content
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, Theme.Space.lg)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
    }
}
