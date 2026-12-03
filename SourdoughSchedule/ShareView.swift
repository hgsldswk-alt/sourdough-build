import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

enum ShareMaker {
    static let hashtags = "#SourdoughSchedule #酸面包 #サワードウ"
    static var storeLink: String {
        let value = Bundle.main.infoDictionary?["APP_STORE_ID"] as? String ?? "__APP_STORE_ID__"
        if !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) {
            return "https://apps.apple.com/app/id" + value
        }
        return "https://apps.apple.com/us/search?term=Sourdough%20Schedule"
    }

    static func qr(_ link: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(link.utf8)
        filter.correctionLevel = "M"
        guard let result = filter.outputImage else { return nil }
        let scaled = result.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let extent = scaled.extent.insetBy(dx: -32, dy: -32)
        let background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent)
        let bordered = scaled.composited(over: background)
        guard let image = CIContext().createCGImage(bordered, from: extent) else { return nil }
        return UIImage(cgImage: image)
    }

    @MainActor static func write(bake: Bake?, milestone: Bool, dates: Bool, high: Bool, clock24: Bool) throws -> URL {
        guard milestone || bake != nil, let qr = qr(storeLink) else { throw PlanError.invalidAction }
        let renderer = ImageRenderer(content: TimelineCard(bake: bake, milestone: milestone,
                                                          dates: dates, clock24: clock24, qr: qr))
        renderer.proposedSize = ProposedViewSize(width: 540, height: 675)
        renderer.scale = high ? 4 : 2
        renderer.isOpaque = true
        guard let png = renderer.uiImage?.pngData() else { throw PlanError.invalidAction }
        let directory = FileManager.default.temporaryDirectory.appending(path: "Sourdough-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: milestone ? "Ten-Sourdough-Bakes.png" : "Sourdough-Schedule.png")
        try png.write(to: url, options: .atomic)
        return url
    }
}

struct SharePanel: View {
    @ObservedObject var store: BakeStore
    let bake: Bake?
    let milestone: Bool
    let pro: Bool
    var close: () -> Void
    var locked: () -> Void
    @State private var dates = false
    @State private var url: URL?
    @State private var image: UIImage?
    @State private var high = false
    @State private var busy = false

    private var key: String { "\(bake?.id.uuidString ?? "ten")-\(bake?.revision ?? 0)-\(dates)-\(store.data.preferences.clock24)" }
    private var highAllowed: Bool {
        store.data.previews.allows(.highResolution, pro: pro) || store.data.hdExportKey == key
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t(milestone ? "milestone.title" : "share.title"), id: "share", close: close)
            ScrollView {
                VStack(spacing: 12) {
                    if let image {
                        Image(uiImage: image).resizable().interpolation(.high).scaledToFit()
                            .frame(maxWidth: 316)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .accessibilityLabel(L.t("share.preview"))
                            .accessibilityIdentifier("share.preview")
                    } else if busy { ProgressView() }
                    if !milestone {
                        Toggle(L.t("share.dates"), isOn: $dates).accessibilityIdentifier("share.dates")
                        Text(L.t("share.privacy")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    Text(high ? "2160 × 2700" : "1080 × 1350")
                        .font(.caption.monospacedDigit()).foregroundStyle(Theme.muted)
                        .accessibilityIdentifier("share.dimensions")
                    if !milestone {
                        if !pro, store.data.previews.available(.highResolution) {
                            Text(L.t("purchase.preview-once")).font(.caption).foregroundStyle(Theme.muted)
                        }
                        ActionButton(title: L.t(highAllowed ? "share.hd" : "purchase.title"), symbol: "photo",
                                     id: "share.hd", primary: false) {
                            if highAllowed { render(highResolution: true) } else { locked() }
                        }.disabled(busy || high)
                    }
                }.pageMargin().padding(.bottom, 12)
            }
            if let url {
                ShareLink(item: url) {
                    Label(L.t("share.send"), systemImage: "square.and.arrow.up")
                        .font(.subheadline.weight(.bold)).frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white)
                        .background(Theme.dark, in: RoundedRectangle(cornerRadius: 14))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("share.send")
                .pageMargin().padding(.vertical, 8)
            }
        }
        .task(id: dates) {
            await Task.yield()
            if !Task.isCancelled { render(highResolution: false) }
        }
    }

    private func render(highResolution: Bool) {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let generated = try ShareMaker.write(bake: bake, milestone: milestone, dates: dates, high: highResolution,
                                                 clock24: store.data.preferences.clock24)
            guard let preview = UIImage(contentsOfFile: generated.path) else { throw PlanError.invalidAction }
            var displayed = false
            defer { if !displayed { try? FileManager.default.removeItem(at: generated.deletingLastPathComponent()) } }
            if highResolution, !pro, store.data.hdExportKey != key {
                let export = key
                guard store.save({ state in
                    state.hdExportKey = export
                    state.previews.complete(.highResolution, presented: true)
                }) else { return }
            }
            if let old = url { try? FileManager.default.removeItem(at: old.deletingLastPathComponent()) }
            url = generated
            image = preview
            high = highResolution
            displayed = true
        } catch { store.status = L.t("error.share") }
    }
}

private struct TimelineCard: View {
    let bake: Bake?
    let milestone: Bool
    let dates: Bool
    let clock24: Bool
    let qr: UIImage

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L.t("app.title")).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.dark)
                    Text(L.t(milestone ? "milestone.title" : "share.title"))
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                        .lineLimit(2).minimumScaleFactor(0.75)
                    if let bake, !milestone { Text(bake.recipe.title).font(.system(size: 15, weight: .semibold)) }
                }
                Spacer(minLength: 6)
                Image("heroLoaf")
                    .resizable().scaledToFit()
                    .frame(width: 123, height: 84)
                    .accessibilityHidden(true)
            }
            .padding(.bottom, 9)
            if milestone {
                Spacer()
                Text("10").font(.system(size: 135, weight: .heavy, design: .rounded)).foregroundStyle(Theme.dark)
                Text(L.t("milestone.detail")).font(.system(size: 20, weight: .semibold))
                Spacer()
            } else if let bake {
                timeline(bake)
                Spacer(minLength: 8)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(ShareMaker.hashtags)
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.dark)
                        .lineLimit(2)
                    Text(L.t("share.scan")).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 7)
                Image(uiImage: qr).interpolation(.none).resizable().scaledToFit()
                    .frame(width: 67, height: 67).padding(7).background(.white)
            }
        }
        .padding(21)
        .foregroundStyle(Theme.ink)
        .frame(width: 540, height: 675)
        .background(Theme.page)
        .overlay(RoundedRectangle(cornerRadius: 0).strokeBorder(Theme.hero, lineWidth: 9))
        .environment(\.colorScheme, .light)
    }

    private func timeline(_ bake: Bake) -> some View {
        let start = bake.calendar.startOfDay(for: bake.steps.first?.due ?? bake.oven)
        let rowHeight = Swift.min(32, 425.0 / CGFloat(Swift.max(1, bake.steps.count)))
        return VStack(spacing: 0) {
            ForEach(bake.steps) { step in
                let offset = bake.calendar.dateComponents([.day], from: start,
                                                           to: bake.calendar.startOfDay(for: step.due)).day ?? 0
                HStack(spacing: 7) {
                    Text(dates ? Display.date(step.due, zone: bake.kitchenZone) : L.f("share.day", offset + 1))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 62, alignment: .leading)
                    Text(Display.clock(step.due, zone: bake.kitchenZone, clock24: clock24))
                        .monospacedDigit().frame(width: 82, alignment: .leading)
                    Circle().fill(step.template.kind.tint).frame(width: 8, height: 8)
                    Text(step.title(in: bake)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                }
                .font(.system(size: rowHeight < 20 ? 11 : 14, weight: .semibold))
                .frame(height: rowHeight)
                .padding(.horizontal, 9)
                .background(offset.isMultiple(of: 2) ? Theme.cream.opacity(0.5) : Theme.white)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}
