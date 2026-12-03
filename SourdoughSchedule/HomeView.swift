import SwiftUI

struct HomeView: View {
    @ObservedObject var store: BakeStore
    let pro: Bool
    let now: Date
    var start: () -> Void
    var open: (Panel) -> Void
    var step: (StepRun, Bake) -> Void
    var schedule: () -> Void
    var share: (Bool) -> Void

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L.t("app.title"), id: "home.title") {
                if store.shareable != nil {
                    IconButton(symbol: "square.and.arrow.up", label: L.t("share.title"), id: "home.share") { share(false) }
                }
                IconButton(symbol: "gearshape", label: L.t("settings.title"), id: "home.settings") { open(.settings) }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if store.data.bakes.count > 1 { selectors }
                    if let bake = store.current {
                        hero(bake)
                        if let next = bake.next { nextCard(next, bake: bake) }
                        if let issue = store.notificationStatus {
                            Text(issue).font(.footnote).foregroundStyle(Theme.muted)
                                .accessibilityIdentifier("home.notifications")
                        }
                        timeline(bake)
                    } else { empty }
                    if store.data.milestone { milestone }
                }
                .pageMargin()
                .padding(.bottom, 22)
            }
            .scrollIndicators(.hidden)
        }
    }

    private var selectors: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 9) {
                ForEach(Array(store.data.bakes.enumerated()), id: \.element.id) { index, bake in
                    Button { store.select(bake.id) } label: {
                        StatusPill(text: L.f("bake.batch", index + 1, bake.recipe.title),
                                   tint: store.current?.id == bake.id ? Theme.honey : Theme.blue)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(store.current?.id == bake.id ? .isSelected : [])
                    .accessibilityIdentifier("home.bake.\(index)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func hero(_ bake: Bake) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 3) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L.f("home.ready", Display.day(bake.oven, zone: bake.kitchenZone)))
                        .font(.subheadline.bold()).foregroundStyle(Theme.dark)
                        .accessibilityIdentifier("home.estimate")
                    Text(clock(bake.oven, bake))
                        .font(.system(size: 42, weight: .heavy, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.43)
                        .accessibilityIdentifier("home.oven")
                    if bake.cooling > 0 {
                        Text(L.f("home.serves", bake.recipe.title, clock(bake.serve, bake)))
                            .font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
                    } else { Text(bake.recipe.title).font(.caption.weight(.semibold)).foregroundStyle(Theme.muted) }
                    if let difference = Display.difference(bake.difference) {
                        StatusPill(text: difference, tint: Theme.clay)
                            .accessibilityIdentifier("home.difference")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image("heroLoaf")
                    .resizable().scaledToFit()
                    .frame(width: 113, height: 93)
                    .accessibilityHidden(true)
            }
            HStack(spacing: 9) {
                ActionButton(title: L.t("adjust.title"), symbol: "slider.horizontal.3", id: "home.adjust", primary: false) {
                    open(.adjust)
                }
                ActionButton(title: L.t("bake.new"), symbol: "plus", id: "home.new", action: start)
            }
        }
        .padding(14).background(Theme.hero, in: RoundedRectangle(cornerRadius: 21))
        .clipShape(RoundedRectangle(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(Theme.accent.opacity(0.24)))
    }

    private func nextCard(_ next: StepRun, bake: Bake) -> some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let date = Launch.seed ? now : context.date
            let remaining = next.due.timeIntervalSince(date)
            let prior = bake.steps.prefix { $0.id != next.id }.last?.due
            let interval = prior.map { Swift.max(60, next.due.timeIntervalSince($0)) } ?? 3_600
            let progress = Swift.max(0, Swift.min(1, remaining / interval))
            HStack(spacing: 11) {
                ZStack {
                    Circle().stroke(Theme.line, lineWidth: 5)
                    Circle().trim(from: 0, to: CGFloat(progress))
                        .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        if remaining >= 3_600 {
                            Text("\(Int(ceil(remaining / 3_600)))")
                            Text(L.t("units.h-short")).font(.system(size: 9, weight: .heavy))
                        } else {
                            Text("\(Int(ceil(Swift.max(0, remaining) / 60)))")
                            Text(L.t("units.min-short")).font(.system(size: 9, weight: .heavy))
                        }
                    }
                    .font(.system(size: 22, weight: .heavy, design: .rounded)).monospacedDigit()
                }
                .frame(width: 58, height: 58)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.countdown")
                VStack(alignment: .leading, spacing: 4) {
                    Text(L.t(remaining < 0 ? "home.overdue" : "home.next")).font(.caption.weight(.bold))
                        .foregroundStyle(Theme.dark)
                    Text(next.title(in: bake)).font(.headline)
                    Text("\(clock(next.due, bake)) · \(next.hint(in: bake))")
                        .font(.caption2).foregroundStyle(Theme.muted).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { open(.temperature) } label: {
                    StatusPill(text: Display.temperature(bake.temperature.room, fahrenheit: store.data.preferences.fahrenheit),
                               tint: Theme.blue).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.temperature")
            }
            .padding(12).card()
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Image("homeStarterJarSticker")
                    .resizable().scaledToFit()
                    .frame(width: 34, height: 34)
                    .frame(width: 40)
                    .accessibilityHidden(true)
                Image("heroLoaf")
                    .resizable().scaledToFit()
                    .frame(width: 144, height: 121)
                    .accessibilityHidden(true)
                Image("homeClockSticker")
                    .resizable().scaledToFit()
                    .frame(width: 40, height: 40)
                    .accessibilityHidden(true)
            }
            Text(L.t(store.data.recent == nil ? "home.empty" : "home.after-bake"))
                .font(.system(.title2, design: .rounded, weight: .heavy)).multilineTextAlignment(.center)
            Text(L.t("home.empty-detail")).font(.subheadline).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            ActionButton(title: L.t("bake.new"), symbol: "plus", id: "home.new", action: start)
            if store.data.undo != nil { undoButton }
        }
        .frame(maxWidth: .infinity)
        .padding(18).background(Theme.hero, in: RoundedRectangle(cornerRadius: 21))
        .clipShape(RoundedRectangle(cornerRadius: 21))
    }

    private var milestone: some View {
        Button { share(true) } label: {
            IconRow(symbol: "rosette", tint: Theme.honey, title: L.t("milestone.title"),
                    detail: L.t("milestone.detail"), chevron: true)
                .padding(10).card()
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home.milestone")
    }

    private var undoButton: some View {
        IconButton(symbol: "arrow.uturn.backward", label: L.t("common.undo"), id: "home.undo") {
            store.undo(pro: pro)
        }
    }

    private func timeline(_ bake: Bake) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(L.t("home.timeline")).font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 3)
                if store.data.undo != nil { undoButton }
                Button(action: schedule) {
                    Text(L.t("schedule.overview")).font(.caption.weight(.bold))
                        .padding(.horizontal, 8).frame(minHeight: 44)
                        .foregroundStyle(Theme.dark).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityIdentifier("home.schedule")
            }
            if bake.kitchenZone != TimeZone.current.identifier {
                Text(L.f("schedule.zone-comparison", bake.kitchenZone, TimeZone.current.identifier))
                    .font(.caption2).foregroundStyle(Theme.muted)
            }
            VStack(spacing: 6) {
                ForEach(bake.steps) { item in
                    timelineRow(item, bake: bake)
                }
            }
            .background(alignment: .leading) {
                Rectangle().fill(Theme.accent.opacity(0.28)).frame(width: 1)
                    .padding(.vertical, 16).padding(.leading, 17)
            }
        }
    }

    private func timelineRow(_ item: StepRun, bake: Bake) -> some View {
        HStack(spacing: 5) {
            StepIcon(symbol: item.template.kind.symbol, tint: item.template.kind.tint, size: 36)
            timelineCard(item, bake: bake)
        }
    }

    private func timelineCard(_ item: StepRun, bake: Bake) -> some View {
        HStack(spacing: 4) {
            Button { step(item, bake) } label: {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(clock(item.due, bake)).font(.caption.weight(.heavy)).monospacedDigit()
                            .minimumScaleFactor(0.7).lineLimit(1)
                        Text(Display.day(item.due, zone: bake.kitchenZone)).font(.caption2).foregroundStyle(Theme.muted)
                            .minimumScaleFactor(0.65).lineLimit(1)
                        if bake.kitchenZone != TimeZone.current.identifier {
                            Text(Display.clock(item.due, zone: TimeZone.current.identifier, clock24: store.data.preferences.clock24))
                                .font(.caption2).foregroundStyle(Theme.muted)
                        }
                    }
                    .frame(width: store.data.preferences.clock24 ? 52 : 63, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title(in: bake)).font(.subheadline.weight(.bold))
                        if item.template.kind.isCheck,
                           store.data.preferences.quiet?.contains(item.due, calendar: bake.calendar) == true {
                            Text(L.t("notification.quiet")).font(.caption2).foregroundStyle(Theme.muted)
                        } else {
                            Text(item.hint(in: bake)).font(.caption2).foregroundStyle(Theme.muted).lineLimit(2)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 57).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.step.\(item.id)")
            if item.id == bake.next?.id {
                IconButton(symbol: "clock.arrow.circlepath", label: L.t("step.complete-shift"),
                           id: "home.complete-shift") {
                    store.complete(item.id, bakeID: bake.id, now: now, align: true, pro: pro)
                }
            }
            Button {
                store.complete(item.id, bakeID: bake.id, now: now, align: false, pro: pro)
            } label: {
                Image(systemName: item.doneAt == nil ? "circle" : "checkmark.circle.fill")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(item.doneAt == nil ? Theme.dark : Color(rgb: 0x52724F))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(item.doneAt != nil)
            .accessibilityLabel(L.f(item.doneAt == nil ? "step.mark" : "step.marked", item.title(in: bake)))
            .accessibilityIdentifier("home.complete.\(item.id)")
        }
        .padding(.leading, 8).padding(.trailing, 3)
        .background(Theme.white, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(
            bake.next?.id == item.id ? Theme.accent.opacity(0.7) : Theme.line.opacity(0.5)
        ).allowsHitTesting(false))
    }

    private func clock(_ date: Date, _ bake: Bake) -> String {
        Display.clock(date, zone: bake.kitchenZone, clock24: store.data.preferences.clock24)
    }
}
