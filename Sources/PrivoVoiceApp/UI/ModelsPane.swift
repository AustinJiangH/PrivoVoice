// The Models pane: models grouped by USE CASE (data-driven from UseCaseCatalog).
// Each use-case section lists its ranked recommendations (1 = recommended, then
// alternates); a trailing "More models" section catches every catalog model no
// profile references, so nothing in the catalog is unreachable. Search + the
// language filter narrow the models WITHIN each section and hide empty sections.

import SwiftUI
import PrivoVoiceKit

struct ModelsPane: View {
    @Environment(AppEnvironment.self) private var env

    @State private var searchText = ""
    @State private var languageFilter: LanguageTag?
    @FocusState private var searchFocused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                PageHeader("Models") {
                    HStack(spacing: Theme.Space.sm) {
                        searchField
                        languageMenu
                        Button {
                            env.store.refresh()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.icon(.ghost, side: 30))
                        .help("Rescan the models folder")
                        .accessibilityLabel("Rescan the models folder")
                    }
                }

                let sections = visibleSections
                ForEach(sections) { section in
                    sectionView(section)
                }
                if sections.isEmpty {
                    ContentUnavailableView(
                        "No models match",
                        systemImage: "magnifyingglass",
                        description: Text("Try a different search or language."))
                        .foregroundStyle(Theme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                }
            }
            .pageColumn()
        }
        .navigationTitle("Models")
        .onAppear { env.store.refresh() }   // pick up assets added since launch
        .background {
            // ⌘F focuses the search field, as the toolbar search did.
            Button("Search models") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Sections

    /// A use case: its title and tagline above one bordered card that lists
    /// its models, separated by hairlines.
    private func sectionView(_ section: UseCaseSection) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionHeader(section)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(section.entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Hairline().padding(.horizontal, Theme.Space.lg)
                    }
                    ModelCard(spec: entry.spec, rank: entry.rank)
                }
            }
            .card(padding: 0)
        }
    }

    private func sectionHeader(_ section: UseCaseSection) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Image(systemName: lineGlyph(section.systemImage))
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Theme.iconIdle)
                    .accessibilityHidden(true)
                Text(section.title)
                    .font(Typeface.cardTitle)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(section.tagline)
                .font(Typeface.caption)
                .foregroundStyle(Theme.textMuted)
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Header controls

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.iconIdle)
                .accessibilityHidden(true)
            TextField("Search models", text: $searchText)
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onExitCommand { searchText = ""; searchFocused = false }
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.iconIdle)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .font(Typeface.callout)
        .padding(.horizontal, 10)
        .frame(width: 190, height: 30)
        .filledInput(ring: searchFocused ? Theme.accent.opacity(0.7) : nil)
    }

    private var languageMenu: some View {
        Menu {
            Button("All languages") { languageFilter = nil }
            Divider()
            ForEach(ModelCatalog.allLanguages) { lang in
                Button {
                    languageFilter = lang
                } label: {
                    if languageFilter == lang {
                        Label(lang.displayName, systemImage: "checkmark")
                    } else {
                        Text(lang.displayName)
                    }
                }
            }
        } label: {
            Label(languageFilter?.displayName ?? "All languages", systemImage: "globe")
                .labelStyle(TightLabelStyle())
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.text)
        }
        .menuStyle(.button)
        .buttonStyle(.themed(.secondary))
        .fixedSize()
    }

    // MARK: - Data

    /// One rendered section: a use-case (with ranked entries) or the catch-all.
    private struct UseCaseSection: Identifiable {
        let id: String
        let title: String
        let tagline: String
        let systemImage: String
        let entries: [Entry]

        struct Entry: Identifiable {
            let spec: ModelSpec
            /// Rank within the use case (1 = recommended); `nil` in "More models".
            let rank: Int?
            var id: String { spec.id }
        }
    }

    /// The full, unfiltered section list: every use-case profile in catalog order,
    /// then a "More models" catch-all for anything no profile references.
    private var allSections: [UseCaseSection] {
        var sections: [UseCaseSection] = []
        var featured: Set<String> = []

        for profile in UseCaseCatalog.all {
            var specs: [ModelSpec] = []
            if let recommended = profile.recommendedModel { specs.append(recommended) }
            specs.append(contentsOf: profile.alsoGoodModels)

            // Guard against a model being listed twice within one profile.
            var seen: Set<String> = []
            let entries = specs.compactMap { spec -> UseCaseSection.Entry? in
                guard seen.insert(spec.id).inserted else { return nil }
                return UseCaseSection.Entry(spec: spec, rank: seen.count)
            }
            featured.formUnion(entries.map(\.id))
            sections.append(UseCaseSection(
                id: profile.id,
                title: profile.title,
                tagline: profile.tagline,
                systemImage: profile.systemImage,
                entries: entries))
        }

        let leftover = ModelCatalog.all.filter { !featured.contains($0.id) }
        if !leftover.isEmpty {
            sections.append(UseCaseSection(
                id: "__more-models__",
                title: "More models",
                tagline: "Everything else in the catalog.",
                systemImage: "square.stack.3d.up.fill",
                entries: leftover.map { UseCaseSection.Entry(spec: $0, rank: nil) }))
        }
        return sections
    }

    /// Sections with the search + language filter applied; empty ones drop out.
    private var visibleSections: [UseCaseSection] {
        allSections.compactMap { section in
            let entries = section.entries.filter { matches($0.spec) }
            guard !entries.isEmpty else { return nil }
            return UseCaseSection(
                id: section.id,
                title: section.title,
                tagline: section.tagline,
                systemImage: section.systemImage,
                entries: entries)
        }
    }

    private func matches(_ spec: ModelSpec) -> Bool {
        let matchesLanguage = languageFilter.map { spec.languages.contains($0) } ?? true
        let matchesSearch = searchText.isEmpty || {
            let q = searchText.lowercased()
            return spec.displayName.lowercased().contains(q)
                || spec.summary.lowercased().contains(q)
                || spec.upstreamRepo.lowercased().contains(q)
                || spec.languages.contains { $0.displayName.lowercased().contains(q) || $0.code.contains(q) }
        }()
        return matchesLanguage && matchesSearch
    }
}
