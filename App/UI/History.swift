import SwiftUI
import TrackCore

/// History (the PWA's): the filter button (a From–To range), the search, the month's calendar (tap a day to see only
/// it), then the workouts newest first, twenty at a time. Tap one for the workout.
struct HistoryScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.tabTraining) private var training
    @State private var query = ""
    @State private var from = ""
    @State private var to = ""
    @State private var datesOpen = false
    @State private var shown = Self.page
    @State private var month = HistoryCalendar.monthStart(.now)
    private static let page = 20

    var body: some View {
        // Kept until the workouts or the search change: History stays alive behind the other tabs, and every set
        // logged would otherwise sort the whole history again.
        let results = model.derived("history", of: training.sessions, at: [query, from, to]) { $0.filtered(query: query, from: from, to: to) }
        let filtering = !query.trimmingCharacters(in: .whitespaces).isEmpty || !from.isEmpty || !to.isEmpty
        TabPage {
            TabHead(title: "History") {
                RoundButton(icon: .filter, label: datesOpen ? "Hide date range" : "Filter by date") { Motion.tap { datesOpen.toggle() } }
            }
            Field(placeholder: "Search", text: $query, label: "Search workouts or exercises", icon: .search)
                .padding(.top, Space.s4)
            if datesOpen {
                HStack(alignment: .top, spacing: Space.s3) {
                    DateField(label: "From", key: $from, range: Date.distantPast...(dayStart(to) ?? .now))
                    DateField(label: "To", key: $to, range: (dayStart(from) ?? .distantPast)...Date.now)
                }
                .padding(.top, Space.s3)
            }
            // While a search is typed, its results take the calendar's place: under it they sat behind the keyboard.
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                HistoryCalendar(month: $month, from: $from, to: $to, trained: model.derived("trained days", of: training.sessions) { HistoryCalendar.trainedDays($0) })
                    .padding(.top, Space.s3)
                recapCard(training.sessions)
            }
            list(results, filtering: filtering, unit: training.settings.unit).padding(.top, Space.s6)
        }
        .sensoryFeedback(.selection, trigger: from + to)
        .onChange(of: query + from + to) { shown = Self.page }
    }

    /// The month shown, once it has ended: "{Month} recap", its workouts and new bests; tap for the recap.
    @ViewBuilder private func recapCard(_ sessions: [Session]) -> some View {
        let parts = Calendars.local.dateComponents([.year, .month], from: month)
        if let year = parts.year, let number = parts.month,
           let recap = model.derived("month recap", of: sessions, at: [year, number]) { $0.monthRecap(year: year, month: number) } {
            Button { model.open(.recap(year: year, month: number)) } label: {
                titled("\(month.formatted(.dateTime.month(.wide))) recap", count(recap.workouts, "workout") + dot + count(recap.bests.count, "new best")) {
                    Icon.next.image(IconSize.medium).foregroundStyle(Palette.muted)
                }
            }
            .buttonStyle(RowStyle())
            .raised()
            .padding(.top, Space.s3)
        }
    }

    private func list(_ results: [Session], filtering: Bool, unit: TrackCore.Settings.Unit) -> some View {
        // Keyed by place too: a new search or day swaps the rows (out, then in), never gliding them past each other.
        let rows = results.prefix(shown).enumerated().map { (key: $1.id + "\u{0}" + String($0), session: $1) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s3) {
                Text(filtering ? count(results.count, "result") : "Recent").type(.t20).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if filtering {
                    Button("Clear") { Motion.tap { query = ""; from = ""; to = "" } }.buttonStyle(SecondaryStyle(hug: true))
                }
            }
            .frame(minHeight: Size.control)
            if results.isEmpty {
                Text(model.derived("any finished", of: training.sessions) { $0.finished.isEmpty } ? "Finish a workout and it shows up here." : "No workouts match. Try another name or date.")
                    .type(.t14).foregroundStyle(Palette.muted).padding(.top, Space.s2)
            } else {
                LazyVStack(spacing: Space.s3) {
                    ForEach(rows, id: \.key) { item in
                        Button { model.open(.session(item.session.id)) } label: { HistoryRow(session: item.session, unit: unit) }
                            .buttonStyle(CardStyle())
                            .readies { model.ready(.session(item.session.id)) }
                            .transition(.swap)
                    }
                }
                .padding(.top, Space.s2)
                if results.count > shown {
                    Button("Show more") { Motion.tap { shown += Self.page } }.buttonStyle(SecondaryStyle()).padding(.top, Space.s3)
                }
            }
        }
        // Typing a search or tapping a day changes the rows without a tap of ours: they still swap.
        .motion(on: rows.map(\.key), !Motion.still)
    }
}

/// From or To: the day as the app writes dates ("Oct 24, 2026", or "Any day") on a SUNK field; tap it for a calendar
/// on a sheet (choosing a day closes it).
private struct DateField: View {
    @Environment(AppModel.self) private var model
    let label: String
    @Binding var key: String
    let range: ClosedRange<Date>

    var body: some View {
        let day = dayStart(key)
        VStack(alignment: .leading, spacing: Space.s2) {
            Text(label).type(.t14).foregroundStyle(Palette.muted)
            Button { model.present(DateSheet(label: label, key: $key, range: range)) } label: {
                Text(day?.formatted(.gregorian.month(.abbreviated).day().year()) ?? "Any day")
                    .type(.t16).fontWeight(.regular).foregroundStyle(day == nil ? Palette.muted : Palette.text).lineLimit(1)
                    .padding(.horizontal, Space.s3)
                    .frame(maxWidth: .infinity, minHeight: Size.control, alignment: .leading)
                    .sunk()
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label), \(day?.formatted(.gregorian.month(.wide).day().year()) ?? "any day")")
        }
        .frame(maxWidth: .infinity)
    }
}

/// The calendar for a From or To day: History's own month (iOS's graphical picker was another look, Sunday first, and
/// the slowest sheet to open, 71-83 ms), the day picked under the title, nothing under the month (owner). Choosing a
/// day closes it; the picked day again empties it (Any day), as History's calendar does.
struct DateSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.closeSheet) private var close
    let label: String
    @Binding var key: String
    let range: ClosedRange<Date>
    @State private var month: Date?

    var body: some View {
        let today = Date()
        let picked = dayStart(key)
        SheetFrame(title: label, subtitle: picked?.formatted(.gregorian.weekday(.abbreviated).month(.abbreviated).day().year()) ?? "Any day") {
            MonthGrid(month: Binding(get: { month ?? HistoryCalendar.monthStart(picked ?? min(today, range.upperBound)) }, set: { month = $0 }),
                      range: range, trained: model.derived("trained days") { HistoryCalendar.trainedDays($0) }, bench: label,
                      picked: { $0 == key }) { choose($0 == key ? "" : $0) }
                .padding(.top, Space.s4)
        }
    }

    private func choose(_ day: String) {
        key = day
        close()
    }
}

/// A workout in the list: its date tile (month over the day, so rows a month apart differ), its name over time · sets · volume.
private struct HistoryRow: View {
    let session: Session
    let unit: TrackCore.Settings.Unit

    var body: some View {
        let date = Date(timeIntervalSince1970: Double(session.finishedAt ?? session.startedAt) / 1000)
        HStack(spacing: Space.s3) {
            VStack(spacing: 0) {
                Text(date.formatted(.gregorian.month(.abbreviated))).type(.t12).foregroundStyle(Palette.muted)
                Text(date.formatted(.gregorian.day())).type(.t16).monospacedDigit().foregroundStyle(Palette.text)
            }
            .frame(width: Size.tile, height: Size.tile)
            .raised(.control, .inner)
            // VoiceOver read the tile as "Oct, 26"; it says the whole date instead.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(date.formatted(.gregorian.weekday(.wide).month(.wide).day()))
            VStack(alignment: .leading, spacing: 0) {
                Text(session.name).type(.t16).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                Text("\(session.minutes) min" + dot + count(session.loggedCount, "set") + dot + "\(weight(session.volume, unit)) \(unit.rawValue)")
                    .type(.t14).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Icon.next.image(IconSize.medium).foregroundStyle(Palette.muted)
        }
        .pad()
        .raised()
        .contentShape(Rectangle())
    }
}

/// The training calendar: a month (MonthGrid) on its card. Tap a day to see only it; again, all.
struct HistoryCalendar: View {
    @Binding var month: Date
    @Binding var from: String
    @Binding var to: String
    /// The days with a finished workout ("2026-10-25").
    let trained: Set<String>

    var body: some View {
        // A day still ahead has nothing to show.
        MonthGrid(month: $month, range: Date.distantPast...Date(), trained: trained, bench: "History", picked: { from == $0 && to == $0 }) { key in
            let again = from == key && to == key
            from = again ? "" : key; to = again ? "" : key
        }
        .pad()
        .raised()
    }

    static func monthStart(_ date: Date) -> Date { Calendars.local.dateInterval(of: .month, for: date)?.start ?? date }
    /// The days with a finished workout, for the dots.
    static func trainedDays(_ sessions: [Session]) -> Set<String> { Set(sessions.finished.compactMap { $0.finishedAt.map { dayKey($0) } }) }
}

/// A month over a Monday-first grid with the neighbouring months' days greyed, shared by History's calendar and the
/// date sheet. Today sits on a raised tile in green; a dot under a day means you trained; the picked day is washed
/// green. Days outside `range` are greyed and take no tap, and the arrows stop at its months.
struct MonthGrid: View {
    @Environment(\.shown) private var shown
    @Binding var month: Date
    let range: ClosedRange<Date>
    let trained: Set<String>
    /// Its name for the motion check's moves (MonthGrid.bench): "History", or the date sheet's label.
    let bench: String
    let picked: (String) -> Bool
    let choose: (String) -> Void

    /// The motion check's moves, as the taps that make them: an arrow, or the month's `day` (1 is never ahead).
    enum BenchMove { case month(Int), day(Int) }
    static let benched = Notification.Name("MonthGrid.benched")
    static func bench(_ name: String, _ move: BenchMove) { NotificationCenter.default.post(name: benched, object: (name, move)) }

    var body: some View {
        let calendar = Calendars.local
        let today = dayKey(nowMillis())
        let lead = (calendar.component(.weekday, from: month) + 5) % 7
        let length = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let start = calendar.date(byAdding: .day, value: -lead, to: month) ?? month
        let columns = calendar.weekdaySymbols.count
        VStack(alignment: .leading, spacing: Space.s2) {
            HStack(spacing: Space.s2) {
                Text(month.formatted(.gregorian.month(.wide).year())).type(.t16).foregroundStyle(Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                RoundButton(icon: .back, label: "Previous month", size: IconSize.medium, flat: true) { step(-1) }
                    .disabled(month <= HistoryCalendar.monthStart(range.lowerBound))
                RoundButton(icon: .next, label: "Next month", size: IconSize.medium, flat: true) { step(1) }
                    .disabled(month >= HistoryCalendar.monthStart(range.upperBound))
            }
            Cells(columns: columns) {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { _, letter in
                    Text(letter).type(.t12).foregroundStyle(Palette.muted)
                }
            }
            .accessibilityHidden(true)
            Cells(columns: columns, rowSpacing: Space.s1) {
                ForEach(0..<(lead + length + 6) / 7 * 7, id: \.self) { offset in
                    let date = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                    let key = dayKey(millis(date))
                    let on = picked(key)
                    let isToday = key == today
                    let open = Self.allows(range, date)
                    let inMonth = calendar.isDate(date, equalTo: month, toGranularity: .month)
                    Button {
                        if open { choose(key) }
                    } label: {
                        VStack(spacing: Space.s1) {
                            Text(date.formatted(.gregorian.day())).type(.t14).fontWeight(isToday ? .bold : nil).monospacedDigit()
                                .foregroundStyle(!inMonth || !open ? Palette.faint : isToday ? Palette.accent : Palette.text)
                            Circle().fill(trained.contains(key) ? Palette.accent : .clear).frame(width: Size.dot, height: Size.dot)
                        }
                        .frame(width: Size.tile, height: Size.tile)
                        .background { if on { Corner.inner.shape.fill(Palette.greenPick) } }
                        .modifier(TodayTile(on: isToday && !on))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(date.formatted(.gregorian.month(.wide).day()) + (trained.contains(key) ? ", trained" : ""))
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityRemoveTraits(open ? [] : .isButton) // a day outside the range does nothing on tap
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: Self.benched)) { note in
            guard shown, let (name, move) = note.object as? (String, BenchMove), name == bench else { return }
            switch move {
            case .month(let months): step(months)
            case .day(let day):
                guard let date = Calendars.local.date(byAdding: .day, value: day - 1, to: month), Self.allows(range, date) else { return }
                choose(dayKey(millis(date)))
            }
        }
    }

    /// The day (its start) is in `range`: from the lower bound's day through the upper bound.
    static func allows(_ range: ClosedRange<Date>, _ date: Date) -> Bool {
        date >= Calendars.local.startOfDay(for: range.lowerBound) && date <= range.upperBound
    }

    private func step(_ months: Int) {
        month = Calendars.local.date(byAdding: .month, value: months, to: month) ?? month
    }
}

/// Today's day on the raised control tile.
private struct TodayTile: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.raised(.control, .inner) } else { content }
    }
}

/// "2026-10-24" as the start of that day.
private func dayStart(_ key: String) -> Date? {
    let parts = key.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return Calendars.local.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
}
