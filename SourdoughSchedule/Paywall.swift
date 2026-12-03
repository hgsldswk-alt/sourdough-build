import SwiftUI

struct Paywall: View {
    @ObservedObject var purchases: Purchases
    var close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                IconButton(symbol: "xmark", label: L.t("common.close"), id: "paywall.close", action: close)
            }
            .pageMargin().padding(.top, 4).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    hero
                    VStack(spacing: 0) {
                        feature("books.vertical", Theme.honey, L.t("purchase.multiple"), L.t("purchase.multiple-detail"))
                        Divider()
                        feature("thermometer.medium", Theme.blue, L.t("purchase.temperature"), L.t("purchase.temperature-detail"))
                        Divider()
                        feature("book.closed", Theme.sage, L.t("purchase.history"), L.t("purchase.history-detail"))
                        Divider()
                        feature("mason.jar", Theme.clay, L.t("purchase.starter"), L.t("purchase.starter-detail"))
                        Divider()
                        feature("photo", Theme.honey, L.t("purchase.share"), L.t("purchase.share-detail"))
                    }
                    .padding(.horizontal, 12).card()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("purchase.free-title")).font(.subheadline.bold())
                        Text(L.t("purchase.free")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(13).background(Theme.sage.opacity(0.20), in: RoundedRectangle(cornerRadius: 15))
                }
                .pageMargin().padding(.bottom, 10)
            }
            .scrollIndicators(.hidden)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer
                .padding(.top, 8).pageMargin()
                .background(Theme.page.ignoresSafeArea(edges: .bottom))
        }
        .task { await purchases.loadProProduct() }
        .onChange(of: purchases.hasPro) { _, owned in if owned { close() } }
    }

    private var hero: some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: "lock.open").font(.title3.weight(.semibold)).foregroundStyle(Theme.dark)
                    .accessibilityHidden(true)
                Text(L.t("purchase.title")).font(.system(.title2, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("paywall.title")
                Text(L.t("purchase.one-time")).font(.subheadline.bold()).foregroundStyle(Theme.dark)
                Text(L.t("purchase.no-subscription")).font(.caption).foregroundStyle(Theme.muted)
                if purchases.loading {
                    ProgressView().accessibilityLabel(L.t("purchase.loading"))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image("heroLoaf")
                .resizable().scaledToFit()
                .frame(width: 124, height: 112)
                .accessibilityHidden(true)
        }
        .padding(15).frame(minHeight: 143).background(Theme.hero, in: RoundedRectangle(cornerRadius: 19))
        .clipShape(RoundedRectangle(cornerRadius: 19))
    }

    private func feature(_ symbol: String, _ tint: Color, _ title: String, _ detail: String) -> some View {
        IconRow(symbol: symbol, tint: tint, title: title, detail: detail)
    }

    private var footer: some View {
        VStack(spacing: 5) {
            if let message = purchases.message {
                Text(message).font(.caption).multilineTextAlignment(.center)
                    .accessibilityIdentifier("paywall.message")
            }
            if let price = purchases.displayPrice {
                ActionButton(title: L.f("purchase.price-button", price), symbol: "lock.open", id: "paywall.buy") {
                    Task { await purchases.purchasePro() }
                }
                .disabled(purchases.busy || (purchases.proProduct == nil && !Launch.screenshots))
            } else {
                ActionButton(title: L.t(purchases.loading ? "purchase.loading" : "purchase.retry-price"),
                             symbol: "lock.open", id: "paywall.buy") {
                    Task { await purchases.loadProProduct() }
                }
                .disabled(purchases.loading || purchases.busy || Launch.seed)
            }
            ActionButton(title: L.t("purchase.continue"), id: "paywall.continue", primary: false, action: close)
            Button { Task { await purchases.restore() } } label: {
                Text(L.t("purchase.restore")).font(.footnote.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(purchases.busy)
            .accessibilityIdentifier("paywall.restore")
        }
    }
}
