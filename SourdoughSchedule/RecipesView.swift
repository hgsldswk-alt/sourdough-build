import SwiftUI
import UIKit

struct RecipesView: View {
    @ObservedObject var store: BakeStore
    var pro: Bool
    var open: (Panel) -> Void
    var add: (Recipe?) -> Void
    var editTemperature: (Int) -> Void
    var edit: (Recipe) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L.t("recipes.title"), id: "recipes.title") {
                IconButton(symbol: "square.and.arrow.down", label: L.t("code.import"), id: "recipes.import") { open(.code) }
                IconButton(symbol: "plus", label: L.t("recipe.add"), id: "recipes.add") { add(nil) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 17) {
                    current
                    room
                    steps
                    ActionButton(title: L.t("code.copy"), symbol: "doc.on.doc", id: "recipes.copy-code", primary: false, action: copy)
                }.pageMargin().padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    @State private var scale: Double = 1

    private var current: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L.t("recipe.current")).font(.caption.bold()).foregroundStyle(Theme.dark)
            Menu {
                ForEach(availableRecipes) { recipe in
                    Button {
                        if store.save({ $0.recipeID = recipe.id }) { store.status = L.t("status.saved") }
                    } label: {
                        Label(recipe.title, systemImage: recipe.id == store.recipe.id ? "checkmark" : "book.closed")
                    }
                    .accessibilityIdentifier("recipe.pick.\(recipe.preset ?? recipe.id.uuidString)")
                }
            } label: {
                HStack {
                    Text(store.recipe.title).font(.system(.title2, design: .rounded, weight: .heavy))
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityLabel(L.t("recipe.templates") + " · " + store.recipe.title)
            .accessibilityIdentifier("recipes.current")
            if !store.recipe.ingredients.isEmpty {
                Text(store.recipe.ingredientsLine(scale: scale)).font(.caption).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("recipes.ingredients")
                if let baker = store.recipe.bakerLine {
                    Text(baker).font(.caption.weight(.semibold)).foregroundStyle(Theme.dark)
                        .accessibilityIdentifier("recipes.baker")
                }
                HStack(spacing: 6) {
                    Text(L.t("recipe.scale")).font(.caption.bold()).foregroundStyle(Theme.muted)
                    ForEach([0.5, 1, 1.5, 2, 3], id: \.self) { value in
                        Button { scale = value } label: {
                            Text(value == 0.5 ? "×½" : "×" + (value == 1.5 ? "1.5" : String(Int(value))))
                                .font(.caption.weight(.bold)).frame(minWidth: 40, minHeight: 32)
                                .background(scale == value ? Theme.dark : Theme.dark.opacity(0.08), in: Capsule())
                                .foregroundStyle(scale == value ? .white : Theme.dark)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("recipes.scale.\(value)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(14).card()
    }

    private var availableRecipes: [Recipe] {
        Recipe.presets + (pro ? store.data.recipes : store.data.recipes.filter { $0.id == store.recipe.id })
    }

    private var room: some View {
        let temperature = store.current?.temperature ?? store.data.preferences.temperature
        return VStack(alignment: .leading, spacing: 8) {
            Button { open(.temperature) } label: {
                HStack {
                    IconRow(symbol: "thermometer.medium", tint: Theme.blue, title: L.t("temperature.title"))
                    StatusPill(text: L.t("temperature.room"), tint: Theme.blue)
                    Image(systemName: "chevron.right").font(.caption2.bold()).foregroundStyle(Theme.dark)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityIdentifier("recipes.temperature")
            HStack {
                IconButton(symbol: "minus", label: L.t("temperature.lower"), id: "recipes.temperature.lower") {
                    editTemperature(-1)
                }
                Spacer()
                Text(Display.temperature(temperature.room, fahrenheit: store.data.preferences.fahrenheit))
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy)).monospacedDigit()
                Spacer()
                IconButton(symbol: "plus", label: L.t("temperature.raise"), id: "recipes.temperature.raise") {
                    editTemperature(1)
                }
            }
            Divider()
            if let template = store.recipe.steps.first(where: { $0.referenceC != nil }),
               let seconds = try? Planner.duration(template, temperature: temperature, manual: store.current?.manualMinutes ?? [:]) {
                HStack {
                    Text(L.t("temperature.bulk")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(Display.minutes(Int((seconds / 60).rounded()))).monospacedDigit()
                }
            }
            Text(L.t("temperature.estimate-hint")).font(.caption).foregroundStyle(Theme.muted)
        }
        .padding(12).card()
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(L.t("recipe.steps")).font(.headline)
                Spacer()
                Text(L.t("recipe.duration-reminders")).font(.caption).foregroundStyle(Theme.muted)
            }
            ForEach(shownSteps) { step in
                Button(action: editCurrent) {
                    HStack(spacing: 9) {
                        IconRow(symbol: step.kind.symbol, tint: step.kind.tint, title: step.title)
                        if step.kind == .fold {
                            Text(L.f("recipe.fold-summary", store.recipe.steps.filter { $0.kind == .fold }.count, step.offset ?? 0))
                                .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        } else if step.minutes > 0 {
                            Text(Display.minutes(step.minutes)).font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        }
                        Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.dark)
                    }
                    .padding(.horizontal, 8).contentShape(Rectangle()).card(12)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("recipes.step.\(step.id)")
            }
            ActionButton(title: L.t(store.recipe.preset == nil ? "recipe.edit" : "recipe.copy"), symbol: "square.and.pencil",
                         id: "recipes.edit", action: editCurrent)
        }
    }

    private var shownSteps: [StepTemplate] {
        guard store.recipe.preset != nil else { return store.recipe.steps }
        return store.recipe.steps.filter { [.feed, .autolyse, .cold].contains($0.kind) || $0.id == "fold1" }
    }

    private func editCurrent() {
        if store.recipe.preset == nil { edit(store.recipe) } else { add(store.recipe) }
    }

    private func copy() {
        var recipe = store.recipe
        recipe.name = recipe.title
        do {
            UIPasteboard.general.string = try RecipeCode.encode(recipe)
            store.status = L.t("status.copied")
        } catch { store.status = Display.message(error) }
    }
}

struct RecipeEditor: View {
    @State var recipe: Recipe
    @ObservedObject var store: BakeStore
    var entitlement: Entitlement
    var close: () -> Void
    var locked: () -> Void
    var saved: () -> Void
    @State private var activeStep: String?
    @State private var confirmDelete = false

    private var advanced: Bool {
        recipe.steps.contains { $0.offset != nil || [.feed, .autolyse, .bulk, .cold, .preheat].contains($0.kind) }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("recipe.edit"), id: "editor", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    TextField(L.t("recipe.name"), text: $recipe.name)
                        .textFieldStyle(.roundedBorder).accessibilityIdentifier("editor.name")
                    ingredients
                    VStack(alignment: .leading, spacing: 7) {
                        Text(L.t("recipe.steps")).font(.headline)
                        ForEach(Array(recipe.steps.enumerated()), id: \.element.id) { index, step in
                            editableStep(step, index: index)
                        }
                        if recipe.steps.count < 24 {
                            ActionButton(title: L.t("recipe.add-step"), symbol: "plus", id: "editor.add-step", primary: false) {
                                addStep()
                            }
                        }
                    }.padding(11).card()
                    if store.data.recipes.contains(where: { $0.id == recipe.id }) {
                        if confirmDelete {
                            ActionButton(title: L.t("recipe.confirm-delete"), symbol: "trash", id: "editor.confirm-delete") {
                                if store.save({ state in
                                    state.recipes.removeAll { $0.id == recipe.id }
                                    if state.recipeID == recipe.id { state.recipeID = Recipe.presets[2].id }
                                }) { close(); store.status = L.t("status.deleted") }
                            }
                        } else {
                            ActionButton(title: L.t("recipe.delete"), symbol: "trash", id: "editor.delete", primary: false) {
                                confirmDelete = true
                            }
                        }
                    }
                }.pageMargin().padding(.bottom, 15)
            }
            ActionButton(title: L.t("recipe.save"), symbol: "checkmark", id: "editor.save", action: save)
                .pageMargin().padding(.vertical, 8)
        }
    }

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(L.t("ingredient.title")).font(.headline)
            ForEach($recipe.ingredients) { $ingredient in
                HStack(spacing: 5) {
                    TextField(L.t("ingredient.name"), text: $ingredient.name)
                        .accessibilityIdentifier("editor.ingredient.name.\(ingredient.id)")
                    TextField(L.t("ingredient.grams"), value: $ingredient.grams, format: .number)
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        .frame(width: 58).accessibilityIdentifier("editor.ingredient.grams.\(ingredient.id)")
                    let id = ingredient.id
                    IconButton(symbol: "minus", label: L.t("common.remove"), id: "editor.ingredient.remove.\(id)") {
                        recipe.ingredients.removeAll { $0.id == id }
                    }
                }
            }
            if recipe.ingredients.count < 16 {
                ActionButton(title: L.t("ingredient.add"), symbol: "plus", id: "editor.add-ingredient", primary: false) {
                    recipe.ingredients.append(Ingredient(name: "", grams: 100))
                }
            }
        }.padding(11).card()
    }

    private func editableStep(_ step: StepTemplate, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Button { activeStep = activeStep == step.id ? nil : step.id } label: {
                    IconRow(symbol: step.kind.symbol, tint: step.kind.tint, title: step.title,
                            detail: Display.minutes(step.minutes), chevron: true)
                }
                .buttonStyle(.plain).accessibilityIdentifier("editor.step.\(step.id)")
                if index > 0 {
                    IconButton(symbol: "arrow.up", label: L.t("recipe.move-up"), id: "editor.up.\(step.id)") {
                        recipe.steps.swapAt(index, index - 1)
                    }
                }
            }
            if activeStep == step.id, recipe.steps.indices.contains(index) {
                fields($recipe.steps[index], step: step)
            }
            Divider()
        }
    }

    private func fields(_ binding: Binding<StepTemplate>, step: StepTemplate) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(L.t("recipe.step-name"), text: Binding(get: { binding.wrappedValue.name ?? "" },
                      set: { binding.wrappedValue.name = $0.isEmpty ? nil : $0 }))
                .textFieldStyle(.roundedBorder).accessibilityIdentifier("editor.step-name.\(step.id)")
            if step.offset == nil {
                Stepper(L.f("recipe.duration", Display.minutes(binding.wrappedValue.minutes)),
                        value: binding.minutes, in: 0...2880, step: 5)
                    .accessibilityIdentifier("editor.duration.\(step.id)")
            }
            if let offset = binding.wrappedValue.offset {
                Stepper(L.f("recipe.offset", Display.minutes(offset)),
                        value: Binding(get: { binding.wrappedValue.offset ?? 0 }, set: { binding.wrappedValue.offset = $0 }),
                        in: 0...2880, step: 5)
                    .accessibilityIdentifier("editor.offset.\(step.id)")
            }
            if advanced, step.anchor != nil {
                Picker(L.t("recipe.anchor"), selection: binding.anchor) {
                    ForEach(recipe.steps.filter { $0.id != step.id }) { other in
                        Text(other.title).tag(Optional(other.id))
                    }
                }.accessibilityIdentifier("editor.anchor.\(step.id)")
            }
            if step.kind == .cold {
                Stepper(L.f("recipe.cold-min", Display.minutes(binding.wrappedValue.range?.first ?? 0)),
                        value: coldBound(binding, index: 0), in: 0...binding.wrappedValue.minutes, step: 5)
                    .accessibilityIdentifier("editor.cold-min")
                Stepper(L.f("recipe.cold-max", Display.minutes(binding.wrappedValue.range?.last ?? 2880)),
                        value: coldBound(binding, index: 1), in: binding.wrappedValue.minutes...2880, step: 5)
                    .accessibilityIdentifier("editor.cold-max")
            }
            if step.offset == nil, step.minutes > 0, [.bulk, .feed, .custom].contains(step.kind) {
                Toggle(L.t("recipe.temp-sensitive"), isOn: Binding(get: { binding.wrappedValue.referenceC != nil },
                       set: { binding.wrappedValue.referenceC = $0 ? 22 : nil }))
                    .accessibilityIdentifier("editor.sensitive.\(step.id)")
                if let value = binding.wrappedValue.referenceC {
                    Stepper(L.f("recipe.reference", Display.temperature(value, fahrenheit: false)),
                            value: Binding(get: { binding.wrappedValue.referenceC ?? 22 }, set: { binding.wrappedValue.referenceC = $0 }),
                            in: 18...28, step: 1)
                        .accessibilityIdentifier("editor.reference.\(step.id)")
                }
            }
            Toggle(L.t("recipe.reminder"), isOn: binding.reminder).accessibilityIdentifier("editor.reminder.\(step.id)")
            if advanced, step.kind == .fold {
                ActionButton(title: L.t("recipe.add-fold"), symbol: "plus", id: "editor.fold.add", primary: false) {
                    if recipe.steps.count < 24 {
                        var duplicate = binding.wrappedValue
                        duplicate.id = UUID().uuidString
                        duplicate.offset = Swift.min(2880, (duplicate.offset ?? 0) + 30)
                        recipe.steps.append(duplicate)
                    }
                }.disabled(recipe.steps.count >= 24)
            }
            if recipe.steps.count > 1, !advanced || step.anchor != nil {
                ActionButton(title: L.t("common.remove"), symbol: "trash", id: "editor.remove.\(step.id)", primary: false) {
                    remove(step)
                }
            }
        }
        .font(.subheadline).padding(8).background(Theme.cream.opacity(0.55), in: RoundedRectangle(cornerRadius: 10))
    }

    private func coldBound(_ step: Binding<StepTemplate>, index: Int) -> Binding<Int> {
        Binding(get: { step.wrappedValue.range?[index] ?? (index == 0 ? 0 : 2880) }, set: { value in
            var range = step.wrappedValue.range ?? [0, 2880]
            range[index] = value
            step.wrappedValue.range = range
        })
    }

    private func addStep() {
        let anchor = advanced ? recipe.steps.first(where: { $0.anchor == nil })?.id : nil
        let step = StepTemplate(id: UUID().uuidString, kind: .custom, minutes: 30, anchor: anchor)
        if !advanced, recipe.steps.last?.kind == .bake {
            recipe.steps.insert(step, at: recipe.steps.count - 1)
        } else {
            recipe.steps.append(step)
        }
        activeStep = step.id
    }

    private func remove(_ step: StepTemplate) {
        for index in recipe.steps.indices where recipe.steps[index].anchor == step.id {
            recipe.steps[index].anchor = step.anchor
        }
        recipe.steps.removeAll { $0.id == step.id }
        activeStep = nil
    }

    private func save() {
        var candidate = recipe
        if !advanced { candidate.steps = Recipe.linked(candidate.steps) }
        candidate.name = candidate.name.trimmingCharacters(in: .whitespacesAndNewlines)
        candidate.version += 1
        do {
            _ = try Planner.build(recipe: candidate, target: .now, kind: .oven, zone: TimeZone.current.identifier,
                                  temperature: KitchenTemperature(), cooling: 0)
            try store.saveRecipe(candidate, entitlement: entitlement)
            saved()
        } catch PlanError.locked { locked() }
        catch { store.status = Display.message(error) }
    }
}

struct CodePanel: View {
    @ObservedObject var store: BakeStore
    var entitlement: Entitlement
    var close: () -> Void
    var locked: () -> Void
    var didImport: () -> Void
    @State private var code = ""
    @State private var candidate: Recipe?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("code.import"), id: "code", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(L.t("code.hint")).font(.subheadline).foregroundStyle(Theme.muted)
                    TextField(L.t("code.field"), text: $code, axis: .vertical)
                        .lineLimit(2...4).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .textFieldStyle(.roundedBorder).focused($editing).accessibilityIdentifier("code.field")
                        .onChange(of: code) { _, _ in candidate = nil }
                    ActionButton(title: L.t("code.paste"), symbol: "doc.on.clipboard", id: "code.paste", primary: false) {
                        code = UIPasteboard.general.string ?? ""
                    }
                    ActionButton(title: L.t("code.preview"), symbol: "eye", id: "code.preview", action: preview)
                    if let candidate { details(candidate) }
                }.padding(13).card().pageMargin().padding(.bottom, 12)
            }.scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if Launch.seed, code.isEmpty { code = Launch.value("-recipe-code") ?? "" }
        }
    }

    private func details(_ recipe: Recipe) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(recipe.title).font(.title3.bold()).accessibilityIdentifier("code.preview-recipe")
            if !recipe.ingredients.isEmpty { Text(recipe.ingredientsLine).font(.caption) }
            ForEach(recipe.steps) { step in
                IconRow(symbol: step.kind.symbol, tint: step.kind.tint, title: step.title, detail: Display.minutes(step.minutes))
            }
            ActionButton(title: L.t(entitlement.hasPro ? "code.apply" : "purchase.title"),
                         symbol: entitlement.hasPro ? "checkmark" : "lock", id: "code.apply") { install(recipe) }
        }
    }

    private func preview() {
        editing = false
        do {
            let recipe = try RecipeCode.decode(code)
            _ = try Planner.build(recipe: recipe, target: .now, kind: .oven, zone: TimeZone.current.identifier,
                                  temperature: KitchenTemperature(), cooling: 0)
            guard !store.data.recipes.contains(where: { RecipeCode.equivalent($0, recipe) }) else {
                throw PlanError.duplicate
            }
            candidate = recipe
            store.status = nil
        } catch {
            candidate = nil
            store.status = Display.message(error)
        }
    }

    private func install(_ recipe: Recipe) {
        do {
            try store.saveRecipe(recipe, entitlement: entitlement)
            didImport()
        } catch PlanError.locked { locked() }
        catch { store.status = Display.message(error) }
    }
}
