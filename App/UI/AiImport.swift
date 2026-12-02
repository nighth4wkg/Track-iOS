import PhotosUI
import SwiftUI
import TrackCore

/// AI import (the PWA's AiImport): the user's own Gemini key and a picture, read straight from the phone (no Track
/// server), then an editable draft saved as a split. Closing clears the key and cancels the request.
struct AiImport: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    @State private var key = ""
    @State private var visible = false
    @State private var item: PhotosPickerItem?
    @State private var picture: (data: Data, type: String)?
    @State private var draft: AiWorkout?
    @State private var unit = TrackCore.Settings.Unit.kg
    @State private var request: Task<Void, Never>?
    @State private var error = ""
    /// Off once the sheet is gone: an Undo left on the pill can't change a draft nobody sees.
    @State private var open = Open()

    var body: some View {
        SheetFrame(title: draft == nil ? "AI import" : "Review your split") {
            VStack(alignment: .leading, spacing: Space.s4) {
                if draft != nil { review } else { start }
                if !error.isEmpty { Text(error).type(.t14).foregroundStyle(Palette.danger) }
            }
            .padding(.top, Space.s4)
        }
        .onAppear { unit = model.training.settings.unit; open.on = true }
        .onDisappear { request?.cancel(); key = ""; open.on = false }
        .onChange(of: item) { Task { await pick() } }
    }

    private var busy: Bool { request != nil }

    @ViewBuilder private var start: some View {
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack {
                Text("Gemini API key").type(.t14).foregroundStyle(Palette.muted)
                Spacer()
                Link("Get key", destination: URL(string: "https://aistudio.google.com/apikey")!)
                    .type(.t14).fontWeight(.semibold).foregroundStyle(Palette.accent)
                    .accessibilityLabel("Get a Gemini API key in Google AI Studio")
            }
            Field(placeholder: "Paste your Gemini key", text: $key, label: "Gemini API key", secure: !visible)
                .overlay(alignment: .trailing) {
                    Button { visible.toggle() } label: {
                        Icon.eye.image(IconSize.medium).foregroundStyle(Palette.muted).frame(width: Size.control, height: Size.control)
                    }
                    .accessibilityLabel(visible ? "Hide key" : "Show key")
                }
                .disabled(busy)
        }
        VStack(alignment: .leading, spacing: Space.s2) {
            Text("Workout picture").type(.t14).foregroundStyle(Palette.muted)
            PhotosPicker(selection: $item, matching: .images) {
                Group {
                    if let picture, let image = UIImage(data: picture.data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: Size.emblem * 3)
                    } else {
                        Text("Choose picture").type(.t16).fontWeight(.semibold).foregroundStyle(Palette.accent)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: Size.emblem * 2)
                .overlay(Corner.inner.shape.strokeBorder(Palette.faint, style: StrokeStyle(lineWidth: Size.hairline * 2, dash: [Space.s2])))
                .clipShape(Corner.inner.shape)
            }
            .disabled(busy)
            .accessibilityLabel(picture == nil ? "Choose picture" : "Picked picture")
            Text(picture == nil ? "JPG, PNG, WebP or HEIC" + dot + "up to \(AiWorkout.maxPictureMB) MB" : "Picture chosen")
                .type(.t14).foregroundStyle(Palette.muted).lineLimit(1)
        }
        Button(busy ? "Reading…" : "Read image") { read() }
            .buttonStyle(PrimaryStyle())
            .disabled(busy || picture == nil || key.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    @ViewBuilder private var review: some View {
        if let current = draft {
            VStack(alignment: .leading, spacing: Space.s2) {
                Text("Split name").type(.t14).foregroundStyle(Palette.muted)
                Field(placeholder: "Split name", text: Binding(get: { draft?.name ?? "" }, set: { draft?.name = String($0.prefix(Limits.name)); error = "" }),
                      label: "Split name")
            }
            HStack {
                Text("Weight unit").type(.t14).foregroundStyle(Palette.muted)
                Spacer()
                Seg(label: "Import weight unit", options: [(value: TrackCore.Settings.Unit.kg, text: "kg"), (value: .lb, text: "lb")], value: $unit, compact: true)
            }
            ForEach(Array(current.exercises.enumerated()), id: \.element.id) { index, exercise in
                card(index, exercise)
            }
            VStack(spacing: Space.s3) {
                Button("Save split") { save() }.buttonStyle(PrimaryStyle()).disabled(current.exercises.isEmpty)
                Button("Another picture") { draft = nil; picture = nil; item = nil; error = "" }.buttonStyle(SecondaryStyle())
            }
        }
    }

    /// Laid out like a workout's open exercise card: the name as its title (tap to edit), a muted line with the remove
    /// beside them, then the set table.
    private func card(_ index: Int, _ exercise: AiWorkout.Item) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s3) {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("", text: Binding(get: { exercise.name }, set: { name in edit(exercise.id) { $0.name = String(name.prefix(Limits.name)) } }), axis: .vertical)
                        .type(.t20).foregroundStyle(Palette.text).submitLabel(.done)
                        .accessibilityLabel("Exercise \(index + 1) name")
                    Text((LiftTable.muscles(for: exercise.name, choices: model.training.settings.lifts ?? [:]).first ?? "Exercise") + dot + count(exercise.sets.count, "set"))
                        .type(.t14).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                RoundButton(icon: .trash, label: "Remove imported exercise \(index + 1)", flat: true) { removeExercise(exercise.id) }
            }
            HStack(spacing: Space.s2) {
                ForEach(["Set", unit.rawValue, "Reps", "RIR"], id: \.self) { Text($0).frame(maxWidth: Size.cell, alignment: .leading) }
                Color.clear.frame(width: Size.control, height: 0)
            }
            .type(.t12).foregroundStyle(Palette.muted)
            .padding(.top, Space.s4)
            VStack(spacing: Space.s2) {
                ForEach(Array(exercise.sets.enumerated()), id: \.element.id) { at, set in
                    HStack(spacing: Space.s2) {
                        Text("\(at + 1)").type(.t16).monospacedDigit().foregroundStyle(Palette.text)
                            .frame(maxWidth: Size.cell, minHeight: Size.control).raised(.control, .inner)
                        number(set.weight.map { TrainingSet.display(kg: set.unit == .lb ? $0 / Limits.poundsPerKilogram : $0, unit: unit) }, "weight", index, at, decimal: true) { value in
                            edit(exercise.id) { $0.sets[at].weight = value; $0.sets[at].unit = unit }
                        }
                        number(set.reps.map { $0.formatted() }, "reps", index, at) { value in edit(exercise.id) { $0.sets[at].reps = value } }
                        number(set.rir.map { $0.formatted() }, "rir", index, at) { value in edit(exercise.id) { $0.sets[at].rir = value } }
                        RoundButton(icon: .close, label: "Remove exercise \(index + 1) set \(at + 1)", flat: true) { removeSet(exercise.id, set) }
                    }
                }
            }
            .padding(.top, Space.s2)
        }
        .pad()
        .raised()
    }

    private func number(_ shown: String?, _ field: String, _ index: Int, _ at: Int, decimal: Bool = false, _ save: @escaping (Double?) -> Void) -> some View {
        NumberCell(shown: shown ?? "", label: "\(field), exercise \(index + 1) set \(at + 1)", decimal: decimal, save: save)
            .id("\(field)\(unit.rawValue)")
            .frame(maxWidth: Size.cell)
    }

    private func edit(_ id: String, _ change: (inout AiWorkout.Item) -> Void) {
        guard let index = draft?.exercises.firstIndex(where: { $0.id == id }) else { return }
        change(&draft!.exercises[index])
        error = ""
    }

    // Removing a set or an exercise from the draft is one tap, taken back with Undo while the draft is still open.
    private func removeSet(_ id: String, _ set: AiWorkout.AiSet) {
        guard let at = draft?.exercises.first(where: { $0.id == id })?.sets.firstIndex(of: set) else { return }
        edit(id) { $0.sets.remove(at: at) }
        let open = open
        model.show("Set removed.") {
            guard open.on, draft?.exercises.contains(where: { $0.id == id }) == true else { return false }
            edit(id) { $0.sets.insert(set, at: min(at, $0.sets.count)) }
            return true
        }
    }

    private func removeExercise(_ id: String) {
        guard let index = draft?.exercises.firstIndex(where: { $0.id == id }), let exercise = draft?.exercises[index] else { return }
        draft?.exercises.remove(at: index)
        let open = open
        model.show("Exercise removed.") {
            guard open.on, draft != nil else { return false }
            draft?.exercises.insert(exercise, at: min(index, draft?.exercises.count ?? 0))
            return true
        }
    }

    /// The picked photo's bytes and type; only the types Gemini reads, up to its size.
    private func pick() async {
        error = ""
        guard let item else { return }
        let type = item.supportedContentTypes.compactMap(\.preferredMIMEType).first { AiWorkout.pictureTypes.contains($0) }
        guard let type, let data = try? await item.loadTransferable(type: Data.self), !data.isEmpty,
              data.count <= AiWorkout.maxPictureBytes else {
            picture = nil
            error = "Choose a JPG, PNG, WebP or HEIC image up to \(AiWorkout.maxPictureMB) MB."
            return
        }
        picture = (data, type)
    }

    private func read() {
        guard let picture, !busy else { return }
        error = ""
        let (key, unit) = (key.trimmingCharacters(in: .whitespaces), unit)
        request = Task {
            defer { if !Task.isCancelled { request = nil } }
            do {
                let workout = try await Self.extract(picture.data, picture.type, key: key, unit: unit)
                guard !Task.isCancelled else { return }
                (draft, self.key, self.picture, item) = (workout, "", nil, nil)
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? LocalizedError)?.errorDescription ?? "Could not read this image. Try again."
            }
        }
    }

    private func save() {
        do {
            guard let split = try draft?.split() else { return }
            if let taken = model.splitNameTaken(split.name) { error = taken; return }
            model.update { $0.splits.append(split) }
            close()
            model.open(.split(split.id))
            model.show("Split imported")
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Could not save this split. Try again."
        }
    }

    /// Asks Gemini to read the picture (60 s at most); its refusals say why.
    private static func extract(_ data: Data, _ type: String, key: String, unit: TrackCore.Settings.Unit) async throws -> AiWorkout {
        var request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(AiWorkout.model):generateContent")!,
                                 timeoutInterval: readFor)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        let body: [String: Any] = [
            "contents": [["parts": [["inlineData": ["mimeType": type, "data": data.base64EncodedString()]], ["text": AiWorkout.prompt(unit)]]]],
            // Thinking counts against the tokens too, so a long think can cut the answer short as well.
            "generationConfig": ["temperature": AiWorkout.temperature, "responseMimeType": "application/json", "maxOutputTokens": AiWorkout.maxTokens],
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let reply: (Data, URLResponse)
        do { reply = try await URLSession.shared.data(for: request) } catch let failure as URLError {
            throw TrainingError.problem(failure.code == .timedOut ? "Reading took too long. Try again with a smaller picture."
                                        : "Could not connect to Gemini. Check your connection and try again.")
        }
        let status = (reply.1 as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            // Gemini says why it refused (a bad key, the image, the request); show that rather than a guess.
            let reason = ((try? JSONSerialization.jsonObject(with: reply.0)) as? [String: Any]).flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
            throw TrainingError.problem(status == 429 ? "Gemini quota reached. Try again later."
                : status == 400 || status == 403 ? reason.map { "Gemini could not accept this request: \($0)" } ?? "Gemini could not accept this request. Check your API key and image."
                : "Gemini is unavailable. Please try again later.")
        }
        return try AiWorkout.answer(reply.0, unit: unit)
    }

    private static let readFor: TimeInterval = 60

    final class Open { var on = true }
}

/// A number typed as text (so "62." and an empty field stay as typed), saved as its number.
private struct NumberCell: View {
    let shown: String
    let label: String
    let decimal: Bool
    let save: (Double?) -> Void
    @State private var text = ""

    var body: some View {
        TextField("—", text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            .type(.t16).monospacedDigit().foregroundStyle(Palette.text)
            .frame(minHeight: Size.control)
            .sunk()
            .accessibilityLabel(label)
            .onAppear { text = shown }
            .onChange(of: text) { if text != shown { save(text.isEmpty ? nil : Double(text.replacingOccurrences(of: ",", with: "."))) } }
    }
}
