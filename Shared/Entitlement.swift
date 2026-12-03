import Foundation

struct Entitlement: Equatable {
    var purchasedPro = false
    var hasPro: Bool { Launch.freePeriod || purchasedPro }

    func allowsRecipe(custom: Bool, count: Int) -> Bool { hasPro || (!custom && count <= 1) }
    func allowsBake(activeCount: Int) -> Bool { hasPro || activeCount == 0 }
}

enum SampleFeature: String, Codable {
    case temperature, history, highResolution
}

struct Previews: Codable {
    private(set) var used: Set<SampleFeature> = []

    func available(_ feature: SampleFeature) -> Bool { !used.contains(feature) }
    func allows(_ feature: SampleFeature, pro: Bool) -> Bool { pro || available(feature) }

    @discardableResult
    mutating func complete(_ feature: SampleFeature, presented: Bool, pro: Bool = false) -> Bool {
        guard presented, !pro else { return false }
        return used.insert(feature).inserted
    }
}
