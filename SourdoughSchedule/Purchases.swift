import Combine
import Foundation
import StoreKit

@MainActor
final class Purchases: ObservableObject {
    @Published private(set) var entitlement = Entitlement()
    @Published private(set) var ready = false
    @Published private(set) var proProduct: Product?
    @Published private(set) var busy = false
    @Published private(set) var loading = false
    @Published var message: String?

    private let proID = "com.hgsldswk.sourdough.pro"
    private var listener: Task<Void, Never>?
    private var revision = 0

    deinit { listener?.cancel() }

    var hasPro: Bool { entitlement.hasPro }
    var displayPrice: String? {
        if Launch.screenshots { return L.t("purchase.screenshot-price") }
        return proProduct?.displayPrice
    }

    func start() async {
        guard !ready else { return }
        if !Launch.seed, !Launch.freePeriod {
            listener = Task { [weak self] in
                for await result in StoreKit.Transaction.updates {
                    guard !Task.isCancelled, let self else { return }
                    if case .verified(let transaction) = result, transaction.productID == self.proID {
                        await self.apply(transaction)
                    }
                }
            }
            await refresh()
        }
        ready = true
    }

    func refresh() async {
        guard !Launch.seed, !Launch.freePeriod else { return }
        revision += 1
        let stamp = revision
        var pro = false
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == proID,
               transaction.revocationDate == nil, !transaction.isUpgraded {
                pro = true
            }
        }
        guard revision == stamp else { return }
        entitlement.purchasedPro = pro
    }

    func loadProProduct() async {
        guard !Launch.seed, !Launch.freePeriod, proProduct == nil, !loading, !busy else { return }
        loading = true
        defer { loading = false }
        message = nil
        do {
            proProduct = try await Product.products(for: [proID]).first {
                $0.id == proID && $0.type == .nonConsumable
            }
            if proProduct == nil { message = L.t("purchase.catalog-error") }
        } catch { message = L.t("purchase.catalog-error") }
    }

    func purchasePro() async {
        guard !busy, let proProduct else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            switch try await proProduct.purchase() {
            case .success(.verified(let transaction)): await apply(transaction)
            case .success(.unverified): message = L.t("purchase.verify-error")
            case .pending: message = L.t("purchase.pending")
            case .userCancelled: break
            @unknown default: message = L.t("purchase.verify-error")
            }
        } catch { message = L.t("purchase.error") }
    }

    func restore() async {
        guard !busy, !Launch.freePeriod, !Launch.seed else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            message = L.t(hasPro ? "purchase.restored" : "purchase.none")
        } catch { message = L.t("purchase.restore-error") }
    }

    private func apply(_ transaction: StoreKit.Transaction) async {
        guard transaction.productID == proID, transaction.productType == .nonConsumable else { return }
        revision += 1
        let valid = transaction.revocationDate == nil && !transaction.isUpgraded
        entitlement.purchasedPro = valid
        await transaction.finish()
        if !valid { await refresh() }
    }
}
