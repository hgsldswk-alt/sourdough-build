import SwiftUI

struct PanelHeader: View {
    var title: String
    var id: String
    var close: () -> Void

    var body: some View {
        PageHeader(title: title, id: id + ".title") {
            IconButton(symbol: "xmark", label: L.t("common.close"), id: id + ".close", action: close)
        }
    }
}

struct NewBakeView: View {
    @ObservedObject var store: BakeStore
    let entitlement: Entitlement
    let now: Date
    var close: () -> Void
    var locked: () -> Void
    var started: () -> Void

    @State private var recipeID: UUID?
    @State private var kind = TargetKind.oven
    @State private var temperature = KitchenTemperature()
    @State private var cooling = 60
    @State private var day = Date()
    @State private var hour = 9
    @State private var minute = 0
    @State private var laterOccurrence = false
    @State private var confirmedGap = false
    @State private var manual = false
    @State private var manualMinutes: [String: Int] = [:]
    @State private var prepared = false

    private var zone: String { Launch.seed ? Demo.zone : TimeZone.current.identifier }
    private var calendar: Calendar { KitchenClock.calendar(zone) }
    private var recipes: [Recipe] {
        Recipe.presets + (entitlement.hasPro ? store.data.recipes : store.data.recipes.filter { $0.id == store.data.recipeID })
    }
    private var recipe: Recipe { recipes.first { $0.id == recipeID } ?? store.recipe }
    private var preferences: Preferences { store.data.preferences }
    private var requestedMinute: Int { hour * 60 + minute }
    private var firstTime: Date? { KitchenClock.matching(requestedMinute, on: day, in: calendar) }
    private var lastTime: Date? { KitchenClock.matching(requestedMinute, on: day, in: calendar, repeated: .last) }
    private var targetTime: Date? { laterOccurrence ? lastTime : firstTime }
    private var shiftedTime: Bool {
        guard let value = firstTime else { return false }
        return calendar.component(.hour, from: value) * 60 + calendar.component(.minute, from: value) != requestedMinute
    }
    private var overrides: [String: Int] {
        manualOverrides(recipe.steps, confirmed: manual && !temperature.canEstimate, values: manualMinutes)
    }
    private var plan: Result<Bake, Error> {
        Result {
            guard let targetTime else { throw PlanError.invalidAction }
            return try Planner.build(recipe: recipe, target: targetTime, kind: kind, zone: zone,
                                     temperature: temperature, cooling: cooling, manual: overrides)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("bake.new"), id: "new", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker(L.t("recipe.current"), selection: $recipeID) {
                        ForEach(recipes) { Text($0.title).tag(Optional($0.id)) }
                    }.accessibilityIdentifier("new.recipe")
                    Picker(L.t("bake.target"), selection: $kind) {
                        Text(L.t("bake.oven")).tag(TargetKind.oven)
                        Text(L.t("bake.serve")).tag(TargetKind.serve)
                    }.pickerStyle(.segmented).accessibilityIdentifier("new.target")
                    DatePicker(L.t("bake.day"), selection: edited($day), displayedComponents: .date)
                        .environment(\.timeZone, calendar.timeZone)
                        .accessibilityIdentifier("new.day")
                    WallTimeEdit(title: L.t("bake.time"), hour: edited($hour), minute: edited($minute), id: "new.time",
                                 clock24: preferences.clock24)
                    if let firstTime, let lastTime, firstTime != lastTime {
                        Picker(L.t("bake.repeated"), selection: $laterOccurrence) {
                            Text(Display.clock(firstTime, zone: zone, clock24: preferences.clock24, offset: true)).tag(false)
                            Text(Display.clock(lastTime, zone: zone, clock24: preferences.clock24, offset: true)).tag(true)
                        }.accessibilityIdentifier("new.repeated")
                    }
                    if shiftedTime, let targetTime {
                        Toggle(L.f("bake.time-gap", Display.clock(targetTime, zone: zone, clock24: preferences.clock24, offset: true)),
                               isOn: $confirmedGap)
                            .accessibilityIdentifier("new.dst-confirm")
                    }
                    TempInputs(value: $temperature, fahrenheit: preferences.fahrenheit, id: "new.temperature")
                    if !temperature.canEstimate {
                        ManualDurations(active: $manual, minutes: $manualMinutes, steps: recipe.steps, id: "new.manual")
                    }
                    Stepper(L.f("bake.cooling", Display.minutes(cooling)), value: $cooling, in: 0...720, step: 5)
                        .accessibilityIdentifier("new.cooling")
                    planPreview
                }
                .padding(14).card().pageMargin().padding(.bottom, 14)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ActionButton(title: L.t("bake.start"), symbol: "checkmark", id: "new.start", action: start)
                .pageMargin().padding(.vertical, 8).background(Theme.page.ignoresSafeArea(edges: .bottom))
        }
        .onAppear {
            guard !prepared else { return }
            prepared = true
            recipeID = store.recipe.id
            temperature = preferences.temperature
            kind = preferences.target
            cooling = preferences.cooling
            suggestDefault()
        }
        .onChange(of: recipeID) { _, _ in if prepared { suggestDefault() } }
        .onChange(of: kind) { _, _ in if prepared { suggestDefault() } }
    }

    @ViewBuilder
    private var planPreview: some View {
        switch plan {
        case .failure(let issue):
            Text(Display.message(issue)).font(.footnote).foregroundStyle(Theme.dark)
                .accessibilityIdentifier("new.plan-error")
        case .success(let bake):
            let conflicts = Planner.blocked(bake, now: now, windows: preferences.hands)
            if let first = bake.steps.first {
                Text(L.f("bake.first", first.title, fullTime(first.due)))
                    .font(.subheadline.bold()).accessibilityIdentifier("new.first")
            }
            if !conflicts.isEmpty {
                Text(L.t("bake.conflicts")).font(.subheadline.bold()).foregroundStyle(Theme.dark)
                DraftConflicts(bake: bake, conflicts: conflicts, clock24: preferences.clock24)
                if let alternate = Planner.suggestedTarget(for: bake, now: now, windows: preferences.hands) {
                    ActionButton(title: L.f("bake.use-alternative", fullTime(alternate)), symbol: "calendar",
                                 id: "new.alternative", primary: false) { setTime(alternate) }
                } else {
                    Text(L.t("bake.no-alternative")).font(.caption).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func start() {
        do {
            let bake = try plan.get()
            guard !shiftedTime || confirmedGap, Planner.blocked(bake, now: now, windows: preferences.hands).isEmpty else {
                store.status = L.t("bake.conflicts")
                return
            }
            var next = preferences
            next.temperature = temperature
            next.target = kind
            next.cooling = cooling
            try store.start(bake, entitlement: entitlement, presetsPreferences: next)
            started()
        } catch PlanError.locked { locked() }
        catch { store.status = Display.message(error) }
    }

    private func suggestDefault() {
        let tentative = now.addingTimeInterval(3 * 86_400)
        let fallback = temperature.canEstimate ? temperature : KitchenTemperature()
        if let template = try? Planner.build(recipe: recipe, target: tentative, kind: kind, zone: zone,
                                             temperature: fallback, cooling: cooling) {
            let next = Planner.suggestedTarget(for: template, now: now, windows: preferences.hands)
            setTime(next ?? tentative)
        } else { setTime(tentative) }
    }

    private func setTime(_ value: Date) {
        day = calendar.startOfDay(for: value)
        hour = calendar.component(.hour, from: value)
        minute = calendar.component(.minute, from: value)
        confirmedGap = false
        let earliest = KitchenClock.matching(requestedMinute, on: value, in: calendar)
        laterOccurrence = earliest != value
    }

    private func edited<Value>(_ value: Binding<Value>) -> Binding<Value> {
        Binding(get: { value.wrappedValue }, set: {
            value.wrappedValue = $0
            confirmedGap = false
            laterOccurrence = false
        })
    }

    private func fullTime(_ date: Date) -> String {
        Display.day(date, zone: zone, withDate: true) + " " + Display.clock(date, zone: zone, clock24: preferences.clock24)
    }
}

struct DraftConflicts: View {
    let bake: Bake
    let conflicts: [StepRun]
    let clock24: Bool

    var body: some View {
        let first = bake.calendar.startOfDay(for: bake.steps.first?.due ?? bake.oven)
        let dates = (0..<3).compactMap { bake.calendar.date(byAdding: .day, value: $0, to: first) }
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                ForEach(dates, id: \.self) { date in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Display.date(date, zone: bake.kitchenZone)).font(.caption2.weight(.semibold))
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Theme.cream).frame(height: 12)
                                ForEach(conflicts.filter { bake.calendar.isDate($0.due, inSameDayAs: date) }) { step in
                                    let hour = bake.calendar.component(.hour, from: step.due)
                                    Circle().fill(Theme.clay).frame(width: 8, height: 8)
                                        .offset(x: Swift.max(0, geometry.size.width - 8) * CGFloat(hour) / 24)
                                }
                            }
                        }.frame(height: 12)
                        .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(conflicts) { step in
                Text("\(step.title) · \(Display.day(step.due, zone: bake.kitchenZone, withDate: true)) \(Display.clock(step.due, zone: bake.kitchenZone, clock24: clock24))")
                    .font(.caption2).foregroundStyle(Theme.dark)
            }
        }
        .padding(9).background(Theme.clay.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain).accessibilityIdentifier("new.conflicts")
    }
}

struct WallTimeEdit: View {
    let title: String
    @Binding var hour: Int
    @Binding var minute: Int
    let id: String
    var clock24 = true
    var body: some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Picker(L.t("units.h-short"), selection: $hour) {
                ForEach(0..<24) { h in Text(hourText(h)).tag(h) }
            }
            .labelsHidden().accessibilityLabel(L.t("units.h-short")).accessibilityIdentifier(id + ".hour")
            Text(":").accessibilityHidden(true)
            Picker(L.t("units.min-short"), selection: $minute) {
                ForEach(0..<60) { m in Text(String(format: "%02d", m)).tag(m) }
            }
            .labelsHidden().accessibilityLabel(L.t("units.min-short")).accessibilityIdentifier(id + ".minute")
        }
    }

    private func hourText(_ value: Int) -> String {
        if clock24 { return String(format: "%02d", value) }
        let formatter = DateFormatter()
        formatter.locale = .current
        let hour = value % 12 == 0 ? 12 : value % 12
        return "\(hour) \(value < 12 ? (formatter.amSymbol ?? "AM") : (formatter.pmSymbol ?? "PM"))"
    }
}

struct TempInputs: View {
    @Binding var value: KitchenTemperature
    let fahrenheit: Bool
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Text(L.t("temperature.room")).font(.subheadline)
                Spacer(minLength: 3)
                IconButton(symbol: "minus", label: L.t("temperature.lower"), id: id + ".decrease") {
                    room.wrappedValue = Swift.max(limits.lowerBound, room.wrappedValue - 1)
                }
                StatusPill(text: Display.temperature(value.room, fahrenheit: fahrenheit), tint: Theme.blue)
                    .accessibilityIdentifier(id + ".value")
                IconButton(symbol: "plus", label: L.t("temperature.raise"), id: id + ".increase") {
                    room.wrappedValue = Swift.min(limits.upperBound, room.wrappedValue + 1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(id + ".room")
            Toggle(L.t("temperature.use-dough"), isOn: Binding(get: { value.dough != nil }, set: { value.dough = $0 ? value.room : nil }))
                .font(.caption).accessibilityIdentifier(id + ".use-dough")
            if value.dough != nil {
                Stepper(L.f("temperature.dough", Display.temperature(value.effective, fahrenheit: fahrenheit)),
                        value: dough, in: limits, step: 1)
                    .font(.subheadline).accessibilityIdentifier(id + ".dough")
            }
        }
    }

    private var limits: ClosedRange<Double> { fahrenheit ? 41...113 : 5...45 }
    private var room: Binding<Double> {
        Binding(get: { fahrenheit ? KitchenTemperature.fahrenheit(value.room) : value.room },
                set: { value.room = fahrenheit ? KitchenTemperature.celsius($0) : $0 })
    }
    private var dough: Binding<Double> {
        Binding(get: { fahrenheit ? KitchenTemperature.fahrenheit(value.effective) : value.effective },
                set: { value.dough = fahrenheit ? KitchenTemperature.celsius($0) : $0 })
    }
}

private func manualOverrides(_ steps: [StepTemplate], confirmed: Bool, values: [String: Int]) -> [String: Int] {
    guard confirmed else { return [:] }
    return Dictionary(uniqueKeysWithValues: steps.filter { $0.referenceC != nil }.map { ($0.id, values[$0.id] ?? $0.minutes) })
}

struct ManualDurations: View {
    @Binding var active: Bool
    @Binding var minutes: [String: Int]
    let steps: [StepTemplate]
    let id: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(L.t("temperature.manual"), isOn: $active).accessibilityIdentifier(id)
            if active {
                ForEach(steps.filter { $0.referenceC != nil }) { step in
                    let length = Binding(get: { minutes[step.id] ?? step.minutes }, set: { minutes[step.id] = $0 })
                    Stepper("\(step.title) · \(Display.minutes(length.wrappedValue))", value: length, in: 1...2_880, step: 5)
                        .accessibilityIdentifier(id + ".minutes." + step.id)
                }
            }
        }
        Text(L.t("error.temperature")).font(.footnote).foregroundStyle(Theme.dark)
    }
}

struct AdjustView: View {
    @ObservedObject var store: BakeStore
    let bake: Bake
    let pro: Bool
    let now: Date
    var close: () -> Void
    var temperature: () -> Void
    var moveToSchedule: () -> Void
    @State private var minutes = 15
    @State private var confirm = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("adjust.title"), id: "adjust", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    summary
                    VStack(alignment: .leading, spacing: 10) {
                        if let next = bake.next {
                            Text(L.f("adjust.next", next.title(in: bake))).font(.headline)
                            if next.due != KitchenClock.minute(now) {
                                ActionButton(title: L.t("step.complete-shift"), symbol: "checkmark", id: "adjust.complete-now") {
                                    close()
                                    store.complete(next.id, now: now, align: true, pro: pro)
                                }
                            }
                        }
                        Stepper(L.f("adjust.amount", Display.minutes(minutes)), value: $minutes, in: 5...240, step: 5)
                            .accessibilityIdentifier("adjust.minutes")
                        HStack {
                            ActionButton(title: L.t("adjust.earlier"), symbol: "minus", id: "adjust.earlier", primary: false) { move(-minutes) }
                            ActionButton(title: L.t("adjust.later"), symbol: "plus", id: "adjust.later") { move(minutes) }
                        }
                        if let cold = bake.steps.first(where: { $0.template.kind == .cold }),
                           let range = cold.template.range, bake.oven > now {
                            Stepper(value: Binding(get: { Int(cold.end.timeIntervalSince(cold.start) / 60) },
                                                   set: { store.resizeCold($0, now: now, pro: pro) }),
                                    in: range[0]...range[1], step: 5) {
                                Text(L.f("adjust.cold", Display.minutes(Int(cold.end.timeIntervalSince(cold.start) / 60))))
                            }
                            .accessibilityIdentifier("adjust.cold")
                        }
                    }
                    .padding(13).card()
                    ActionButton(title: L.t("temperature.title"), symbol: "thermometer.medium",
                                 id: "adjust.temperature", primary: false, action: temperature)
                    ActionButton(title: L.t("schedule.title"), symbol: "calendar",
                                 id: "adjust.schedule", primary: false, action: moveToSchedule)
                    if confirm {
                        Text(L.t("bake.cancel-confirm")).font(.footnote)
                        ActionButton(title: L.t("bake.cancel"), symbol: "trash", id: "adjust.confirm-cancel") {
                            store.discardCurrent(pro: pro)
                            close()
                        }
                    } else {
                        ActionButton(title: L.t("bake.cancel"), symbol: "trash",
                                     id: "adjust.cancel-bake", primary: false) { confirm = true }
                    }
                }.pageMargin().padding(.bottom, 17)
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L.f("home.ready", Display.day(bake.oven, zone: bake.kitchenZone))).font(.headline)
            Text(Display.clock(bake.oven, zone: bake.kitchenZone, clock24: store.data.preferences.clock24))
                .font(.system(.largeTitle, design: .rounded, weight: .heavy)).monospacedDigit()
                .accessibilityIdentifier("adjust.oven")
            Text(L.f("adjust.original", Display.day(bake.target, zone: bake.kitchenZone, withDate: true)
                     + " " + Display.clock(bake.target, zone: bake.kitchenZone, clock24: store.data.preferences.clock24)))
                .font(.caption).foregroundStyle(Theme.muted)
            if let difference = Display.difference(bake.difference) { StatusPill(text: difference, tint: Theme.clay) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
        .background(Theme.hero, in: RoundedRectangle(cornerRadius: 18))
    }

    private func move(_ amount: Int) {
        store.shift(amount, pro: pro)
        if store.status == L.t("status.shifted") { close() }
    }
}

struct TemperaturePanel: View {
    @ObservedObject var store: BakeStore
    let pro: Bool
    let now: Date
    let initialDelta: Int
    var close: () -> Void
    var locked: () -> Void
    @State private var input = KitchenTemperature()
    @State private var manual = false
    @State private var minutes: [String: Int] = [:]
    @State private var loaded = false

    private var access: Bool { store.data.previews.allows(.temperature, pro: pro) }
    private var revised: Result<Bake, Error>? {
        guard var bake = store.current,
              bake.steps.contains(where: { $0.template.referenceC != nil && $0.doneAt == nil }) else { return nil }
        return Result {
            let overrides = manualOverrides(bake.steps.filter { $0.doneAt == nil }.map(\.template),
                                            confirmed: manual && !input.canEstimate, values: minutes)
            try bake.changeTemperature(to: input, at: now, manual: overrides)
            return bake
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("temperature.title"), id: "temperature", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TempInputs(value: $input, fahrenheit: store.data.preferences.fahrenheit, id: "temperature")
                    if !input.canEstimate, let bake = store.current {
                        ManualDurations(active: $manual, minutes: $minutes,
                                        steps: bake.steps.filter { $0.doneAt == nil }.map(\.template),
                                        id: "temperature.manual")
                    }
                    if let result = revised {
                        switch result {
                        case .success(let candidate): preview(candidate)
                        case .failure(let error):
                            if (error as? PlanError) != .invalidAction {
                                Text(Display.message(error)).font(.footnote).foregroundStyle(Theme.dark)
                            }
                        }
                    }
                    Text(L.t("temperature.estimate-hint")).font(.caption).foregroundStyle(Theme.muted)
                }
                .padding(13).card().pageMargin()
            }
            if !pro, revised != nil, access {
                Text(L.t("purchase.preview-once")).font(.caption).foregroundStyle(Theme.muted)
            }
            ActionButton(title: L.t(access || revised == nil ? "temperature.apply" : "purchase.title"),
                         symbol: access ? "checkmark" : "lock", id: "temperature.apply", action: apply)
                .pageMargin().padding(.vertical, 8)
        }
        .onAppear {
            if !loaded {
                loaded = true
                input = store.current?.temperature ?? store.data.preferences.temperature
                let delta = Double(initialDelta) / (store.data.preferences.fahrenheit ? 1.8 : 1)
                input.room = Swift.min(45, Swift.max(5, input.room + delta))
                if let values = store.current?.manualMinutes, !values.isEmpty {
                    minutes = values
                    manual = true
                }
            }
        }
    }

    private func preview(_ bake: Bake) -> some View {
        let run = bake.steps.first { $0.template.referenceC != nil && $0.doneAt == nil }
        let remainder = run.map { Swift.max(0, Int(ceil($0.end.timeIntervalSince(Swift.max(now, $0.start)) / 60))) } ?? 0
        let delta = bake.oven.timeIntervalSince(store.current?.oven ?? bake.oven)
        return VStack(alignment: .leading, spacing: 6) {
            Text(L.f("temperature.remaining", Display.minutes(remainder))).font(.headline)
                .accessibilityIdentifier("temperature.remaining")
            if let difference = Display.difference(delta) { Text(difference).font(.subheadline) }
            Text(L.t(bake.temperature.dough == nil ? "temperature.using-room" : "temperature.using-dough"))
                .font(.caption).foregroundStyle(Theme.muted)
        }
    }

    private func apply() {
        guard let revised else {
            if store.save({ $0.preferences.temperature = input }) {
                close()
                store.status = L.t("status.saved")
            }
            return
        }
        guard access else { locked(); return }
        do {
            let next = try revised.get()
            if store.applyTemperature(next, pro: pro) {
                close()
                store.status = L.t("status.temperature")
            } else if store.status == nil { store.status = L.t("error.action") }
        } catch { store.status = Display.message(error) }
    }
}

struct StepPanel: View {
    let bake: Bake
    let step: StepRun
    let prefs: Preferences
    var close: () -> Void
    var complete: (Bool) -> Void
    var snooze: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: step.title(in: bake), id: "step", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    IconRow(symbol: step.template.kind.symbol, tint: step.template.kind.tint, title: step.title(in: bake),
                            detail: step.hint(in: bake))
                    Text(L.f("step.planned", time(step.due))).font(.headline)
                    if step.end != step.start {
                        Text("\(time(step.start)) – \(time(step.end))").font(.subheadline.monospacedDigit())
                    }
                    if let actual = step.doneAt {
                        Text(L.f("step.actual", time(actual))).font(.subheadline)
                    } else {
                        ActionButton(title: L.t("step.complete-shift"), symbol: "checkmark", id: "step.complete-shift") { complete(true) }
                        ActionButton(title: L.t("step.complete"), symbol: "checkmark", id: "step.complete", primary: false) { complete(false) }
                        if step.template.reminder {
                            ActionButton(title: L.t("step.snooze"), symbol: "bell", id: "step.snooze", primary: false, action: snooze)
                        }
                    }
                }.padding(13).card().pageMargin()
            }
        }
    }

    private func time(_ date: Date) -> String {
        Display.day(date, zone: bake.kitchenZone) + " " + Display.clock(date, zone: bake.kitchenZone, clock24: prefs.clock24)
    }
}
