import Foundation

extension Recipe {
    var title: String {
        if preset == "country" { return L.t("recipe.country") }
        if preset == "weekday" { return L.t("recipe.weekday") }
        if preset == "overnight" { return L.t("recipe.overnight") }
        return name
    }

    var ingredientsLine: String { ingredientsLine(scale: 1) }

    func ingredientsLine(scale: Double) -> String {
        ingredients.map { L.f("units.grams", $0.title, Int(($0.grams > 0 ? Double($0.grams) * scale : 0).rounded())) }
            .joined(separator: " · ")
    }

    var bakerLine: String? {
        var flour = 0, water = 0, starter = 0, salt = 0
        for item in ingredients where item.grams > 0 {
            switch item.role {
            case .flour: flour += item.grams
            case .water: water += item.grams
            case .starter: starter += item.grams
            case .salt: salt += item.grams
            case nil: break
            }
        }
        guard flour > 0, water > 0 else { return nil }
        func percent(_ part: Int) -> Int { Int((Double(part) * 100 / Double(flour)).rounded()) }
        let half = Double(starter) / 2
        let actual = Int(((Double(water) + half) * 100 / (Double(flour) + half)).rounded())
        var parts = [L.f("baker.hydration", percent(water))]
        if starter > 0 { parts.append(L.f("baker.starter", percent(starter))) }
        if salt > 0 {
            let value = Double(salt) * 100 / Double(flour)
            parts.append(L.f("baker.salt", String(format: "%.1f", value)))
        }
        if starter > 0 { parts.append(L.f("baker.actual", actual)) }
        return parts.joined(separator: " · ")
    }
}

enum IngredientRole { case flour, water, starter, salt }

extension Ingredient {
    var title: String {
        switch name {
        case "flour": L.t("ingredient.flour")
        case "wheat": L.t("ingredient.wheat")
        case "water": L.t("ingredient.water")
        case "salt": L.t("ingredient.salt")
        case "starter": L.t("ingredient.starter")
        default: name
        }
    }

    var role: IngredientRole? {
        switch name {
        case "flour", "wheat": return .flour
        case "water": return .water
        case "starter": return .starter
        case "salt": return .salt
        default: break
        }
        let text = name.lowercased()
        if ["starter", "levain", "酵种", "酵種", "酵母種", "天然酵母", "老面", "鲁邦", "魯邦"].contains(where: text.contains) { return .starter }
        if ["salt", "盐", "鹽", "塩"].contains(where: text.contains) { return .salt }
        if ["water", "milk", "水", "牛奶", "牛乳"].contains(where: text.contains) { return .water }
        if ["flour", "粉"].contains(where: text.contains) { return .flour }
        return nil
    }
}

extension StepKind {
    var title: String {
        switch self {
        case .feed: L.t("step.feed")
        case .autolyse: L.t("step.autolyse")
        case .mix: L.t("step.mix")
        case .fold: L.t("step.fold")
        case .bulk: L.t("step.bulk")
        case .shape: L.t("step.shape")
        case .cold: L.t("step.cold")
        case .preheat: L.t("step.preheat")
        case .bake: L.t("step.bake")
        case .ready: L.t("step.ready")
        case .cool: L.t("step.cool")
        case .custom: L.t("step.custom")
        }
    }

    var hint: String {
        switch self {
        case .feed: L.t("hint.feed")
        case .autolyse: L.t("hint.autolyse")
        case .mix: L.t("hint.mix")
        case .fold: L.t("hint.fold")
        case .bulk: L.t("hint.bulk")
        case .shape: L.t("hint.shape")
        case .cold: L.t("hint.cold")
        case .preheat: L.t("hint.preheat")
        case .bake: L.t("hint.bake")
        case .ready: L.t("hint.ready")
        case .cool: L.t("hint.cool")
        case .custom: L.t("hint.custom")
        }
    }
}

extension StepTemplate {
    var title: String { name ?? kind.title }
}

extension StepRun {
    var title: String { template.title }
    func title(in bake: Bake) -> String {
        guard template.kind == .fold else { return title }
        let folds = bake.steps.filter { $0.template.kind == .fold }
        let index = (folds.firstIndex(where: { $0.id == id }) ?? 0) + 1
        return L.f("step.fold-count", index, folds.count)
    }

    func hint(in bake: Bake) -> String {
        if template.kind == .feed, let ratio = bake.recipe.feedRatio, ratio.count == 3 {
            return L.f("hint.ratio", ratio[0], ratio[1], ratio[2])
        }
        return template.kind.hint
    }
}

enum Display {
    static func clock(_ date: Date, zone: String, clock24: Bool, offset: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.setLocalizedDateFormatFromTemplate(clock24 ? "HHmm" : "hm")
        let time = formatter.string(from: date)
        guard offset, let timeZone = formatter.timeZone else { return time }
        let minutes = timeZone.secondsFromGMT(for: date) / 60
        return time + " UTC" + String(format: "%@%02d:%02d", minutes < 0 ? "-" : "+", abs(minutes) / 60, abs(minutes) % 60)
    }

    static func day(_ date: Date, zone: String, withDate: Bool = false) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.setLocalizedDateFormatFromTemplate(withDate ? "EEEMd" : "EEEE")
        return formatter.string(from: date)
    }

    static func date(_ date: Date, zone: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = .current
        formatter.timeZone = TimeZone(identifier: zone)
        formatter.setLocalizedDateFormatFromTemplate("Md")
        return formatter.string(from: date)
    }

    static func temperature(_ value: Double, fahrenheit: Bool) -> String {
        (fahrenheit ? KitchenTemperature.fahrenheit(value) : value)
            .formatted(.number.precision(.fractionLength(0...1))) + (fahrenheit ? "°F" : "°C")
    }

    static func minutes(_ value: Int) -> String {
        let magnitude = abs(value)
        if magnitude < 60 { return L.f("units.minutes", magnitude) }
        return L.f("units.hours", magnitude / 60, magnitude % 60)
    }

    static func difference(_ seconds: TimeInterval) -> String? {
        let minutes = Int((seconds / 60).rounded())
        guard minutes != 0 else { return nil }
        return L.f(minutes > 0 ? "bake.later" : "bake.earlier", Display.minutes(minutes))
    }

    static func message(_ problem: Error) -> String {
        switch problem as? PlanError {
        case .invalidRecipe: L.t("error.recipe")
        case .temperature: L.t("error.temperature")
        case .foldConflict: L.t("error.folds")
        case .invalidCode: L.t("error.code")
        case .duplicate: L.t("error.duplicate")
        case .locked: L.t("purchase.title")
        case .storage: L.t("error.storage")
        default: L.t("error.action")
        }
    }
}
