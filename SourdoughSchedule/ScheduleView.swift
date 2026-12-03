import SwiftUI

struct ScheduleView: View {
    @ObservedObject var store: BakeStore
    let now: Date
    var step: (StepRun, Bake) -> Void
    var start: () -> Void
    var availability: () -> Void
    var share: () -> Void
    @State private var dayOffset = 0
    @State private var all = false

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: L.t("schedule.title"), id: "schedule.title") {
                IconButton(symbol: "clock.badge.checkmark", label: L.t("availability.title"), id: "schedule.availability", action: availability)
                if store.current != nil {
                    IconButton(symbol: "square.and.arrow.up", label: L.t("share.title"), id: "schedule.share", action: share)
                }
            }
            ScrollView {
                VStack(spacing: 14) {
                    if let bake = store.current {
                        summary(bake)
                        if store.data.bakes.count > 1 { selector }
                        chart(all ? store.data.bakes : [bake], anchor: bake)
                        legend
                        if let next = bake.next {
                            Button { step(next, bake) } label: {
                                IconRow(symbol: next.template.kind.symbol, tint: next.template.kind.tint,
                                        title: L.f("schedule.next", next.title(in: bake)),
                                        detail: "\(Display.day(next.due, zone: bake.kitchenZone)) · \(clock(next.due, bake))",
                                        chevron: true)
                                    .padding(.horizontal, 10).card()
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("schedule.next")
                        }
                        if overlaps {
                            Text(L.t("schedule.oven-conflict")).font(.footnote.bold()).foregroundStyle(Theme.dark)
                                .accessibilityIdentifier("schedule.overlap")
                        }
                    } else {
                        Image("heroLoaf")
                            .resizable().scaledToFit()
                            .frame(width: 152, height: 105)
                            .accessibilityHidden(true)
                        Text(L.t("schedule.empty")).font(.headline)
                        ActionButton(title: L.t("bake.new"), symbol: "plus", id: "schedule.new", action: start)
                    }
                }
                .pageMargin().padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
        }
        .onChange(of: store.current?.id) { _, _ in dayOffset = 0 }
    }

    private func summary(_ bake: Bake) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Text(bake.recipe.title).font(.headline)
                    StatusPill(text: Display.temperature(bake.temperature.room, fahrenheit: store.data.preferences.fahrenheit),
                               tint: Theme.blue)
                }
                Text(L.f("home.ready", Display.day(bake.oven, zone: bake.kitchenZone)))
                    .font(.caption.weight(.bold)).foregroundStyle(Theme.dark)
                Text(clock(bake.oven, bake)).font(.system(.title2, design: .rounded, weight: .heavy))
                    .monospacedDigit().minimumScaleFactor(0.7).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image("heroLoaf")
                .resizable().scaledToFit()
                .frame(width: 96, height: 77)
                .accessibilityHidden(true)
        }
        .padding(13).background(Theme.hero, in: RoundedRectangle(cornerRadius: 18))
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var selector: some View {
        HStack {
            Picker(L.t("schedule.bake"), selection: Binding(get: { store.current?.id }, set: { id in
                if let id { store.select(id) }
                all = false
            })) {
                ForEach(Array(store.data.bakes.enumerated()), id: \.element.id) { index, bake in
                    Text(L.f("bake.batch", index + 1, bake.recipe.title)).tag(Optional(bake.id))
                }
            }
            .accessibilityIdentifier("schedule.bakes")
            Spacer()
            Toggle(L.t("schedule.all"), isOn: $all).font(.caption.bold())
                .fixedSize().accessibilityIdentifier("schedule.all")
        }
    }

    private func chart(_ bakes: [Bake], anchor bake: Bake) -> some View {
        let first = bakes.flatMap(\.steps).map(\.start).min() ?? now
        let calendar = bake.calendar
        let base = calendar.startOfDay(for: first)
        let start = calendar.date(byAdding: .day, value: dayOffset, to: base) ?? base
        let days = (0...3).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                IconButton(symbol: "chevron.left", label: L.t("schedule.previous"), id: "schedule.previous") { dayOffset -= 1 }
                VStack(alignment: .leading, spacing: 3) {
                    Text(L.t("schedule.kitchen-clock")).font(.caption.weight(.semibold))
                    Text(bake.kitchenZone).font(.caption2).foregroundStyle(Theme.muted)
                }
                Spacer()
                IconButton(symbol: "chevron.right", label: L.t("schedule.following"), id: "schedule.following") { dayOffset += 1 }
            }
            .padding(5)
            dayHeadings(days, bake: bake)
            if days.count == 4 {
                ForEach(bakes) { current in
                    if bakes.count > 1 {
                        Text(current.recipe.title).font(.subheadline.bold()).padding(8)
                    }
                    ForEach(lanes(current), id: \.id) { lane in
                        laneRow(lane, boundaries: days, bake: current)
                    }
                }
            }
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("schedule.gantt")
        .gesture(DragGesture(minimumDistance: 26).onEnded { value in
            let x = value.translation.width
            if abs(x) > abs(value.translation.height) * 2 { dayOffset += x < 0 ? 1 : -1 }
        })
    }

    private func dayHeadings(_ days: [Date], bake: Bake) -> some View {
        HStack(spacing: 0) {
            Text(L.t("schedule.steps")).font(.caption.weight(.bold)).frame(width: 88, alignment: .leading)
            ForEach(Array(days.prefix(3)), id: \.self) { date in
                VStack(spacing: 2) {
                    Text(Display.day(date, zone: bake.kitchenZone)).font(.caption.weight(.bold))
                    Text(Display.date(date, zone: bake.kitchenZone)).font(.caption2).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 7).padding(.vertical, 8)
        .background(Theme.cream.opacity(0.65))
    }

    private struct Lane {
        var id: String { first.id }
        var first: StepRun
        var markers: [StepRun]
    }

    private func lanes(_ bake: Bake) -> [Lane] {
        let folds = bake.steps.filter { $0.template.kind == .fold }
        return bake.steps.compactMap { item in
            if item.template.kind == .fold {
                guard item.id == folds.first?.id else { return nil }
                return Lane(first: item, markers: folds)
            }
            return Lane(first: item, markers: [item])
        }
    }

    private func laneRow(_ lane: Lane, boundaries: [Date], bake: Bake) -> some View {
        let item = lane.first
        return HStack(spacing: 0) {
            Button { step(item, bake) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lane.markers.count > 1 ? L.f("schedule.fold-group", lane.markers.count) : item.title)
                        .font(.caption2.weight(.semibold)).lineLimit(2)
                    Text(clock(item.due, bake)).font(.caption2.monospacedDigit()).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.65)
                }
                .frame(width: 88, alignment: .leading)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("schedule.step.\(item.id)")
            GeometryReader { proxy in
                let width = proxy.size.width
                let position = x(for: item.start, boundaries: boundaries, width: width)
                let end = x(for: item.end, boundaries: boundaries, width: width)
                let left = Swift.max(0, position)
                let right = Swift.min(width, end)
                ZStack(alignment: .leading) {
                    HStack(spacing: 0) {
                        ForEach(0..<3) { index in
                            Rectangle().fill(index.isMultiple(of: 2) ? Theme.cream.opacity(0.32) : Theme.white)
                                .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
                        }
                    }
                    if right - left > 3 {
                        Button { step(item, bake) } label: {
                            RoundedRectangle(cornerRadius: 5).fill(item.template.kind.tint.opacity(0.62))
                                .frame(width: right - left, height: 22)
                                .overlay {
                                    if right - left > 42 {
                                        Text(clock(item.start, bake)).font(.system(size: 9, weight: .semibold))
                                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                }
                                .frame(height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .offset(x: left)
                        .accessibilityLabel(item.title)
                        .accessibilityIdentifier("schedule.bar.\(item.id)")
                    } else {
                        ForEach(lane.markers) { marker in
                            let mark = x(for: marker.due, boundaries: boundaries, width: width)
                            if mark >= 0, mark < width {
                                Button { step(marker, bake) } label: {
                                    Circle().fill(marker.template.kind.tint).frame(width: 8, height: 8)
                                        .frame(width: lane.markers.count > 1 ? 12 : 38, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .offset(x: Swift.min(width - 12, Swift.max(0, mark - 4)))
                                .accessibilityLabel(marker.title(in: bake))
                                .accessibilityIdentifier("schedule.bar.\(marker.id)")
                            }
                        }
                    }
                    let current = x(for: now, boundaries: boundaries, width: width)
                    if current >= 0, current < width {
                        Rectangle().fill(Theme.accent.opacity(0.7)).frame(width: 1.5)
                            .offset(x: current).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .clipped()
            }
            .frame(height: 44)
        }
        .padding(.horizontal, 7)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line.opacity(0.65)).frame(height: 1) }
    }

    private func x(for date: Date, boundaries: [Date], width: CGFloat) -> CGFloat {
        let day = (0..<3).last { boundaries[$0] <= date } ?? 0
        let duration = boundaries[day + 1].timeIntervalSince(boundaries[day])
        return width / 3 * (CGFloat(day) + CGFloat(date.timeIntervalSince(boundaries[day]) / duration))
    }

    private var legend: some View {
        HStack(spacing: 5) {
            StatusPill(text: L.t("schedule.legend-ferment"), tint: Theme.sage)
            StatusPill(text: L.t("schedule.legend-action"), tint: Theme.clay)
            StatusPill(text: L.t("schedule.legend-cold"), tint: Theme.blue)
            StatusPill(text: L.t("schedule.legend-prep"), tint: Theme.honey)
        }
    }

    private var overlaps: Bool {
        var oven: [(UUID, StepRun)] = []
        for bake in store.data.bakes {
            for run in bake.steps where [.bake, .preheat].contains(run.template.kind) && run.end > now {
                if oven.contains(where: { $0.0 != bake.id && $0.1.start < run.end && $0.1.end > run.start }) { return true }
                oven.append((bake.id, run))
            }
        }
        return false
    }

    private func clock(_ date: Date, _ bake: Bake) -> String {
        Display.clock(date, zone: bake.kitchenZone, clock24: store.data.preferences.clock24)
    }
}
