import Foundation

enum Launch {
    static let freePeriod = false

    static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static func has(_ flag: String) -> Bool { arguments.contains(flag) }
    static func value(_ flag: String) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    static var seed: Bool {
        #if DEBUG
        return has("-seed")
        #else
        return false
        #endif
    }

    static var screenshots: Bool { seed && has("-store-shots") }
    static var skipFirstPaywall: Bool {
        #if DEBUG
        return has("-skip-first-paywall")
        #else
        return false
        #endif
    }
}

enum L {
    static func t(_ key: String) -> String { NSLocalizedString(key, comment: "") }
    static func f(_ key: String, _ values: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: values)
    }
}
