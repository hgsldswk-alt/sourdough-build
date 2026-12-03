import SwiftUI

enum Theme {
    static let accent = Color(rgb: 0xA0612B)
    static let dark = Color(rgb: 0x74451F)
    static let cream = Color(rgb: 0xF4E6CF)
    static let page = Color(rgb: 0xFBF6EE)
    static let sage = Color(rgb: 0x8DA88A)
    static let clay = Color(rgb: 0xC8673E)
    static let honey = Color(rgb: 0xE3B448)
    static let blue = Color(rgb: 0x9DB7C9)
    static let ink = Color(rgb: 0x332317)
    static let muted = Color(rgb: 0x6B5644)
    static let line = Color(rgb: 0xEBDDCA)
    static let white = Color(rgb: 0xFFFCF8)
    static let hero = LinearGradient(colors: [Color(rgb: 0xF9EAD2), Color(rgb: 0xEAC69A)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
                  blue: Double(rgb & 255) / 255)
    }
}

extension View {
    func card(_ radius: CGFloat = 18) -> some View {
        background(Theme.white, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.line.opacity(0.8)))
            .shadow(color: Theme.ink.opacity(0.06), radius: 10, x: 0, y: 4)
    }

    func pageMargin() -> some View { padding(.horizontal, 17) }
}

struct ActionButton: View {
    var title: String
    var symbol: String? = nil
    var id: String
    var primary = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).accessibilityHidden(true) }
                Text(title).lineLimit(2).multilineTextAlignment(.center)
            }
            .font(.subheadline.weight(.bold))
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 6)
            .background(primary ? Theme.accent : Theme.cream, in: RoundedRectangle(cornerRadius: 14))
            .foregroundStyle(primary ? Color.white : Theme.dark)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }
}

struct IconButton: View {
    var symbol: String
    var label: String
    var id: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Theme.white, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.dark)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

struct PageHeader<Trailing: View>: View {
    var title: String
    var id: String? = nil
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.system(.title2, design: .rounded, weight: .heavy))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id ?? "page.title")
            Spacer(minLength: 4)
            trailing()
        }
        .pageMargin()
        .padding(.top, 4)
        .padding(.bottom, 8)
    }
}

struct StatusPill: View {
    let text: String
    var tint = Theme.honey

    var body: some View {
        Text(text).font(.caption.weight(.bold))
            .padding(.horizontal, 9).padding(.vertical, 5)
            .foregroundStyle(Theme.ink)
            .background(tint.opacity(0.28), in: Capsule())
    }
}

struct StepIcon: View {
    var symbol: String
    var tint: Color
    var size: CGFloat = 38
    var body: some View {
        Image(systemName: symbol).font(.system(size: size * 0.45, weight: .semibold))
            .frame(width: size, height: size)
            .foregroundStyle(Theme.ink)
            .background(tint.opacity(0.32), in: RoundedRectangle(cornerRadius: size * 0.29))
            .accessibilityHidden(true)
    }
}

struct IconRow: View {
    var symbol: String
    var tint: Color
    var title: String
    var detail: String? = nil
    var chevron = false

    var body: some View {
        HStack(spacing: 10) {
            StepIcon(symbol: symbol, tint: tint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.bold)).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.caption).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 0)
            if chevron {
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.dark)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 5)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

extension StepKind {
    var symbol: String {
        switch self {
        case .feed: "mason.jar"
        case .autolyse, .mix: "bowl"
        case .fold: "hand.raised"
        case .bulk: "hourglass"
        case .shape: "basket"
        case .cold: "snowflake"
        case .preheat, .bake: "oven"
        case .ready: "flame"
        case .cool: "wind"
        case .custom: "clock"
        }
    }

    var tint: Color {
        switch self {
        case .feed, .bulk, .cool: Theme.sage
        case .autolyse, .preheat: Theme.honey
        case .mix, .bake, .shape, .ready: Theme.clay
        case .cold: Theme.blue
        case .fold, .custom: Theme.accent
        }
    }
}

struct NoticeBar: View {
    var text: String
    var dismiss: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "info.circle.fill").accessibilityHidden(true)
            Text(text).font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("status.message")
            Button(action: dismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold)).frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L.t("common.close"))
            .accessibilityIdentifier("status.dismiss")
        }
        .foregroundStyle(Theme.dark)
        .padding(.leading, 12)
        .background(Theme.cream, in: RoundedRectangle(cornerRadius: 12))
        .pageMargin()
        .padding(.bottom, 4)
    }
}
