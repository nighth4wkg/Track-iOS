import SwiftUI
import TrackCore

/// The exercise library: the website's catalog (exported to Resources/exercises.json by tools/export-ios.mjs).
enum Catalog {
    static let names: [String] = {
        guard let url = Bundle.main.url(forResource: "exercises", withExtension: "json"),
              let data = try? Data(contentsOf: url), let names = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return names
    }()
}

/// Adding an exercise (the PWA's Picker): a search, the muscle filter, a name typed that isn't in the library (to add
/// as it is), your 3 most recent, then the library or the matches, 30 at a time. Adding keeps it open for the next,
/// each added one ticked. Given `replacing`, it's "Swap exercise": what's picked takes that one's place and it closes.
/// `top` sits above the search; `match` is a muscle whose most-used exercises lead the list (Best match), those
/// sharing words with the name replaced first; `detail` gives a row its own second line.
struct ExercisePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    @State private var query = ""
    @State private var group = "All"
    @State private var shown = Self.page
    @State private var added: [String] = []
    /// Ranked once per opening: adding an exercise must not re-sort the list under your finger.
    @State private var usage: [String: Int]?
    @State private var library: [String]?
    /// Each name's muscles, worked out once per opening (a reference, so filling it redraws nothing).
    @State private var groups = Groups()
    /// The last search's matches (a reference): the sheet drawn again for anything else (closing it) doesn't search again.
    @State private var searched = Searched()
    var replacing: String? = nil
    var top: AnyView? = nil
    var match: String? = nil
    var detail: ((String) -> String?)? = nil
    /// Matching an imported name: its own title and line over the picker (pick mode, as a swap's).
    var title: String? = nil
    var subtitle: String? = nil
    let onPick: (String) -> Void
    private static let page = 30, best = 5

    var body: some View {
        let _ = Sampler.note("picker body")
        let training = model.training
        let usage = usage ?? ExerciseSearch.usage(splits: training.splits, sessions: training.sessions)
        let library = library ?? ExerciseSearch.library(Catalog.names, splits: training.splits, sessions: training.sessions)
        let choices = training.settings.lifts ?? [:]
        let recent = model.derived("recent") { sessions in
            var seen = Set<String>()
            return sessions.sorted { ($0.finishedAt ?? 0) > ($1.finishedAt ?? 0) }.flatMap { $0.exercises.map { exerciseKey($0.name) } }
                .filter { seen.insert($0).inserted }.prefix(3).compactMap { key in library.first { exerciseKey($0) == key } }
        }
        let results = searched.matches(query, group, usage) {
            ExerciseSearch.ranked(group == "All" ? library : library.filter { groups.of($0, choices).contains(group) }, query, usage: usage)
        }
        let typed = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Limits.name))
        let custom = !typed.isEmpty && !library.contains { exerciseKey($0) == exerciseKey(typed) }
        let best = query.isEmpty && group == "All" ? bestMatches(library, usage, choices) : []
        SheetFrame(title: title ?? (replacing == nil ? "Add exercise" : "Swap exercise"), subtitle: subtitle ?? replacing,
                   pinned: AnyView(VStack(spacing: Space.s3) {
            top
            Field(placeholder: "Search exercises", text: $query, label: "Search exercises", icon: .search,
                  submit: { if custom { pick(typed) } else if let first = results.first { pick(first) } })
            Seg(label: "Muscle", options: (["All"] + LiftTable.groups).map { (value: $0, text: $0) }, value: $group, columns: 3)
        }.padding(.top, Space.s3))) {
            if custom {
                RowCard { row(typed, choices) }.padding(.top, Space.s4)
            }
            if !best.isEmpty {
                Text("Best match").type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s6)
                RowCard { ForEach(best, id: \.self) { row($0, choices) } }.padding(.top, Space.s2)
            }
            if match == nil, query.isEmpty, group == "All", !recent.isEmpty {
                Text("Recent").type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s6)
                RowCard { ForEach(recent, id: \.self) { row($0, choices) } }.padding(.top, Space.s2)
            }
            Text(query.isEmpty ? "All exercises" : count(results.count, "result")).type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s6)
            if !results.isEmpty {
                // Built as they scroll in (RowCard builds every row): a filter tap costs a screenful, not the list.
                LazyVStack(spacing: 0) {
                    ForEach(Array(results.prefix(shown).enumerated()), id: \.element) { index, name in
                        row(name, choices).overlay(alignment: .top) { if index > 0 { Palette.line.frame(height: Size.hairline) } }
                    }
                }
                .clipShape(Corner.card.shape)
                .raised()
                .padding(.top, Space.s2)
            }
            if results.count > shown {
                Button("Show more") { shown += Self.page }.buttonStyle(SecondaryStyle()).padding(.top, Space.s3)
            }
        }
        .onChange(of: query) { shown = Self.page }
        .onChange(of: group) { shown = Self.page }
        .onAppear { if self.usage == nil { (self.usage, self.library) = (usage, library) } }
        // Filled once the sheet is up, so neither the opening nor the first filter tap waits for it.
        .task {
            await Task.yield()
            for name in library { _ = groups.of(name, choices) }
        }
    }

    /// A swap's best matches: the same muscle's exercises without the one being swapped; the same lift first, then the
    /// ones you've done, then the names sharing the most words with it.
    private func bestMatches(_ library: [String], _ usage: [String: Int], _ choices: [String: String]) -> [String] {
        guard let match else { return [] }
        let like = replacing ?? "", words = Set(LiftTable.nameKey(like).split(separator: " "))
        let lift = LiftTable.detect(like).lift?.id
        let ranked = ExerciseSearch.ranked(library.filter { $0 != like && groups.of($0, choices).contains(match) }, "", usage: usage)
        typealias Match = (name: String, order: Int, same: Bool, used: Bool, shared: Int)
        let matches: [Match] = ranked.enumerated().map { order, name in
            let same = lift != nil && LiftTable.detect(name).lift?.id == lift
            let shared = LiftTable.nameKey(name).split(separator: " ").filter(words.contains).count
            return (name, order, same, usage[exerciseKey(name)] != nil, shared)
        }
        return matches.sorted { a, b in a.same != b.same ? a.same : a.used != b.used ? a.used : a.shared != b.shared ? a.shared > b.shared : a.order < b.order }
            .prefix(Self.best).map(\.name)
    }

    /// The name over its muscle ("Added" in green once added), and + (✓ once added).
    private func row(_ name: String, _ choices: [String: String]) -> some View {
        let isAdded = added.contains(name)
        return HStack(spacing: Space.s3) {
            VStack(alignment: .leading, spacing: 0) {
                Text(name).type(.t16).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Text(isAdded ? "Added" : detail?(name) ?? muscleLabel(groups.of(name, choices))).type(.t14)
                    .foregroundStyle(isAdded ? Palette.accent : Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { pick(name) } label: {
                (isAdded ? Icon.check : Icon.plus).image(IconSize.medium, bold: true)
                    .foregroundStyle(isAdded ? Palette.onGreen : Palette.text)
                    .frame(width: Size.control, height: Size.control)
                    .raised(isAdded ? .green : .control, .pill)
            }
            .buttonStyle(CardStyle())
            .pops(when: isAdded)
            .accessibilityLabel("\(replacing == nil ? "Add" : "Use") \(name)")
            .sensoryFeedback(.impact(weight: .light), trigger: isAdded) { _, now in now }
        }
        .padding(.horizontal, Space.s4).padding(.vertical, Space.s3)
        .frame(minHeight: Size.row)
    }

    private func pick(_ name: String) {
        let name = String(name.prefix(Limits.name))
        // A second tap on its ✓ (a quick double tap) mustn't add it twice.
        if replacing == nil && added.contains(name) { return }
        onPick(name)
        if replacing != nil { close() } else { added.append(name) }
    }
}

private final class Searched {
    private var last: (query: String, group: String, usage: [String: Int], matches: [String])?

    func matches(_ query: String, _ group: String, _ usage: [String: Int], _ make: () -> [String]) -> [String] {
        if let last, last.query == query, last.group == group, last.usage == usage { return last.matches }
        let matches = make()
        last = (query, group, usage, matches)
        return matches
    }
}

/// Names' muscles, looked up once each.
private final class Groups {
    private var map: [String: [String]] = [:]

    func of(_ name: String, _ choices: [String: String]) -> [String] {
        if let known = map[name] { return known }
        let found = LiftTable.muscles(for: name, choices: choices)
        map[name] = found
        return found
    }
}
