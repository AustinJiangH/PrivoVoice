// What the Models page lists, in order — a pure function of the catalog, the
// model in use and what is on disk, so it can be tested without a window.
//
//   1. "Downloaded": the model in use first, then the other models on this Mac
//      (catalog order). Omitted when nothing is downloaded.
//   2. The use-case sections (catalog order, ranked recommendations), holding
//      only models that are NOT downloaded — each model appears once.
//   3. "More models": every remaining catalog model no profile references.
//
// The search + language filter narrows every section; empty sections drop out.

import PrivoVoiceKit

/// One rendered section of the Models page.
struct ModelSection: Identifiable {
    let id: String
    let title: String
    let tagline: String
    let systemImage: String
    let entries: [Entry]

    struct Entry: Identifiable {
        let spec: ModelSpec
        /// Rank within the use case (1 = recommended); `nil` in "Downloaded"
        /// and "More models".
        let rank: Int?
        var id: String { spec.id }
    }
}

enum ModelSections {
    static let downloadedID = "__downloaded__"
    static let moreModelsID = "__more-models__"

    /// - Parameters:
    ///   - selectedID: the model in use (listed first when it is on disk).
    ///   - isOnDisk: the model is downloaded — installed, or an older build
    ///     that needs an update (it is on disk and may be the one in use).
    ///   - matches: the search / language filter.
    static func make(
        profiles: [UseCaseProfile] = UseCaseCatalog.all,
        catalog: [ModelSpec] = ModelCatalog.all,
        selectedID: String?,
        isOnDisk: (ModelSpec) -> Bool,
        matches: (ModelSpec) -> Bool = { _ in true }
    ) -> [ModelSection] {
        var sections: [ModelSection] = []

        // 1. Downloaded: the model in use, then the rest in catalog order.
        let onDisk = catalog.filter(isOnDisk)
        let onDiskIDs = Set(onDisk.map(\.id))
        let downloaded = onDisk.filter { $0.id == selectedID } + onDisk.filter { $0.id != selectedID }
        let visibleDownloaded = downloaded.filter(matches)
        if !visibleDownloaded.isEmpty {
            sections.append(ModelSection(
                id: downloadedID,
                title: "Downloaded",
                tagline: "The model in use, then the others on this Mac.",
                systemImage: "internaldrive",
                entries: visibleDownloaded.map { ModelSection.Entry(spec: $0, rank: nil) }))
        }

        // 2. Use cases, ranks as the profile defines them, minus what's on disk.
        let catalogIDs = Set(catalog.map(\.id))
        var featured: Set<String> = []
        for profile in profiles {
            var specs: [ModelSpec] = []
            if let recommended = profile.recommendedModel { specs.append(recommended) }
            specs.append(contentsOf: profile.alsoGoodModels)

            // Guard against a model being listed twice within one profile.
            var seen: Set<String> = []
            let ranked = specs.compactMap { spec -> ModelSection.Entry? in
                guard catalogIDs.contains(spec.id), seen.insert(spec.id).inserted else { return nil }
                return ModelSection.Entry(spec: spec, rank: seen.count)
            }
            featured.formUnion(ranked.map(\.id))
            let entries = ranked.filter { !onDiskIDs.contains($0.id) && matches($0.spec) }
            guard !entries.isEmpty else { continue }
            sections.append(ModelSection(
                id: profile.id,
                title: profile.title,
                tagline: profile.tagline,
                systemImage: profile.systemImage,
                entries: entries))
        }

        // 3. Everything else in the catalog.
        let leftover = catalog.filter {
            !featured.contains($0.id) && !onDiskIDs.contains($0.id) && matches($0)
        }
        if !leftover.isEmpty {
            sections.append(ModelSection(
                id: moreModelsID,
                title: "More models",
                tagline: "Everything else in the catalog.",
                systemImage: "square.stack.3d.up.fill",
                entries: leftover.map { ModelSection.Entry(spec: $0, rank: nil) }))
        }
        return sections
    }
}
