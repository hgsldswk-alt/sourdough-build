import Foundation

enum StepKind: String, Codable, CaseIterable {
    case feed, autolyse, mix, fold, bulk, shape, cold, preheat, bake, ready, cool, custom
    var isCheck: Bool { self == .bulk || self == .cool }
    var handsOn: Bool { !isCheck }
}

struct Ingredient: Codable, Equatable, Identifiable {
    var id = UUID()
    var name: String
    var grams: Int
}

struct StepTemplate: Codable, Equatable, Identifiable {
    var id: String
    var kind: StepKind
    var name: String? = nil
    var minutes: Int
    var anchor: String? = nil
    var offset: Int? = nil
    var referenceC: Double? = nil
    var range: [Int]? = nil
    var reminder = true
}

struct Recipe: Codable, Equatable, Identifiable {
    var id: UUID
    var preset: String?
    var name: String
    var version = 1
    var ingredients: [Ingredient]
    var steps: [StepTemplate]
    var feedRatio: [Int]? = nil

    static let presets: [Recipe] = [
        preset("country", id: 1, flour: 450, wheat: 50, water: 350, salt: 10, starter: 100,
               feed: 480, ratio: [20, 40, 40], bulk: 240, temperature: 24, cold: 720, range: [480, 960]),
        preset("weekday", id: 2, flour: 400, wheat: 70, water: 340, salt: 9, starter: 85,
               feed: 630, ratio: [5, 40, 40], bulk: 210, temperature: 25, cold: 570, range: [480, 960]),
        preset("overnight", id: 3, flour: 450, wheat: 50, water: 350, salt: 10, starter: 100,
               feed: 710, ratio: [10, 45, 45], bulk: 360, temperature: 22, cold: 985, range: [720, 1200])
    ]

    private static func preset(_ name: String, id: Int, flour: Int, wheat: Int, water: Int, salt: Int,
                               starter: Int, feed: Int, ratio: [Int], bulk: Int, temperature: Double,
                               cold: Int, range: [Int]) -> Recipe {
        let ingredients = zip(["flour", "wheat", "water", "salt", "starter"], [flour, wheat, water, salt, starter])
            .map { Ingredient(name: $0.0, grams: $0.1) }
        let steps: [StepTemplate] = [
            .init(id: "feed", kind: .feed, minutes: feed, anchor: "mix"),
            .init(id: "autolyse", kind: .autolyse, minutes: 30, anchor: "mix"),
            .init(id: "mix", kind: .mix, minutes: 0, anchor: "bulk"),
            .init(id: "fold1", kind: .fold, minutes: 0, anchor: "mix", offset: 30),
            .init(id: "fold2", kind: .fold, minutes: 0, anchor: "mix", offset: 60),
            .init(id: "fold3", kind: .fold, minutes: 0, anchor: "mix", offset: 90),
            .init(id: "bulk", kind: .bulk, minutes: bulk, anchor: "shape", referenceC: temperature),
            .init(id: "shape", kind: .shape, minutes: 30, anchor: "cold"),
            .init(id: "cold", kind: .cold, minutes: cold, anchor: "bake", range: range),
            .init(id: "preheat", kind: .preheat, minutes: 45, anchor: "bake"),
            .init(id: "bake", kind: .bake, minutes: 45)
        ]
        return Recipe(id: UUID(uuidString: "BEAD0000-0000-4000-8000-00000000000\(id)")!,
                      preset: name, name: "", ingredients: ingredients, steps: steps, feedRatio: ratio)
    }

    static func blank(name: String) -> Recipe {
        Recipe(id: UUID(), preset: nil, name: name, ingredients: [],
               steps: [.init(id: UUID().uuidString, kind: .bake, minutes: 45)])
    }

    static func linked(_ steps: [StepTemplate]) -> [StepTemplate] {
        steps.enumerated().map { index, value in
            var step = value
            step.anchor = steps.indices.contains(index + 1) ? steps[index + 1].id : nil
            step.offset = nil
            return step
        }
    }
}

enum PlanError: Error, Equatable {
    case invalidRecipe, temperature, foldConflict, invalidCode, duplicate, locked, invalidAction, storage
}

enum RecipeCode {
    private struct Envelope: Codable {
        let v: Int
        let name: String
        let ingredients: [Ingredient]
        let steps: [StepTemplate]
        let feedRatio: [Int]?
    }

    static func encode(_ recipe: Recipe) throws -> String {
        try validate(recipe)
        guard validText(recipe.name, limit: 64) else { throw PlanError.invalidRecipe }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(Envelope(v: 1, name: recipe.name, ingredients: recipe.ingredients,
                                               steps: recipe.steps, feedRatio: recipe.feedRatio))
        return "SD1:" + data.base64EncodedString()
    }

    static func decode(_ raw: String) throws -> Recipe {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.utf8.count <= 32_768, text.hasPrefix("SD1:"),
              let data = Data(base64Encoded: String(text.dropFirst(4))),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              hasAllowedKeys(object, ["v", "name", "ingredients", "steps", "feedRatio"]),
              let ingredients = object["ingredients"] as? [[String: Any]],
              let steps = object["steps"] as? [[String: Any]],
              ingredients.allSatisfy({ hasAllowedKeys($0, ["id", "name", "grams"]) }),
              steps.allSatisfy({ hasAllowedKeys($0, ["id", "kind", "name", "minutes", "anchor", "offset",
                                                    "referenceC", "range", "reminder"]) }),
              let payload = try? JSONDecoder().decode(Envelope.self, from: data), payload.v == 1 else {
            throw PlanError.invalidCode
        }
        let recipe = Recipe(id: UUID(), preset: nil, name: payload.name, ingredients: payload.ingredients,
                            steps: payload.steps, feedRatio: payload.feedRatio)
        do { try validate(recipe) } catch { throw PlanError.invalidCode }
        return recipe
    }

    static func validate(_ recipe: Recipe) throws {
        guard recipe.preset != nil || validText(recipe.name, limit: 64), (1...24).contains(recipe.steps.count),
              recipe.ingredients.count <= 16,
              Set(recipe.steps.map(\.id)).count == recipe.steps.count,
              Set(recipe.ingredients.map(\.id)).count == recipe.ingredients.count,
              recipe.ingredients.allSatisfy({ validText($0.name, limit: 48) && (1...10_000).contains($0.grams) }),
              recipe.feedRatio.map({ $0.count == 3 && $0.allSatisfy { (1...10_000).contains($0) } }) ?? true else {
            throw PlanError.invalidRecipe
        }
        let lookup = Dictionary(uniqueKeysWithValues: recipe.steps.map { ($0.id, $0) })
        guard recipe.steps.filter({ $0.anchor == nil }).count == 1,
              recipe.steps.first(where: { $0.anchor == nil })?.offset == nil else { throw PlanError.invalidRecipe }
        for step in recipe.steps {
            guard validText(step.id, limit: 64), step.name.map({ validText($0, limit: 48) }) ?? true,
                  (0...2_880).contains(step.minutes), step.offset.map({ (0...2_880).contains($0) }) ?? true,
                  step.referenceC.map({
                      $0.isFinite && (18...28).contains($0) && step.minutes > 0 && step.offset == nil
                          && [.bulk, .feed, .custom].contains(step.kind)
                  }) ?? true,
                  step.range.map({ $0.count == 2 && (0...2_880).contains($0[0]) && (0...2_880).contains($0[1])
                      && $0[0] <= step.minutes && step.minutes <= $0[1] }) ?? true else {
                throw PlanError.invalidRecipe
            }
            var visited: Set<String> = [step.id]
            var anchor = step.anchor
            while let key = anchor {
                guard visited.insert(key).inserted, let target = lookup[key] else { throw PlanError.invalidRecipe }
                anchor = target.anchor
            }
        }
    }

    static func equivalent(_ lhs: Recipe, _ rhs: Recipe) -> Bool {
        lhs.name == rhs.name && lhs.steps == rhs.steps && lhs.feedRatio == rhs.feedRatio
            && lhs.ingredients.map { "\($0.name):\($0.grams)" } == rhs.ingredients.map { "\($0.name):\($0.grams)" }
    }

    private static func validText(_ text: String, limit: Int) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= limit
            && text.rangeOfCharacter(from: .controlCharacters) == nil
    }

    private static func hasAllowedKeys(_ object: [String: Any], _ allowed: Set<String>) -> Bool {
        Set(object.keys).isSubset(of: allowed)
    }
}
