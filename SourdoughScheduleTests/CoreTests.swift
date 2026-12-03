import XCTest
import CoreImage
import UIKit
@testable import SourdoughSchedule

final class CoreTests: XCTestCase {
    private let kitchen = KitchenClock.calendar("UTC")

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) throws -> Date {
        try XCTUnwrap(kitchen.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)))
    }

    private func overnight(cooling: Int = 60) throws -> Bake {
        try Planner.build(recipe: Recipe.presets[2], target: date(6, 10), kind: .serve, zone: "UTC",
                          temperature: .init(), cooling: cooling)
    }

    func testBackwardPlanCrossesTwoMidnightsAndOverlapsPreheat() throws {
        let bake = try overnight()
        let runs = Dictionary(uniqueKeysWithValues: bake.steps.map { ($0.id, $0) })
        XCTAssertEqual(bake.oven, try date(6, 9))
        XCTAssertEqual(bake.serve, try date(6, 10))
        XCTAssertEqual(runs["feed"]?.due, try date(4, 21, 30))
        XCTAssertEqual(runs["autolyse"]?.due, try date(5, 8, 50))
        XCTAssertEqual(runs["mix"]?.due, try date(5, 9, 20))
        XCTAssertEqual(runs["fold1"]?.due, try date(5, 9, 50))
        XCTAssertEqual(runs["fold2"]?.due, try date(5, 10, 20))
        XCTAssertEqual(runs["fold3"]?.due, try date(5, 10, 50))
        XCTAssertEqual(runs["bulk"]?.due, try date(5, 15, 20))
        XCTAssertEqual(runs["cold"]?.start, try date(5, 15, 50))
        XCTAssertEqual(runs["preheat"]?.start, try date(6, 7, 30))
        XCTAssertEqual(runs["preheat"]?.end, runs["cold"]?.end)
        XCTAssertEqual(runs["bake"]?.start, try date(6, 8, 15))
        XCTAssertEqual(runs["oven-ready"]?.due, try date(6, 9))
        XCTAssertEqual(runs["cool"]?.due, try date(6, 10))
    }

    func testWeekdayUsesSevenAmFeedingAndColdAcrossMidnight() throws {
        let bake = try Planner.build(recipe: Recipe.presets[1], target: date(6, 7, 45), kind: .oven,
                                     zone: "UTC", temperature: .init(room: 25), cooling: 0)
        XCTAssertEqual(bake.steps.first(where: { $0.id == "feed" })?.start, try date(5, 7))
        XCTAssertEqual(bake.steps.first(where: { $0.id == "mix" })?.start, try date(5, 17, 30))
        XCTAssertEqual(bake.steps.first(where: { $0.id == "cold" })?.start, try date(5, 21, 30))
        XCTAssertEqual(bake.steps.first(where: { $0.id == "cold" })?.end, try date(6, 7))
    }

    func testTemperatureDirectionBoundariesAndDoughOverride() throws {
        let step = try XCTUnwrap(Recipe.presets[2].steps.first { $0.kind == .bulk })
        let cold = try Planner.duration(step, temperature: .init(room: 20), manual: [:])
        let warm = try Planner.duration(step, temperature: .init(room: 24), manual: [:])
        XCTAssertEqual(cold / 60, 428.11, accuracy: 0.02)
        XCTAssertEqual(warm / 60, 302.72, accuracy: 0.03)
        XCTAssertEqual(cold / warm, pow(2, 0.5), accuracy: 0.0001)
        XCTAssertEqual(try Planner.duration(step, temperature: .init(room: 5, dough: 24), manual: [:]), warm)
        for t: Double in [18, 28] {
            XCTAssertNoThrow(try Planner.duration(step, temperature: .init(room: t), manual: [:]))
        }
        for t: Double in [17.99, 28.01] {
            XCTAssertThrowsError(try Planner.duration(step, temperature: .init(room: t), manual: [:]))
            XCTAssertEqual(try Planner.duration(step, temperature: .init(room: t), manual: [step.id: 200]), 12_000)
        }
        XCTAssertEqual(KitchenTemperature.celsius(71.6), 22, accuracy: 0.0001)
    }

    func testTemperatureChangeUsesElapsedProgressAndKeepsFolds() throws {
        var bake = try overnight()
        let initial = bake
        let now = try date(5, 12, 20)
        for step in bake.steps where step.due < now {
            XCTAssertTrue(bake.complete(step.id, at: step.due, align: false))
        }
        try bake.changeTemperature(to: .init(room: 20), at: now)
        XCTAssertEqual(bake.steps.first(where: { $0.id == "bulk" })?.end, try date(5, 15, 54))
        XCTAssertEqual(bake.oven, initial.oven.addingTimeInterval(34 * 60))
        for id in ["mix", "fold1", "fold2", "fold3"] {
            XCTAssertEqual(bake.steps.first { $0.id == id }?.start, initial.steps.first { $0.id == id }?.start)
        }
        try bake.changeTemperature(to: .init(room: 24), at: date(5, 13, 20))
        XCTAssertEqual(bake.segments.count, 3)
        XCTAssertLessThan(bake.oven, initial.oven.addingTimeInterval(34 * 60))
    }

    func testShiftMovesRemainingStepsTogetherAndCanAdvance() throws {
        var bake = try overnight()
        let original = bake
        XCTAssertTrue(bake.shiftUpcoming(by: 20))
        for step in bake.steps {
            let previous = try XCTUnwrap(original.steps.first { $0.id == step.id })
            XCTAssertEqual(step.start.timeIntervalSince(previous.start), 1_200)
            XCTAssertEqual(step.end.timeIntervalSince(previous.end), 1_200)
        }
        XCTAssertEqual(bake.difference, 1_200)
        XCTAssertTrue(bake.shiftUpcoming(by: -30))
        XCTAssertEqual(bake.difference, -600)
    }

    func testAvailabilityAndDST() throws {
        let bake = try overnight()
        let windows = [HandsWindow(start: 360, end: 480), HandsWindow(start: 1020, end: 1320)]
        let early = try date(4, 0)
        XCTAssertTrue(Planner.blocked(bake, now: early, windows: windows).contains { $0.id == "shape" })
        XCTAssertNotNil(Planner.suggestedTarget(for: bake, now: early, windows: []))

        let la = KitchenClock.calendar("America/Los_Angeles")
        let spring = try XCTUnwrap(la.date(from: DateComponents(year: 2026, month: 3, day: 8)))
        let advanced = try XCTUnwrap(KitchenClock.matching(150, on: spring, in: la))
        XCTAssertEqual(la.component(.hour, from: advanced), 3)
        let fall = try XCTUnwrap(la.date(from: DateComponents(year: 2026, month: 11, day: 1)))
        let first = try XCTUnwrap(KitchenClock.matching(90, on: fall, in: la))
        let last = try XCTUnwrap(KitchenClock.matching(90, on: fall, in: la, repeated: .last))
        XCTAssertEqual(last.timeIntervalSince(first), 3600)
    }

    func testRecipeCodeRoundTripAndRejectsInvalidPayloads() throws {
        var recipe = Recipe.presets[2]
        recipe.name = "Sunday loaf"
        let code = try RecipeCode.encode(recipe)
        XCTAssertTrue(code.hasPrefix("SD1:"))
        XCTAssertTrue(RecipeCode.equivalent(recipe, try RecipeCode.decode(code)))
        XCTAssertThrowsError(try RecipeCode.decode("SD2:AAAA"))
        XCTAssertThrowsError(try RecipeCode.decode("SD1:%%%"))
        XCTAssertThrowsError(try RecipeCode.decode("SD1:" + String(repeating: "A", count: 32769)))
        let data = try XCTUnwrap(Data(base64Encoded: String(code.dropFirst(4))))
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["url"] = "https://example.com"
        let disallowed = try JSONSerialization.data(withJSONObject: json)
        XCTAssertThrowsError(try RecipeCode.decode("SD1:" + disallowed.base64EncodedString()))
        recipe.steps[0].anchor = recipe.steps[0].id
        XCTAssertThrowsError(try RecipeCode.encode(recipe))
    }

    @MainActor func testCompletionUndoAndRepeatedNotification() throws {
        let store = BakeStore(seed: true)
        let bake = try overnight()
        try store.start(bake, entitlement: Entitlement(), presetsPreferences: Preferences())
        let first = try XCTUnwrap(bake.next)
        store.complete(first.id, now: first.due, align: true, pro: false, expectedRevision: 0)
        XCTAssertNotNil(store.current?.steps.first { $0.id == first.id }?.doneAt)
        store.complete(first.id, now: first.due, align: true, pro: false, expectedRevision: 0)
        XCTAssertEqual(store.current?.revision, 1)
        store.undo(pro: false)
        XCTAssertEqual(store.current?.steps, bake.steps)
        XCTAssertNil(store.data.undo)
        XCTAssertEqual(store.current?.revision, 2)
    }

    @MainActor func testFreeEntitlementsAndSuccessfulPreviewOnly() throws {
        let free = Entitlement()
        XCTAssertTrue(free.allowsRecipe(custom: false, count: 1))
        XCTAssertFalse(free.allowsRecipe(custom: false, count: 2))
        XCTAssertFalse(free.allowsRecipe(custom: true, count: 1))
        XCTAssertTrue(Entitlement(purchasedPro: true).allowsBake(activeCount: 4))
        let store = BakeStore(seed: true)
        let bake = try overnight()
        try store.start(bake, entitlement: free, presetsPreferences: Preferences())
        XCTAssertThrowsError(try store.start(overnight(), entitlement: free, presetsPreferences: Preferences()))
        XCTAssertThrowsError(try store.saveRecipe(.blank(name: "Homemade"), entitlement: free))

        var previews = Previews()
        XCTAssertFalse(previews.complete(.highResolution, presented: false))
        XCTAssertTrue(previews.available(.highResolution))
        XCTAssertTrue(previews.complete(.highResolution, presented: true))
        XCTAssertFalse(previews.complete(.highResolution, presented: true))
        XCTAssertTrue(previews.available(.history))
        XCTAssertFalse(store.applyTemperature(bake, pro: false))
        XCTAssertTrue(store.data.previews.available(.temperature))
        var revised = bake
        try revised.changeTemperature(to: .init(room: 21), at: date(5, 12))
        XCTAssertTrue(store.applyTemperature(revised, pro: false))
        XCTAssertFalse(store.data.previews.available(.temperature))
        XCTAssertTrue(store.data.previews.available(.history))
    }

    @MainActor func testFreeBakeCanFinishAndMilestoneCanBeShared() throws {
        let store = BakeStore(seed: true)
        for _ in 0..<10 {
            let bake = try overnight()
            try store.start(bake, entitlement: Entitlement(), presetsPreferences: Preferences())
            for step in bake.steps {
                store.complete(step.id, now: step.due, align: false, pro: false)
            }
            XCTAssertNil(store.current)
        }
        XCTAssertEqual(store.data.completed, 10)
        XCTAssertTrue(store.data.milestone)
        XCTAssertTrue(store.data.history.isEmpty)
        XCTAssertNotNil(store.shareable)

        var note = try XCTUnwrap(store.data.recent)
        XCTAssertFalse(store.saveNote(note, pro: false))
        XCTAssertTrue(store.data.previews.available(.history))
        note.stars = 4
        XCTAssertTrue(store.saveNote(note, pro: false))
        XCTAssertFalse(store.data.previews.available(.history))
        XCTAssertEqual(store.data.history.first?.stars, 4)
    }

    @MainActor func testShareDimensionsAndQRCode() throws {
        let url = try ShareMaker.write(bake: overnight(), milestone: false, dates: false, high: false, clock24: true)
        let image = try XCTUnwrap(UIImage(contentsOfFile: url.path)?.cgImage)
        XCTAssertEqual(image.width, 1080)
        XCTAssertEqual(image.height, 1350)
        let detector = try XCTUnwrap(CIDetector(ofType: CIDetectorTypeQRCode, context: nil,
                                                options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]))
        let result = detector.features(in: CIImage(cgImage: image)).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        XCTAssertEqual(result, [ShareMaker.storeLink])
    }

    func testBakerPercentagesAndScale() throws {
        let country = try XCTUnwrap(Recipe.presets.first { $0.preset == "country" })
        let line = try XCTUnwrap(country.bakerLine)
        XCTAssertTrue(line.contains("70%"), line)
        XCTAssertTrue(line.contains("20%"), line)
        XCTAssertTrue(line.contains("2.0%"), line)
        XCTAssertTrue(line.contains("73%"), line)
        XCTAssertTrue(country.ingredientsLine(scale: 2).contains("700"), country.ingredientsLine(scale: 2))
        XCTAssertEqual(Ingredient(name: "强力粉", grams: 1).role, .flour)
        XCTAssertEqual(Ingredient(name: "天然酵母", grams: 1).role, .starter)
        XCTAssertEqual(Ingredient(name: "Sea salt", grams: 1).role, .salt)
        XCTAssertNil(Ingredient(name: "honey", grams: 1).role)
    }
}
