import Foundation

enum TargetKind: String, Codable, CaseIterable { case oven, serve }

struct KitchenTemperature: Codable, Equatable {
    var room = 22.0
    var dough: Double?
    var effective: Double { dough ?? room }
    var canEstimate: Bool { effective.isFinite && (18...28).contains(effective) }

    static func fahrenheit(_ celsius: Double) -> Double { celsius * 1.8 + 32 }
    static func celsius(_ fahrenheit: Double) -> Double { (fahrenheit - 32) / 1.8 }

    static func seconds(minutes: Int, reference: Double, at temperature: Double) -> Double {
        Double(minutes) * 60 * pow(2, (reference - temperature) / 8)
    }
}

struct StepRun: Codable, Equatable, Identifiable {
    var template: StepTemplate
    var start: Date
    var end: Date
    var doneAt: Date?
    var snoozedUntil: Date?
    var id: String { template.id }
    var due: Date { template.kind.isCheck ? end : start }
}

struct TemperatureSegment: Codable, Equatable {
    var start: Date
    var celsius: Double
}

struct Bake: Codable, Equatable, Identifiable {
    var id = UUID()
    var recipe: Recipe
    var target: Date
    var targetKind: TargetKind
    var kitchenZone: String
    var temperature: KitchenTemperature
    var cooling: Int
    var steps: [StepRun]
    var oven: Date
    var revision = 0
    var segments: [TemperatureSegment]
    var manualMinutes: [String: Int] = [:]

    var serve: Date { oven.addingTimeInterval(Double(cooling) * 60) }
    var difference: TimeInterval { (targetKind == .oven ? oven : serve).timeIntervalSince(target) }
    var next: StepRun? { steps.first { $0.doneAt == nil } }
    var calendar: Calendar { KitchenClock.calendar(kitchenZone) }
    var finished: Bool { next == nil }

    mutating func complete(_ id: String, at now: Date, align: Bool) -> Bool {
        guard let index = steps.firstIndex(where: { $0.id == id && $0.doneAt == nil }) else { return false }
        let old = steps[index].due
        if align {
            let originalEnd = steps[index].end
            let delta = KitchenClock.minute(now).timeIntervalSince(old)
            if steps[index].template.kind.isCheck {
                steps[index].end = Swift.max(steps[index].start, old.addingTimeInterval(delta))
            } else {
                steps[index].start = steps[index].start.addingTimeInterval(delta)
                steps[index].end = steps[index].end.addingTimeInterval(delta)
            }
            if steps[index].template.kind == .preheat {
                alignPreheat(at: index, from: originalEnd)
            } else {
                shift(after: index, by: steps[index].due.timeIntervalSince(old), from: old)
            }
        }
        steps[index].doneAt = now
        steps[index].snoozedUntil = nil
        revision += 1
        sort()
        return true
    }

    mutating func shiftUpcoming(by minutes: Int) -> Bool {
        guard minutes != 0, let index = steps.firstIndex(where: { $0.doneAt == nil }) else { return false }
        let delta = Double(minutes) * 60
        let old = steps[index].due
        if steps[index].template.kind.isCheck {
            guard steps[index].end.addingTimeInterval(delta) >= steps[index].start else { return false }
            steps[index].end = steps[index].end.addingTimeInterval(delta)
        } else {
            steps[index].start = steps[index].start.addingTimeInterval(delta)
            steps[index].end = steps[index].end.addingTimeInterval(delta)
        }
        steps[index].snoozedUntil = nil
        if steps[index].template.kind == .preheat {
            alignPreheat(at: index, from: steps[index].end.addingTimeInterval(-delta))
        } else {
            shift(after: index, by: delta, from: old)
        }
        revision += 1
        sort()
        return true
    }

    mutating func resizeCold(to minutes: Int, now: Date) -> Bool {
        guard let index = steps.firstIndex(where: { $0.template.kind == .cold }),
              let range = steps[index].template.range, (range[0]...range[1]).contains(minutes) else { return false }
        let old = steps[index].end
        let revised = steps[index].start.addingTimeInterval(Double(minutes) * 60)
        guard revised >= KitchenClock.minute(now), revised != old,
              steps.first(where: { $0.template.kind == .preheat && $0.doneAt != nil })
                .map({ revised >= $0.end }) ?? true,
              !steps.contains(where: { $0.template.kind == .bake && $0.doneAt != nil }) else { return false }
        let delta = revised.timeIntervalSince(old)
        steps[index].end = revised
        for step in steps.indices where steps[step].doneAt == nil
            && (steps[step].template.kind == .preheat || steps[step].due >= old) {
            steps[step].start = steps[step].start.addingTimeInterval(delta)
            steps[step].end = steps[step].end.addingTimeInterval(delta)
            steps[step].snoozedUntil = nil
        }
        oven = oven.addingTimeInterval(delta)
        revision += 1
        sort()
        return true
    }

    mutating func changeTemperature(to new: KitchenTemperature, at now: Date,
                                    manual: [String: Int] = [:]) throws {
        var updated = self
        try updated.recalculateTemperature(to: new, at: now, manual: manual)
        self = updated
    }

    private mutating func recalculateTemperature(to new: KitchenTemperature, at now: Date,
                                                  manual: [String: Int]) throws {
        guard new != temperature || manual != manualMinutes else { throw PlanError.invalidAction }
        let keys = steps.filter { $0.template.referenceC != nil && $0.doneAt == nil }.map(\.id)
        guard !keys.isEmpty else { throw PlanError.invalidAction }
        let oldTemperature = temperature
        let oldManual = manualMinutes
        let minute = KitchenClock.minute(now)
        for key in keys {
            guard let index = steps.firstIndex(where: { $0.id == key }),
                  let base = steps[index].template.referenceC else { continue }
            let run = steps[index]
            let full = try Planner.duration(run.template, temperature: new, manual: manual)
            let elapsed = Swift.max(0, minute.timeIntervalSince(run.start))
            let progress: Double
            if let oldOverride = oldManual[key] {
                progress = elapsed / (Double(oldOverride) * 60)
            } else {
                progress = fermentationProgress(for: run, reference: base, fallback: oldTemperature.effective, at: minute)
            }
            let remaining = Swift.max(0, 1 - progress) * full
            let anchor = Swift.max(run.start, minute)
            let end = anchor.addingTimeInterval((remaining / 60).rounded() * 60)
            let folds = steps.filter { $0.template.kind == .fold && $0.start >= run.start && $0.start < run.end }
            if folds.contains(where: { $0.doneAt == nil && $0.start >= end }) { throw PlanError.foldConflict }
            steps[index].end = end
            shift(after: index, by: end.timeIntervalSince(run.end), from: run.end)
            sort()
        }
        temperature = new
        manualMinutes = manual
        segments.append(.init(start: minute, celsius: new.effective))
        revision += 1
    }

    private mutating func alignPreheat(at index: Int, from originalEnd: Date) {
        guard let bake = steps.first(where: { $0.template.kind == .bake && $0.doneAt == nil }) else { return }
        let coldEnd = steps.first(where: { $0.template.kind == .cold })?.end ?? originalEnd
        let newBakeStart = Swift.max(coldEnd, steps[index].end)
        let delta = newBakeStart.timeIntervalSince(bake.start)
        shift(after: index, by: delta, from: originalEnd)
    }

    private func fermentationProgress(for run: StepRun, reference: Double, fallback: Double, at now: Date) -> Double {
        guard now > run.start else { return 0 }
        var progress = 0.0
        var cursor = run.start
        var celsius = segments.last { $0.start <= cursor }?.celsius ?? fallback
        for segment in segments where segment.start > run.start && segment.start < now {
            progress += segment.start.timeIntervalSince(cursor)
                / KitchenTemperature.seconds(minutes: run.template.minutes, reference: reference, at: celsius)
            cursor = segment.start
            celsius = segment.celsius
        }
        return progress + now.timeIntervalSince(cursor)
            / KitchenTemperature.seconds(minutes: run.template.minutes, reference: reference, at: celsius)
    }

    private mutating func shift(after index: Int, by delta: TimeInterval, from old: Date) {
        guard delta != 0 else { return }
        let selected = steps[index]
        if selected.template.kind != .cool { oven = oven.addingTimeInterval(delta) }
        for i in steps.indices where i != index && steps[i].doneAt == nil {
            let other = steps[i]
            if other.start < old && other.end >= old && other.template.kind == .bulk {
                steps[i].end = Swift.max(other.start, other.end.addingTimeInterval(delta))
            } else if i > index && other.due >= old {
                steps[i].start = other.start.addingTimeInterval(delta)
                steps[i].end = other.end.addingTimeInterval(delta)
                steps[i].snoozedUntil = nil
            }
        }
    }

    private mutating func sort() {
        steps = steps.enumerated().sorted {
            if $0.element.due == $1.element.due { return $0.offset < $1.offset }
            return $0.element.due < $1.element.due
        }.map(\.element)
    }
}

struct HandsWindow: Codable, Equatable {
    var start: Int
    var end: Int
    func contains(_ date: Date, calendar: Calendar) -> Bool {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let time = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        if start == end { return true }
        if start < end { return time >= start && time < end }
        return time >= start || time < end
    }
}

enum KitchenClock {
    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone) ?? .current
        return calendar
    }

    static func minute(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded(.down) * 60)
    }

    static func matching(_ minuteOfDay: Int, on day: Date, in calendar: Calendar,
                         repeated: Calendar.RepeatedTimePolicy = .first) -> Date? {
        calendar.nextDate(after: calendar.startOfDay(for: day).addingTimeInterval(-1),
                          matching: DateComponents(hour: minuteOfDay / 60, minute: minuteOfDay % 60),
                          matchingPolicy: .nextTime, repeatedTimePolicy: repeated, direction: .forward)
    }
}

enum Planner {
    static func duration(_ step: StepTemplate, temperature: KitchenTemperature, manual: [String: Int]) throws -> Double {
        guard let base = step.referenceC else { return Double(step.minutes) * 60 }
        if let minutes = manual[step.id], (1...2_880).contains(minutes) { return Double(minutes) * 60 }
        guard temperature.canEstimate else { throw PlanError.temperature }
        return KitchenTemperature.seconds(minutes: step.minutes, reference: base, at: temperature.effective)
    }

    static func build(recipe: Recipe, target: Date, kind: TargetKind, zone: String,
                      temperature: KitchenTemperature, cooling: Int, manual: [String: Int] = [:]) throws -> Bake {
        try RecipeCode.validate(recipe)
        guard (0...720).contains(cooling) else { throw PlanError.invalidAction }
        let target = KitchenClock.minute(target)
        let oven = kind == .oven ? target : target.addingTimeInterval(-Double(cooling) * 60)
        let lookup = Dictionary(uniqueKeysWithValues: recipe.steps.map { ($0.id, $0) })
        var runs: [String: StepRun] = [:]

        func resolve(_ template: StepTemplate) throws -> StepRun {
            if let run = runs[template.id] { return run }
            let length = (try duration(template, temperature: temperature, manual: manual) / 60).rounded() * 60
            let anchor: Date
            if let key = template.anchor, let other = lookup[key] {
                anchor = try resolve(other).start
            } else { anchor = oven }
            let start: Date
            if let offset = template.offset {
                start = anchor.addingTimeInterval(Double(offset) * 60)
            } else { start = anchor.addingTimeInterval(-length) }
            let run = StepRun(template: template, start: start, end: start.addingTimeInterval(length))
            runs[template.id] = run
            return run
        }

        var steps = try recipe.steps.map { try resolve($0) }
        if let bulk = steps.first(where: { $0.template.kind == .bulk }),
           steps.contains(where: { $0.template.kind == .fold && ($0.start < bulk.start || $0.start >= bulk.end) }) {
            throw PlanError.foldConflict
        }
        guard steps.allSatisfy({ $0.end <= oven && $0.start >= oven.addingTimeInterval(-14 * 86_400) }) else {
            throw PlanError.invalidRecipe
        }
        if steps.contains(where: { $0.template.kind == .bake }) {
            let template = StepTemplate(id: uniqueID("oven-ready", in: lookup), kind: .ready, minutes: 0)
            steps.append(StepRun(template: template, start: oven, end: oven))
        }
        if cooling > 0 {
            let template = StepTemplate(id: uniqueID("cool", in: lookup), kind: .cool, minutes: cooling)
            steps.append(StepRun(template: template, start: oven, end: oven.addingTimeInterval(Double(cooling) * 60)))
        }
        steps = steps.enumerated().sorted {
            if $0.element.due == $1.element.due { return $0.offset < $1.offset }
            return $0.element.due < $1.element.due
        }.map(\.element)
        return Bake(recipe: recipe, target: target, targetKind: kind, kitchenZone: zone,
                    temperature: temperature, cooling: cooling, steps: steps, oven: oven,
                    segments: [.init(start: steps.map(\.start).min() ?? oven, celsius: temperature.effective)],
                    manualMinutes: manual)
    }

    private static func uniqueID(_ base: String, in steps: [String: StepTemplate]) -> String {
        var id = base
        while steps[id] != nil { id += "-" }
        return id
    }

    static func blocked(_ bake: Bake, now: Date, windows: [HandsWindow]) -> [StepRun] {
        bake.steps.filter { run in
            run.doneAt == nil && (run.due < now || (run.template.kind.handsOn && !windows.isEmpty
                && !windows.contains { $0.contains(run.due, calendar: bake.calendar) }))
        }
    }

    static func suggestedTarget(for template: Bake, now: Date, windows: [HandsWindow]) -> Date? {
        let calendar = template.calendar
        let lead = template.target.timeIntervalSince(template.steps.map(\.due).min() ?? template.target)
        let earliest = KitchenClock.minute(now).addingTimeInterval(60 + lead)
        let actionOffsets = template.steps.filter { $0.template.kind.handsOn }
            .map { $0.due.timeIntervalSince(template.target) }
        var day = calendar.startOfDay(for: earliest)
        let preferredMinute = template.targetKind == .oven ? 540 : 600

        func fits(_ candidate: Date) -> Bool {
            candidate >= earliest && (windows.isEmpty || actionOffsets.allSatisfy { offset in
                windows.contains { $0.contains(candidate.addingTimeInterval(offset), calendar: calendar) }
            })
        }
        for _ in 0..<8 {
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            if let preferred = KitchenClock.matching(preferredMinute, on: day, in: calendar),
               preferred < next, fits(preferred) { return preferred }
            if !windows.isEmpty {
                var candidate = Swift.max(day, earliest)
                while candidate < next {
                    if fits(candidate) { return candidate }
                    candidate = candidate.addingTimeInterval(60)
                }
            }
            day = next
        }
        return nil
    }
}
