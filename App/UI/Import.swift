import SwiftUI
import TrackCore
import UniformTypeIdentifiers

/// Import history from a CSV file (the PWA's CsvImport): choose it, the app is told from its columns; see what it adds
/// and match its exercise names to Track's, add it. It only adds: what's in Track stays.
struct ImportHistory: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    private enum Stage { case file, reading, preview, importing, done(Int) }
    @State private var stage = Stage.file
    @State private var file = ""
    @State private var found: CsvImport?
    /// Each file name the user matched (or kept: absent), over what the import found itself.
    @State private var names: [String: String] = [:]
    @State private var choosing = false
    /// The file being imported, read again when its weight unit is changed.
    @State private var text = ""

    var body: some View {
        let title = switch stage { case .file, .reading: "Import history"; case .preview: "From \(found?.app ?? "")"; case .importing: "Importing"; case .done: "Imported" }
        let subtitle: String? = switch stage {
        case .file: nil
        case .reading: "Reading \(file)"
        case .importing: count(found?.sessions.count ?? 0, "workout")
        default: file
        }
        SheetFrame(title: title, subtitle: subtitle, foot: foot) {
            switch stage {
            case .file, .reading:
                Button { choosing = true } label: {
                    Text("Choose CSV file").type(.t16).fontWeight(.semibold).foregroundStyle(Palette.accent)
                        .frame(maxWidth: .infinity, minHeight: Size.emblem * 2)
                        .overlay(Corner.inner.shape.strokeBorder(Palette.faint, style: StrokeStyle(lineWidth: Size.hairline * 2, dash: [Space.s2])))
                        .contentShape(Corner.inner.shape)
                }
                    .buttonStyle(.plain)
                    .disabled(isReading)
                    .padding(.top, Space.s3)
                if isReading { Working(what: "Matching exercise names…") }
            case .importing: Working(what: "Adding to History…")
            case .preview: if let found { preview(found) }
            case .done(let added): if let found { done(found, added) }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in read(result) }
    }

    private var isReading: Bool { if case .reading = stage { true } else { false } }

    private var foot: AnyView? {
        guard case .preview = stage, let found else { return nil }
        return AnyView(Button("Import \(count(found.sessions.count, "workout"))") { add(found) }.buttonStyle(PrimaryStyle()))
    }

    private func preview(_ found: CsvImport) -> some View {
        let unmatched = found.names.filter { $0.to == nil }, matched = found.names.filter { $0.to != nil }
        return VStack(alignment: .leading, spacing: 0) {
            // What's in the file as the sheet's own lines, then the one job: the names left to match.
            Text(count(found.sessions.count, "workout")).type(.t20).foregroundStyle(Palette.text).padding(.top, Space.s3)
            Text([count(found.names.count, "exercise"), "\(Limits.grouped(found.sets)) sets", months(found.range.first, found.range.last)].joined(separator: dot))
                .type(.t14).foregroundStyle(Palette.muted)
            VStack(alignment: .leading, spacing: Space.s1) {
                if found.skipped > 0 { fact("Already in Track", "\(Limits.grouped(found.skipped)) skipped") }
                fact("Warm-up sets", "Left out")
                fact("No RPE logged", "Saved as RIR \(CsvImport.defaultRir)")
                if found.bad > 0 { fact("Unreadable rows", "\(Limits.grouped(found.bad)) left out") }
                if found.failed > 0 { fact("Unreadable workouts", "\(Limits.grouped(found.failed)) left out") }
                if found.capped > 0 { fact("Over Track's limit", "\(count(found.capped, "workout")) left out") }
            }
            .padding(.top, Space.s3)
            // Only for a file that doesn't name its unit: what its weights are in.
            if let unit = found.unit {
                RowCard {
                    Row(title: "Weight unit", height: Size.controlRow) {
                        Seg(label: "File weight unit", options: [(value: TrackCore.Settings.Unit.kg, text: "kg"), (value: .lb, text: "lb")],
                            value: Binding(get: { unit }, set: { choice in
                                do { self.found = try CsvImport(text, existing: model.training, unit: choice, library: library) } catch { model.problem(words(error)) }
                            }), compact: true)
                    }
                }
                .padding(.top, Space.s3)
            }
            if !unmatched.isEmpty {
                Text("To match" + dot + Limits.grouped(unmatched.count)).type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s6)
                RowCard { ForEach(unmatched, id: \.name) { nameRow($0) } }.padding(.top, Space.s3)
            }
            // The ones matched by themselves: one row, their list on a sheet of its own, to change a wrong one.
            if !matched.isEmpty {
                RowCard {
                    Button { model.present(MatchedNames(names: $names, found: found)) } label: {
                        Row(title: "Matched" + dot + Limits.grouped(matched.count), value: "", chevron: true)
                    }
                    .buttonStyle(RowStyle())
                }
                .padding(.top, Space.s3)
            }
            ShareLink(item: BackupFile(training: model.training), preview: SharePreview("Track backup")) {
                Text("Export a backup first").type(.t14).fontWeight(.semibold).foregroundStyle(Palette.accent)
                    .frame(maxWidth: .infinity, minHeight: Size.control)
            }
            .padding(.top, Space.s4)
        }
    }

    private func nameRow(_ name: (name: String, sets: Int, to: String?)) -> some View {
        ImportNameRow(name: name, names: $names)
    }

    private func fact(_ name: String, _ value: String) -> some View {
        HStack(spacing: Space.s3) {
            Text(name).frame(maxWidth: .infinity, alignment: .leading)
            Text(value).multilineTextAlignment(.trailing)
        }
        .type(.t14).foregroundStyle(Palette.muted).lineLimit(1)
    }

    private func done(_ found: CsvImport, _ added: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text("\(count(added, "workout")) added").type(.t20).foregroundStyle(Palette.text)
                Text("From \(found.app)" + dot + months(found.range.first, found.range.last)).type(.t14).foregroundStyle(Palette.muted)
            }
            .pad()
            .frame(maxWidth: .infinity, alignment: .leading)
            .raised()
            .padding(.top, Space.s3)
            RowCard {
                Row(title: "Already in Track", value: "\(Limits.grouped(found.skipped + found.sessions.count - added)) skipped")
                Row(title: "Replaced or deleted") { Text("Nothing").type(.t14).fontWeight(.semibold).foregroundStyle(Palette.accent) }
            }
            .padding(.top, Space.s3)
            Button("See History") {
                close()
                model.go(.history)
                model.show("\(count(added, "workout")) added to History.")
            }
            .buttonStyle(PrimaryStyle())
            .padding(.top, Space.s4)
        }
    }

    private var library: [String] { ExerciseSearch.library(Catalog.names, splits: model.training.splits, sessions: model.training.sessions) }

    private func words(_ error: Error) -> String { (error as? LocalizedError)?.errorDescription ?? "Could not read this file. Try again." }

    private func read(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return model.problem("Could not read this file. Try again.") }
        file = url.lastPathComponent
        text = String(decoding: data, as: UTF8.self)
        stage = .reading
        let (training, library, text) = (model.training, library, text)
        Task {
            let shown = Date()
            let read = await Task.detached { Result { try CsvImport(text, existing: training, unit: training.settings.unit, library: library) } }.value
            // Read in a blink, the bar still runs its length once, so the stage reads rather than flashes.
            try? await Task.sleep(for: .seconds(max(0, Motion.travel - Date().timeIntervalSince(shown))))
            guard isReading else { return }
            switch read {
            case .success(let found) where found.sessions.isEmpty:
                stage = .file
                model.problem("Everything in this file is already in Track.")
            case .success(let found):
                names = Dictionary(found.names.compactMap { name in name.to.map { (name.name, $0) } }, uniquingKeysWith: { first, _ in first })
                self.found = found
                stage = .preview
            case .failure(let error):
                stage = .file
                model.problem(words(error))
            }
        }
    }

    private func add(_ found: CsvImport) {
        stage = .importing
        let before = model.training.sessions.count
        Task {
            try? await Task.sleep(for: .seconds(Motion.travel))
            guard case .importing = stage else { return }
            model.update { $0.sessions = Imports.added($0.sessions, CsvImport.named(found.sessions, names)) }
            stage = .done(model.training.sessions.count - before)
        }
    }
}

/// A file name on one line: its own exercise, or the Track exercise it goes to. Tap to change.
struct ImportNameRow: View {
    @Environment(AppModel.self) private var model
    let name: (name: String, sets: Int, to: String?)
    @Binding var names: [String: String]

    var body: some View {
        let to = names[name.name]
        Button {
            model.present(ExercisePicker(replacing: name.name, top: AnyView(keep), match: LiftTable.muscles(for: name.name).first,
                                         title: name.name, subtitle: count(name.sets, "set") + dot + "match to Track") { names[name.name] = $0 }, tall: true)
        } label: {
            // One line when both fit; otherwise what it goes to moves under the name, still at the end.
            HStack(spacing: Space.s3) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.s3) { title; Spacer(minLength: 0); goes(to) }
                    VStack(alignment: .trailing, spacing: Space.s1) { title.frame(maxWidth: .infinity, alignment: .leading); goes(to) }
                }
                Icon.next.image(IconSize.small).foregroundStyle(Palette.muted)
            }
            .padding(Space.s4)
            .frame(minHeight: Size.row)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle())
    }

    private var title: some View { Text(name.name).type(.t16).foregroundStyle(Palette.text).lineLimit(1) }
    private func goes(_ to: String?) -> some View {
        Text(to.map { "→ \($0)" } ?? "Own").type(.t14).foregroundStyle(to == nil ? Palette.muted : Palette.accent).lineLimit(1)
    }

    /// Keep as its own, above the picker's search.
    private var keep: some View {
        KeepOwn(name: name.name, names: $names)
    }
}

private struct KeepOwn: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let name: String
    @Binding var names: [String: String]

    var body: some View {
        RowCard {
            Button { names[name] = nil; close() } label: {
                // Nothing renames an imported name later, so no "match it later".
                if LiftTable.ranking(for: name, choices: model.training.settings.lifts ?? [:]) == nil {
                    titled("Keep as its own", "Not ranked") { check }
                } else {
                    Row(title: "Keep as its own") { check }
                }
            }
            .buttonStyle(RowStyle())
        }
    }

    @ViewBuilder private var check: some View {
        if names[name] == nil { Icon.check.image(IconSize.medium, bold: true).foregroundStyle(Palette.accent) }
    }
}

/// The running bar while a file is read or added (it runs its length once), and what it's doing.
private struct Working: View {
    let what: String
    @State private var run = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s3) {
            Bar(value: run ? 1 : 0).accessibilityLabel(what)
            Text(what).type(.t14).foregroundStyle(Palette.muted)
        }
        .padding(.top, Space.s4)
        .onAppear { withAnimation(Motion.still ? nil : Motion.eased(Motion.travel)) { run = true } }
    }
}

/// The names matched by themselves, to change a wrong one.
private struct MatchedNames: View {
    @Binding var names: [String: String]
    let found: CsvImport

    var body: some View {
        let matched = found.names.filter { $0.to != nil }
        SheetFrame(title: "Matched" + dot + Limits.grouped(matched.count)) {
            RowCard { ForEach(matched, id: \.name) { ImportNameRow(name: $0, names: $names) } }.padding(.top, Space.s3)
        }
    }
}
