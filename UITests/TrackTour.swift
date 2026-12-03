import XCTest

/// The PWA's tour, step for step: the same screens in the same order with the same "NN-name" shots
/// (side-session-notes match/pwa), on the demo seed. It doesn't stop on something missing: it prints
/// "TOUR missing: …" and carries on, so one run shows everything, then fails if anything was missing.
final class TrackTour: XCTestCase {
    private let app = XCUIApplication()
    private var missing: [String] = []

    override func setUp() {
        continueAfterFailure = true
        launch(ProcessInfo.processInfo.environment["TRACK_SEED"])
    }

    override func tearDown() { XCTAssertEqual(missing, [], "steps the tour couldn't do") }

    func testTour() {
        snap("01-home")
        tap(button("label == 'New split'"), "New split"); snap("02-new-split", after: 0.8); dismissSheet()
        tap(button("label == 'Arrange splits'"), "Arrange"); snap("03-arrange", after: 0.6)
        tap(button("label == 'Done arranging splits'"), "Done arranging")
        button("label BEGINSWITH 'Upper'").swipeLeft(); snap("04-split-swipe", after: 0.6)
        tap(button("label == 'Delete Upper'"), "Delete Upper"); snap("05-delete-split-ask", after: 0.8)
        tap(button("label == 'Delete split'"), "Delete split"); snap("06-split-undo", after: 0.6)
        tap(button("label == 'Undo'"), "Undo")
        tap(button("label BEGINSWITH 'Full body' AND NOT (label CONTAINS 'Start')"), "Full body split"); snap("07-split", after: 1)
        tap(button("label == 'Edit'"), "Edit"); snap("08-split-edit", after: 0.6)
        tap(button("label == 'Done'"), "Done editing"); back("split")

        tap(button("label == 'Start workout'"), "Start workout"); snap("09-workout", after: 1)
        tap(button("label == 'Reps in reserve, Set 1'"), "set 1 RIR"); snap("10-keyboard", after: 0.8)
        tap(button("label == 'Reps in reserve, Set 3'"), "set 3 RIR"); snap("10b-keyboard-last-set", after: 0.8)
        app.swipeUp(); snap("10c-keyboard-page-end", after: 0.8); app.swipeDown()
        tap(button("label == 'Reps in reserve, Set 1'"), "set 1 RIR again")
        app.typeKeys("0"); allowNotificationsIfAsked()
        tap(button("label == 'Done'"), "keyboard Done")
        tap(button("label BEGINSWITH 'Mark ' AND label ENDSWITH ' done'"), "tick set 1"); snap("11-rest", after: 0.8)
        button("label BEGINSWITH 'Mark ' AND label ENDSWITH ' done'", 1).swipeLeft(); snap("12-set-swipe", after: 0.6)
        tap(button("label BEGINSWITH 'Delete '"), "remove set 3"); snap("13-set-undo", after: 0.6)
        tap(button("label ENDSWITH ': workout options'"), "workout options"); snap("14-workout-options", after: 0.8)
        tap(button("label == 'Discard workout'"), "Discard workout"); snap("15-discard-ask", after: 0.8)
        tap(button("label == 'Cancel'"), "Cancel discard")
        tap(button("label ENDSWITH ' options' AND NOT (label CONTAINS 'workout')"), "exercise options"); snap("16-exercise-options", after: 0.8)
        dismissSheet()
        app.swipeUp(); app.swipeUp()
        tap(button("label == 'Add exercise'"), "Add exercise"); snap("17-picker", after: 1)
        tap(app.textFields.matching(NSPredicate(format: "placeholderValue == 'Search'")).firstMatch, "search")
        app.typeText("Overhead Press")
        tap(button("label == 'Add Overhead Press'"), "Add Overhead Press"); snap("18-picker-added", after: 0.8)
        dismissSheet(); app.swipeDown(); app.swipeDown()
        tap(button("label == 'Finish workout'"), "Finish early"); snap("19-problem-toast", after: 0.5)
        tickEverySet(); snap("20-all-ticked", after: 1)
        tap(button("label == 'Finish workout'"), "Finish"); snap("21-complete", after: 1.5)
        tap(button("label == 'Continue'"), "Continue"); snap("22-home-after", after: 1)

        tap(button("label == 'History'"), "History"); snap("23-history", after: 0.8)
        tap(button("label == 'Filter by date'"), "Filter by date"); snap("24-history-filter", after: 0.6)
        tap(button("label == 'Hide date range'"), "Hide date range")
        app.swipeUp(); snap("25-history-scrolled"); app.swipeDown()
        tap(button("label CONTAINS 'Full body' AND label CONTAINS '15 sets'"), "a past workout"); snap("26-session", after: 1)
        tap(button("label BEGINSWITH 'Bench Press'"), "open Bench Press"); snap("27-session-open", after: 0.6)
        tap(button("label == 'Workout options'"), "session options"); snap("28-session-options", after: 0.8)
        tap(button("label == 'Delete workout'"), "Delete workout"); snap("29-session-delete-ask", after: 0.8)
        tap(button("label == 'Cancel'"), "Cancel delete")
        app.swipeUp(); app.swipeUp(); Thread.sleep(forTimeInterval: 1) // a tap while it still glides only stops it
        tap(button("label == 'Note'"), "Note")
        let note = app.textFields.matching(NSPredicate(format: "placeholderValue == 'How did it go?'")).firstMatch
        if note.waitForExistence(timeout: 2) { note.typeText("Felt strong") } else { missing.append("note field"); print("TOUR missing: note field") }
        snap("30-session-note", after: 0.6)
        tap(button("label == 'Done'"), "note Done"); snap("31-done-toast", after: 0.4); back("session")

        tap(button("label == 'Progress'"), "Progress"); snap("32-progress", after: 0.8)
        app.swipeUp(); snap("33-progress-scrolled"); app.swipeDown()
        tap(button("label ENDSWITH 'How XP works'"), "Level"); snap("34-xp-sheet", after: 0.8); dismissSheet()
        tap(button("label BEGINSWITH 'Badges'"), "Badges"); snap("35-achievements", after: 0.8); dismissSheet()
        let lift = button("label BEGINSWITH 'Bench Press'")
        if !lift.isHittable { app.swipeUp() }
        tap(lift, "a lift"); snap("36-lift", after: 1)
        // The swipe back (Pages): Progress again, not the lift.
        app.swipeRight(); snap("36b-swiped-back", after: 0.8)

        tap(button("label == 'Rank'"), "Rank"); snap("37-rank", after: 0.8)
        tap(button("label BEGINSWITH 'Chest'"), "Chest"); snap("38-rank-open", after: 0.6)
        tap(button("label BEGINSWITH 'Bodyweight '"), "Bodyweight"); snap("39-bodyweight", after: 0.8); dismissSheet()
        tap(button("label ENDSWITH 'choose where it counts'"), "counts for"); snap("40-counts-for", after: 0.8); dismissSheet()
        tap(button("label == 'Share your rank'"), "Share rank"); snap("41-share", after: 1); dismissSheet()

        tap(button("label == 'Home'"), "Home")
        tap(button("label == 'Settings'"), "Settings"); snap("42-settings", after: 0.8)
        tap(button("label BEGINSWITH 'Rest timer'"), "Rest timer"); snap("43-rest-timer", after: 0.8)
        tap(button("label BEGINSWITH 'Custom'"), "Custom rest"); snap("44-custom-rest", after: 0.8); dismissSheet()
        tap(button("label == 'Data'"), "Data"); snap("45-settings-data", after: 0.6)
        tap(button("label BEGINSWITH 'AI import'"), "AI import"); snap("46-ai-import", after: 0.8); dismissSheet()
        tap(button("label BEGINSWITH 'Import history'"), "Import history"); snap("47-import-history", after: 0.8); dismissSheet()
        tap(button("label BEGINSWITH 'Remove workouts from'"), "From Strong remove"); snap("48-remove-imported-ask", after: 0.8)
        tap(button("label == 'Cancel'"), "Cancel remove")
        // 49 is the PWA's Account tab: web only (no account on iOS).
        tap(button("label == 'About'"), "About"); snap("50-settings-about", after: 0.6)
        tap(button("label BEGINSWITH 'Privacy'"), "Privacy"); snap("51-privacy", after: 0.8); dismissSheet()
        tap(button("label BEGINSWITH 'Motion'"), "Motion"); snap("52-motion", after: 0.8); dismissSheet()
        tap(button("label == 'Back'"), "Settings back")

        tap(button("label == 'History'"), "History")
        tap(button("label == 'Previous month'"), "Previous month"); snap("53-history-month", after: 0.6)
        tap(button("label CONTAINS ' recap'"), "month recap"); snap("54-recap", after: 1)
        app.swipeUp(); snap("55-recap-scrolled"); app.swipeDown()
        tap(button("label == 'Share recap'"), "Share recap"); snap("56-recap-share", after: 1); dismissSheet()
        tap(button("label == 'Back'"), "recap back")

        tap(button("label == 'Home'"), "Home")
        tap(button("label == 'Start workout'"), "Start Upper")
        tap(button("label BEGINSWITH 'Why this target'"), "why target"); snap("57-why-target", after: 0.8); dismissSheet()
        tap(button("label == 'Mark Set 1 done'"), "tick, grey target"); snap("71-cue-hint", after: 0.6) // targets: sets 1-2 only
        button("label == 'Set 1 done'").swipeLeft(); tap(button("label == 'Delete Set 1'"), "delete set 1"); tap(button("label == 'Add set'"), "Add set")
        tap(button("label ENDSWITH ' options' AND NOT (label CONTAINS 'workout')"), "exercise options")
        tap(button("label BEGINSWITH 'Swap exercise'"), "Swap exercise"); snap("58-swap-picker", after: 1)
        tap(button("label == 'Use Barbell bench press'"), "Use Barbell bench press"); snap("59-swap-undo", after: 0.6)
        tap(button("label CONTAINS 'Lat pulldown'"), "open Lat pulldown")
        tap(button("label == 'Lat pulldown options'"), "Lat pulldown options")
        tap(button("label BEGINSWITH 'Swap exercise'"), "Swap exercise")
        tap(button("label == 'Always'"), "Always")
        tap(button("label == 'Use Cable close-grip lat pulldown'"), "Use Cable close-grip"); snap("60-swap-always-ask", after: 0.8)
        tap(button("label == 'Cancel'"), "Cancel swap")
        tap(button("label ENDSWITH ': workout options'"), "workout options")
        tap(button("label BEGINSWITH 'Rename workout'"), "Rename workout"); snap("61-rename-workout", after: 0.8); dismissSheet()

        // An empty field asks for itself (no toast); toasts sit at the top while typing. Barbell bench press, swapped
        // in, has no targets; Lat pulldown has; a Pull-up is the body alone.
        tap(button("label BEGINSWITH '1, Barbell bench press'"), "open Barbell bench press")
        tap(button("label == 'Mark Set 1 done'"), "tick, both empty"); snap("66-cue-both", after: 0.6)
        tap(button("label == 'Reps, Set 1'"), "set 1 reps"); app.typeKeys("8")
        tap(button("label == 'Mark Set 1 done'"), "tick, kg empty"); snap("67-cue-kg", after: 0.6)
        app.typeKeys("60"); tap(button("label == 'Mark Set 1 done'"), "tick set 1")
        tap(button("label == 'kg, Set 2'"), "set 2 kg"); app.typeKeys("60")
        tap(button("label == 'Mark Set 2 done'"), "tick, reps empty"); snap("68-cue-reps", after: 0.6)
        tap(button("label == 'kg, Set 3'"), "set 3 kg"); app.typeKeys("9999")
        tap(button("label == 'Reps, Set 3'"), "set 3 reps"); app.typeKeys("5")
        tap(button("label == 'Mark Set 3 done'"), "tick, out of range"); snap("69-out-of-range", after: 0.6)
        button("label == 'Mark Set 2 done'").swipeLeft()
        tap(button("label == 'Delete Set 2'"), "delete set 2 while typing"); snap("70a-replace-top", after: 0.1); snap("70-undo-typing", after: 0.5)
        tap(button("label == 'Done'"), "keyboard Done")
        app.swipeUp(); app.swipeUp()
        tap(button("label == 'Add exercise'"), "Add exercise")
        tap(app.textFields.matching(NSPredicate(format: "placeholderValue == 'Search'")).firstMatch, "search")
        app.typeText("Pull-up")
        tap(button("label == 'Add Pull-up'"), "Add Pull-up"); dismissSheet()
        tap(button("label CONTAINS ', Pull-up, '"), "open Pull-up")
        tap(button("label == 'Mark Set 1 done'"), "tick, bodyweight"); snap("72-cue-bodyweight", after: 0.6); app.typeKeys("5000"); tap(button("label == 'Mark Set 1 done'"), "tick, scrolled out of range"); snap("72b-top-scrolled", after: 0.6)
        tap(button("label == 'Done'"), "keyboard Done")
        tap(button("label == 'Pull-up options'"), "Pull-up options")
        tap(button("label BEGINSWITH 'Remove last set'"), "Remove last set"); snap("73-toast-over-sheet", after: 0.6); dismissSheet()

        var seed = (try? JSONSerialization.jsonObject(with: Data((ProcessInfo.processInfo.environment["TRACK_SEED"] ?? "{}").utf8))) as? [String: Any] ?? [:]
        seed["splits"] = []; seed["sessions"] = []; seed["active"] = NSNull(); seed["restUntil"] = NSNull()
        app.terminate(); launch(String(data: try! JSONSerialization.data(withJSONObject: seed), encoding: .utf8))
        snap("62-empty-home", after: 1)
        for (tab, name) in [("History", "63-empty-history"), ("Progress", "64-empty-progress"), ("Rank", "65-empty-rank")] {
            tap(button("label == '\(tab)'"), tab); snap(name, after: 0.8)
        }
    }

    private func launch(_ seed: String?) {
        app.launchArguments = ["-dryRun"]
        app.launchEnvironment["TRACK_SEED"] = seed
        app.launch()
    }

    private func button(_ format: String, _ index: Int = 0) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: format)).element(boundBy: index)
    }

    /// Ticks every set, as Finish needs (test data only): the next exercise opens as one finishes.
    private func tickEverySet() {
        let mark = button("label BEGINSWITH 'Mark ' AND label ENDSWITH ' done'")
        for _ in 0..<60 {
            guard mark.waitForExistence(timeout: 1) else { return }
            if !mark.isHittable { app.swipeUp() }
            mark.tap()
        }
        missing.append("tick every set"); print("TOUR missing: tick every set")
    }

    /// Back from a page: its title bar scrolls with it, so up to the top first.
    private func back(_ page: String) {
        app.swipeDown(); app.swipeDown()
        tap(button("label == 'Back'"), "back from \(page)")
    }

    /// The top sheet's close (its X).
    private func dismissSheet() {
        tap(button("label == 'Close'"), "sheet Close")
        Thread.sleep(forTimeInterval: 0.6)
    }

    private func snap(_ name: String, after delay: TimeInterval = 0.5) {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func tap(_ element: XCUIElement, _ what: String) {
        if element.waitForExistence(timeout: 4), !element.isHittable { app.swipeUp() } // below the fold on a small phone
        if element.exists, element.isHittable { element.tap() } else { missing.append(what); print("TOUR missing: \(what)") }
    }
}
