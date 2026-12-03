import Foundation
import Combine

struct Preferences: Codable {
    var temperature = KitchenTemperature()
    var target = TargetKind.oven
    var cooling = 60
    var fahrenheit = Locale.current.measurementSystem == .us
    var clock24 = Locale.current.hourCycle == .zeroToTwentyThree || Locale.current.hourCycle == .oneToTwentyFour
    var hands: [HandsWindow] = []
    var quiet: HandsWindow?
}

struct BakeNote: Codable, Identifiable {
    var bake: Bake
    var stars = 0
    var text = ""
    var photo: Data?
    var oneUse = false
    var id: UUID { bake.id }
}

struct StarterReminder: Codable {
    var minute = 480
    var weekday: Int?
    var zone = TimeZone.current.identifier
}

struct UndoBake: Codable {
    var bake: Bake
    var selected: UUID?
    var count: Int
    var recent: BakeNote?
    var historyRecord: BakeNote?
    var firstCompletion: Date?
    var completionDays: Set<String>
    var milestone: Bool
}

struct KitchenData: Codable {
    var recipes: [Recipe] = []
    var recipeID = Recipe.presets[2].id
    var bakes: [Bake] = []
    var selected: UUID?
    var preferences = Preferences()
    var previews = Previews()
    var hdExportKey: String?
    var seenPaywall = false
    var requestedPermission = false
    var firstCompletion: Date?
    var completionDays: Set<String> = []
    var completed = 0
    var reviewVersion: String?
    var milestone = false
    var recent: BakeNote?
    var history: [BakeNote] = []
    var starter: StarterReminder?
    var undo: UndoBake?
}

@MainActor
final class BakeStore: ObservableObject {
    @Published private(set) var data: KitchenData
    @Published var status: String?
    @Published var notificationStatus: String?

    private let file: URL?
    private let isolated: Bool
    private let storageReadable: Bool
    private var pendingNotifications: Task<Void, Never>?

    init(seed: Bool = Launch.seed) {
        isolated = seed
        if seed {
            file = nil
            storageReadable = true
            data = KitchenData()
        } else {
            let root = URL.applicationSupportDirectory.appending(path: "SourdoughSchedule", directoryHint: .isDirectory)
            let path = root.appending(path: "kitchen.json")
            file = path
            if FileManager.default.fileExists(atPath: path.path) {
                do {
                    data = try JSONDecoder().decode(KitchenData.self, from: Data(contentsOf: path))
                    storageReadable = true
                } catch {
                    data = KitchenData()
                    storageReadable = false
                    status = L.t("error.storage")
                }
            } else {
                data = KitchenData()
                storageReadable = true
            }
        }
    }

    var recipe: Recipe {
        (data.recipes + Recipe.presets).first { $0.id == data.recipeID } ?? Recipe.presets[2]
    }

    var current: Bake? {
        data.bakes.first { $0.id == data.selected } ?? data.bakes.first
    }

    var shareable: Bake? { current ?? data.recent?.bake }

    @discardableResult
    func save(_ update: (inout KitchenData) -> Void) -> Bool {
        guard storageReadable else { status = L.t("error.storage"); return false }
        var next = data
        update(&next)
        do {
            if let file {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            data = next
            return true
        } catch {
            status = L.t("error.storage")
            return false
        }
    }

    func start(_ bake: Bake, entitlement: Entitlement, presetsPreferences: Preferences) throws {
        guard entitlement.allowsBake(activeCount: data.bakes.count),
              entitlement.allowsRecipe(custom: bake.recipe.preset == nil && bake.recipe.id != data.recipeID,
                                       count: 1) else {
            throw PlanError.locked
        }
        guard save({
            $0.bakes.append(bake)
            $0.selected = bake.id
            $0.recipeID = bake.recipe.id
            $0.preferences = presetsPreferences
            $0.undo = nil
        }) else { throw PlanError.storage }
    }

    func select(_ id: UUID) {
        guard data.bakes.contains(where: { $0.id == id }) else { return }
        save { $0.selected = id }
    }

    func saveRecipe(_ recipe: Recipe, entitlement: Entitlement) throws {
        guard entitlement.allowsRecipe(custom: true, count: 2) else { throw PlanError.locked }
        try RecipeCode.validate(recipe)
        if data.recipes.contains(where: { $0.id != recipe.id && RecipeCode.equivalent($0, recipe) }) {
            throw PlanError.duplicate
        }
        guard save({
            if let index = $0.recipes.firstIndex(where: { $0.id == recipe.id }) { $0.recipes[index] = recipe }
            else { $0.recipes.append(recipe) }
            $0.recipeID = recipe.id
        }) else { throw PlanError.storage }
    }

    func complete(_ step: String, bakeID: UUID? = nil, now: Date = .now, align: Bool, pro: Bool,
                  expectedRevision: Int? = nil) {
        guard let original = data.bakes.first(where: { $0.id == (bakeID ?? current?.id) }),
              expectedRevision.map({ $0 == original.revision }) ?? true else { return }
        var changed = original
        guard changed.complete(step, at: now, align: align) else { return }
        if commit(changed, previous: original, at: now, pro: pro) {
            status = L.t(changed.finished ? "status.bake-done" : (align ? "status.shifted" : "status.done"))
        }
    }

    func shift(_ minutes: Int, pro: Bool) {
        guard let original = current else { return }
        var changed = original
        guard changed.shiftUpcoming(by: minutes) else { status = L.t("error.action"); return }
        if commit(changed, previous: original, at: .now, pro: pro) { status = L.t("status.shifted") }
    }

    func resizeCold(_ minutes: Int, now: Date, pro: Bool) {
        guard let original = current else { return }
        var changed = original
        guard changed.resizeCold(to: minutes, now: now) else { status = L.t("error.action"); return }
        if commit(changed, previous: original, at: now, pro: pro) { status = L.t("status.shifted") }
    }

    func discardCurrent(pro: Bool) {
        guard let bake = current else { return }
        if save({ data in
            data.bakes.removeAll { $0.id == bake.id }
            data.selected = data.bakes.first?.id
            data.undo = nil
        }) {
            status = L.t("status.cancelled")
            reconcile(pro: pro)
        }
    }

    func undo(pro: Bool) {
        guard let snapshot = data.undo else { return }
        if save({ next in
            var bake = snapshot.bake
            if let current = next.bakes.first(where: { $0.id == bake.id }) {
                bake.revision = current.revision + 1
                next.bakes.removeAll { $0.id == bake.id }
            } else {
                bake.revision += 2
            }
            next.bakes.append(bake)
            next.selected = snapshot.selected ?? bake.id
            next.completed = snapshot.count
            next.recent = snapshot.recent
            next.history.removeAll { $0.id == bake.id }
            if let old = snapshot.historyRecord { next.history.append(old) }
            next.firstCompletion = snapshot.firstCompletion
            next.completionDays = snapshot.completionDays
            next.milestone = snapshot.milestone
            next.undo = nil
        }) {
            status = L.t("status.undone")
            reconcile(pro: pro)
        }
    }

    func applyTemperature(_ revised: Bake, pro: Bool) -> Bool {
        guard data.previews.allows(.temperature, pro: pro), let old = current,
              old.id == revised.id, revised.revision == old.revision + 1 else { return false }
        return commit(revised, previous: old, at: .now, pro: pro, preview: .temperature)
    }

    func snooze(_ step: String, bakeID: UUID? = nil, now: Date = .now, pro: Bool,
                expectedRevision: Int? = nil) {
        guard var bake = data.bakes.first(where: { $0.id == (bakeID ?? current?.id) }),
              expectedRevision.map({ $0 == bake.revision }) ?? true,
              let index = bake.steps.firstIndex(where: { $0.id == step && $0.doneAt == nil }) else { return }
        let previous = bake
        bake.steps[index].snoozedUntil = KitchenClock.minute(now).addingTimeInterval(660)
        bake.revision += 1
        if commit(bake, previous: previous, at: now, pro: pro) { status = L.t("status.snoozed") }
    }

    func saveNote(_ note: BakeNote, pro: Bool) -> Bool {
        let existing = data.history.first { $0.id == note.id }
        guard pro || existing?.oneUse == true || (data.recent?.id == note.id && data.previews.available(.history)) else {
            return false
        }
        guard (1...5).contains(note.stars), note.text.count <= 1_500, (note.photo?.count ?? 0) <= 2_000_000 else {
            status = L.t("error.note")
            return false
        }
        return save { next in
            var saved = note
            saved.oneUse = existing?.oneUse == true || !pro
            next.history.removeAll { $0.id == note.id }
            next.history.append(saved)
            next.previews.complete(.history, presented: true, pro: pro)
        }
    }

    func requestRemindersIfNeeded(pro: Bool) async {
        guard !isolated, !data.requestedPermission, save({ $0.requestedPermission = true }) else {
            reconcile(pro: pro)
            return
        }
        do { try await BakeNotifications.request() }
        catch { notificationStatus = L.t("notification.failed") }
        reconcile(pro: pro)
    }

    func reconcile(pro: Bool) {
        guard !isolated else { return }
        let previous = pendingNotifications
        previous?.cancel()
        let snapshot = data
        pendingNotifications = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled else { return }
            let result = await BakeNotifications.sync(snapshot, pro: pro)
            if !Task.isCancelled { self?.notificationStatus = result }
        }
    }

    private func commit(_ revised: Bake, previous: Bake, at now: Date, pro: Bool,
                        preview: SampleFeature? = nil) -> Bool {
        let success = save { next in
            next.undo = UndoBake(bake: previous, selected: next.selected, count: next.completed, recent: next.recent,
                                 historyRecord: next.history.first { $0.id == previous.id },
                                 firstCompletion: next.firstCompletion, completionDays: next.completionDays,
                                 milestone: next.milestone)
            if revised.finished {
                next.bakes.removeAll { $0.id == revised.id }
                if next.selected == revised.id { next.selected = next.bakes.first?.id }
                next.firstCompletion = next.firstCompletion ?? now
                let day = revised.calendar.dateComponents([.year, .month, .day], from: now)
                if let year = day.year, let month = day.month, let date = day.day, next.completionDays.count < 3 {
                    next.completionDays.insert("\(year)-\(month)-\(date)")
                }
                next.completed += 1
                let note = BakeNote(bake: revised)
                next.recent = note
                if pro { next.history.append(note) }
                if next.completed == 10 { next.milestone = true }
            } else if let index = next.bakes.firstIndex(where: { $0.id == revised.id }) {
                next.bakes[index] = revised
            }
            if let preview {
                next.previews.complete(preview, presented: true, pro: pro)
                next.preferences.temperature = revised.temperature
            }
        }
        if success { reconcile(pro: pro) }
        return success
    }
}
