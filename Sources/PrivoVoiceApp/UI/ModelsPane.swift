// The Models pane. A "Downloaded" section on top lists the model in use first,
// then the other models on this Mac; below, the rest of the catalog grouped by
// USE CASE (data-driven from UseCaseCatalog), each use-case section listing its
// ranked recommendations (1 = recommended, then alternates), and a trailing
// "More models" section catching every catalog model no profile references, so
// nothing in the catalog is unreachable. The grouping is `ModelSections.make`.
// Search + the language filter narrow the models WITHIN each section and hide
// empty sections.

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
    private func sectionView(_ section: ModelSection) -> some View {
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

    private func sectionHeader(_ section: ModelSection) -> some View {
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

    /// Sections with the search + language filter applied; empty ones drop out.
    private var visibleSections: [ModelSection] {
        let store = env.store
        return ModelSections.make(
            selectedID: env.settings.selectedModelID,
            isOnDisk: { store.isInstalled($0) || store.needsUpdate($0) },
            matches: matches)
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
