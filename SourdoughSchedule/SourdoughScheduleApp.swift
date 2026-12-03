import SwiftUI
import StoreKit
import UIKit

@main
struct SourdoughScheduleApp: App {
    @UIApplicationDelegateAdaptor(NotificationDelegate.self) private var notificationDelegate
    @StateObject private var store = BakeStore()
    @StateObject private var purchases = Purchases()

    var body: some Scene {
        WindowGroup {
            KitchenView(store: store, purchases: purchases)
                .preferredColorScheme(.light)
                .tint(Theme.dark)
        }
    }
}

enum KitchenTab: String, CaseIterable {
    case home, schedule, recipes

    var title: String {
        switch self {
        case .home: L.t("tab.home")
        case .schedule: L.t("tab.schedule")
        case .recipes: L.t("tab.recipes")
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .schedule: "calendar"
        case .recipes: "book.closed"
        }
    }
}

enum Panel: String, Identifiable {
    case newBake, adjust, temperature, step, recipe, code, settings, history, note, starter, share
    var id: String { rawValue }
}

@MainActor
struct KitchenView: View {
    @ObservedObject var store: BakeStore
    @ObservedObject var purchases: Purchases
    @Environment(\.scenePhase) var phase
    @Environment(\.requestReview) var requestReview

    @State var tab: KitchenTab = .home
    @State var panel: Panel?
    @State var presentingPaywall = false
    @State var selectedStep: String?
    @State var temperatureOffset = 0
    @State var draftRecipe: Recipe?
    @State var draftNote: BakeNote?
    @State var milestoneShare = false
    @State var showSettingsAfterSchedule = false

    var pro: Bool { purchases.hasPro }
    var now: Date { Launch.seed ? Demo.now : .now }

    var body: some View {
        VStack(spacing: 0) {
            switch tab {
            case .home:
                HomeView(store: store, pro: pro, now: now, start: openNew, open: show, step: openStep,
                         schedule: { switchTab(.schedule) }, share: openShare)
            case .schedule:
                ScheduleView(store: store, now: now, step: openStep,
                             start: openNew, availability: {
                    showSettingsAfterSchedule = true
                    show(.settings)
                }, share: { openShare(false) })
            case .recipes:
                RecipesView(store: store, pro: pro, open: show, add: addRecipe, editTemperature: openTemperature,
                            edit: { recipe in
                    draftRecipe = recipe
                    show(.recipe)
                })
            }
            if let status = store.status { NoticeBar(text: status) { store.status = nil } }
            tabBar
        }
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page.ignoresSafeArea())
        .fullScreenCover(isPresented: coverVisible) {
            ZStack {
                if panel != nil {
                    VStack(spacing: 0) {
                        panelContent
                        if let status = store.status { NoticeBar(text: status) { store.status = nil } }
                    }
                    .accessibilityHidden(presentingPaywall)
                    .allowsHitTesting(!presentingPaywall)
                }
                if presentingPaywall {
                    Paywall(purchases: purchases, close: dismissPaywall)
                        .background(Theme.page.ignoresSafeArea())
                }
            }
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.page.ignoresSafeArea())
            .interactiveDismissDisabled()
        }
        .task {
            if Launch.screenshots, !Launch.has("-paywall"), store.current == nil {
                Demo.populate(store)
            }
            if Launch.seed, Launch.has("-paywall") {
                lock()
            } else if !Launch.freePeriod && !Launch.skipFirstPaywall && !store.data.seenPaywall {
                if store.save({ $0.seenPaywall = true }) { lock() }
            }
            await purchases.start()
            store.reconcile(pro: pro)
            receiveNotification()
        }
        .onChange(of: pro) { _, owned in store.reconcile(pro: owned) }
        .onChange(of: phase) { _, next in
            if next == .active {
                Task {
                    await purchases.refresh()
                    store.reconcile(pro: pro)
                    receiveNotification()
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NotificationDelegate.received)) { _ in receiveNotification() }
        .task(id: reviewKey) { await checkReview() }
        .task(id: store.status) {
            guard let message = store.status else { return }
            UIAccessibility.post(notification: .announcement, argument: message)
            if !Launch.seed, message == L.t("status.bake-done") {
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { store.status = nil }
            }
        }
        .task(id: phase) {
            guard phase == .active, !Launch.seed else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                if !Task.isCancelled { store.reconcile(pro: pro) }
            }
        }
    }

    private var coverVisible: Binding<Bool> {
        Binding(get: { panel != nil || presentingPaywall }, set: { if !$0 { close() } })
    }

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(KitchenTab.allCases, id: \.rawValue) { item in
                Button { switchTab(item) } label: {
                    VStack(spacing: 3) {
                        Image(systemName: item.symbol).font(.system(size: 18, weight: .semibold))
                        Text(item.title).font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(tab == item ? Theme.dark : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 49)
                    .background {
                        if tab == item {
                            RoundedRectangle(cornerRadius: 15).fill(Theme.cream).padding(.horizontal, 14)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == item ? .isSelected : [])
                .accessibilityIdentifier("tab.\(item.rawValue)")
            }
        }
        .padding(.vertical, 5)
        .background(alignment: .top) {
            Theme.white.ignoresSafeArea(edges: .bottom)
            Rectangle().fill(Theme.line).frame(height: 1).frame(maxHeight: .infinity, alignment: .top)
        }
    }

    @ViewBuilder
    private var panelContent: some View {
        switch panel {
        case .newBake:
            NewBakeView(store: store, entitlement: purchases.entitlement, now: now,
                        close: close, locked: lock) {
                close()
                tab = .home
                store.status = L.t("status.started")
                Task { await store.requestRemindersIfNeeded(pro: pro) }
            }
        case .adjust:
            if let bake = store.current {
                AdjustView(store: store, bake: bake, pro: pro, now: now, close: close,
                           temperature: { show(.temperature) }, moveToSchedule: { close(); switchTab(.schedule) })
            }
        case .temperature:
            TemperaturePanel(store: store, pro: pro, now: now, initialDelta: temperatureOffset,
                             close: close, locked: lock)
        case .step:
            if let bake = store.current, let item = bake.steps.first(where: { $0.id == selectedStep }) {
                StepPanel(bake: bake, step: item, prefs: store.data.preferences, close: close,
                          complete: { align in
                    close()
                    store.complete(item.id, bakeID: bake.id, now: now, align: align, pro: pro)
                }, snooze: {
                    close()
                    store.snooze(item.id, bakeID: bake.id, now: now, pro: pro)
                })
            }
        case .recipe:
            if let draftRecipe {
                RecipeEditor(recipe: draftRecipe, store: store, entitlement: purchases.entitlement, close: close,
                             locked: lock, saved: { close(); store.status = L.t("status.saved") })
            }
        case .code:
            CodePanel(store: store, entitlement: purchases.entitlement, close: close, locked: lock,
                      didImport: { close(); store.status = L.t("status.imported") })
        case .settings:
            SettingsPanel(store: store, pro: pro, availability: showSettingsAfterSchedule,
                          close: close, open: show, buy: lock, restore: { await purchases.restore(); store.status = purchases.message })
        case .history:
            HistoryPanel(store: store, pro: pro, close: close, locked: lock) { note in
                draftNote = note
                show(.note)
            }
        case .note:
            if let draftNote {
                NotePanel(note: draftNote, store: store, pro: pro, close: { show(.history) }) {
                    show(.history)
                    store.status = L.t("status.saved")
                }
            }
        case .starter:
            StarterPanel(store: store, pro: pro, close: close, locked: lock)
        case .share:
            SharePanel(store: store, bake: store.shareable, milestone: milestoneShare, pro: pro, close: close, locked: lock)
        case nil:
            Color.clear
        }
    }

    func switchTab(_ tab: KitchenTab) {
        store.status = nil
        self.tab = tab
    }

    func show(_ destination: Panel) {
        store.status = nil
        if destination == .temperature { temperatureOffset = 0 }
        panel = destination
    }

    func openTemperature(_ delta: Int) {
        show(.temperature)
        temperatureOffset = delta
    }

    func close() {
        panel = nil
        presentingPaywall = false
        showSettingsAfterSchedule = false
    }

    func lock() {
        store.status = nil
        presentingPaywall = true
    }

    func dismissPaywall() {
        presentingPaywall = false
    }

    func openNew() {
        guard purchases.entitlement.allowsBake(activeCount: store.data.bakes.count) else { lock(); return }
        show(.newBake)
    }

    func addRecipe(_ template: Recipe?) {
        guard purchases.entitlement.allowsRecipe(custom: true, count: 2) else { lock(); return }
        if var template {
            template.name = L.f("recipe.copy-name", template.title)
            template.id = UUID()
            template.preset = nil
            draftRecipe = template
        } else {
            draftRecipe = .blank(name: L.t("recipe.untitled"))
        }
        show(.recipe)
    }

    func openStep(_ step: StepRun, in bake: Bake) {
        if store.current?.id != bake.id { store.select(bake.id) }
        tab = .home
        selectedStep = step.id
        show(.step)
    }

    func openShare(_ milestone: Bool) {
        milestoneShare = milestone
        show(.share)
    }

    private var reviewKey: String {
        "\(store.data.completed)-\(phase)-\(tab.rawValue)-\(panel?.rawValue ?? "")-\(presentingPaywall)-\(store.status ?? "")"
    }

    private func checkReview() async {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        guard !Launch.seed, phase == .active, tab == .home, panel == nil, !presentingPaywall, store.status == nil,
              store.current == nil, store.data.completed >= 3, store.data.reviewVersion != version,
              store.data.completionDays.count >= 3,
              let first = store.data.firstCompletion,
              now.timeIntervalSince(first) >= 7 * 86_400 else { return }
        try? await Task.sleep(for: .seconds(2))
        guard !Task.isCancelled, store.save({ $0.reviewVersion = version }) else { return }
        requestReview()
    }

    private func receiveNotification() {
        guard let (action, items) = NotificationDelegate.pending else { return }
        NotificationDelegate.pending = nil
        if let item = items.first {
            if action == BakeNotifications.complete {
                store.complete(item.step, bakeID: item.bake, align: true, pro: pro, expectedRevision: item.revision)
            } else if action == BakeNotifications.snooze {
                store.snooze(item.step, bakeID: item.bake, pro: pro, expectedRevision: item.revision)
            } else {
                store.select(item.bake)
            }
        }
        tab = .home
    }
}

enum Demo {
    static let zone = "UTC"
    static let now = Date(timeIntervalSince1970: 1_796_462_700)

    @MainActor static func populate(_ store: BakeStore) {
        let kitchen = KitchenClock.calendar(zone)
        guard let target = kitchen.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 9)),
              var bake = try? Planner.build(recipe: store.recipe, target: target, kind: .oven, zone: zone,
                                            temperature: KitchenTemperature(), cooling: 60) else { return }
        for index in bake.steps.indices where bake.steps[index].due < now {
            bake.steps[index].doneAt = bake.steps[index].due
        }
        _ = store.save { data in
            data.bakes = [bake]
            data.selected = bake.id
            data.preferences.clock24 = true
        }
    }
}
