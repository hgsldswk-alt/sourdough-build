import SwiftUI
import PhotosUI
import UIKit

struct SettingsPanel: View {
    @ObservedObject var store: BakeStore
    let pro: Bool
    let availability: Bool
    var close: () -> Void
    var open: (Panel) -> Void
    var buy: () -> Void
    var restore: () async -> Void

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t(availability ? "availability.title" : "settings.title"), id: "settings", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if availability { hours }
                    if !availability {
                        entries
                        formats
                        hours
                        quiet
                    }
                }
                .pageMargin().padding(.bottom, 16)
            }
        }
    }

    private var entries: some View {
        VStack(spacing: 2) {
            if !pro {
                action(L.t("purchase.title"), "lock.open", Theme.honey, "settings.premium", buy)
            }
            action(L.t("history.title"), "book.closed", Theme.sage, "settings.history") { open(.history) }
            action(L.t("starter.title"), "mason.jar", Theme.clay, "settings.starter") { open(.starter) }
            if let reminder = store.notificationStatus {
                Text(reminder).font(.caption).foregroundStyle(Theme.muted)
                action(L.t("notification.settings"), "bell", Theme.blue, "settings.notifications") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            }
            action(L.t("purchase.restore"), "arrow.clockwise", Theme.blue, "settings.restore") {
                Task { await restore() }
            }
            action(L.t("settings.feedback"), "envelope", Theme.sage, "settings.feedback") {
                UIApplication.shared.open(Self.feedbackURL)
            }
            Text("2522855586@qq.com").font(.caption).foregroundStyle(Theme.muted)
        }.padding(10).card()
    }

    static var feedbackURL: URL {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        return URL(string: "mailto:2522855586@qq.com?subject=Sourdough%20Schedule%20" + version + "%20Feedback")!
    }

    private var formats: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.t("settings.format")).font(.headline)
            Picker(L.t("settings.temperature-unit"), selection: Binding(get: { store.data.preferences.fahrenheit }, set: { useF in
                store.save { $0.preferences.fahrenheit = useF }
            })) {
                Text("°C").tag(false)
                Text("°F").tag(true)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("settings.units")
            Picker(L.t("settings.time-format"), selection: Binding(get: { store.data.preferences.clock24 }, set: { use24 in
                store.save { $0.preferences.clock24 = use24 }
            })) {
                Text(L.t("settings.clock12")).tag(false)
                Text(L.t("settings.clock24")).tag(true)
            }
            .pickerStyle(.segmented).accessibilityIdentifier("settings.clock")
        }.padding(12).card()
    }

    private var hours: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(L.t("availability.title")).font(.headline)
            Text(L.t("availability.hint")).font(.caption).foregroundStyle(Theme.muted)
            ForEach(store.data.preferences.hands.indices, id: \.self) { index in
                if let window = store.data.preferences.hands[safe: index] {
                    WindowEdit(window: window, id: "settings.window.\(index)", clock24: store.data.preferences.clock24) { value in
                        store.save { if $0.preferences.hands.indices.contains(index) { $0.preferences.hands[index] = value } }
                    }
                    IconButton(symbol: "trash", label: L.t("common.remove"), id: "settings.remove-window.\(index)") {
                        store.save { if $0.preferences.hands.indices.contains(index) { $0.preferences.hands.remove(at: index) } }
                    }
                    Divider()
                }
            }
            if store.data.preferences.hands.count < 4 {
                ActionButton(title: L.t("availability.add"), symbol: "plus", id: "settings.add-window", primary: false) {
                    store.save { state in
                        let window = state.preferences.hands.isEmpty ? HandsWindow(start: 360, end: 480)
                            : HandsWindow(start: 1020, end: 1320)
                        state.preferences.hands.append(window)
                    }
                }
            }
        }.padding(12).card()
    }

    private var quiet: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle(L.t("notification.quiet-title"), isOn: Binding(get: { store.data.preferences.quiet != nil }, set: { enabled in
                if store.save({ $0.preferences.quiet = enabled ? .init(start: 1320, end: 420) : nil }) {
                    store.reconcile(pro: pro)
                }
            }))
            .font(.headline).accessibilityIdentifier("settings.quiet")
            if let quiet = store.data.preferences.quiet {
                Text(L.t("notification.quiet-detail")).font(.caption).foregroundStyle(Theme.muted)
                WindowEdit(window: quiet, id: "settings.quiet", clock24: store.data.preferences.clock24) { value in
                    if store.save({ $0.preferences.quiet = value }) { store.reconcile(pro: pro) }
                }
            }
        }.padding(12).card()
    }

    private func action(_ title: String, _ icon: String, _ tint: Color, _ id: String, _ callback: @escaping () -> Void) -> some View {
        Button(action: callback) { IconRow(symbol: icon, tint: tint, title: title, chevron: true) }
            .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

struct WindowEdit: View {
    let window: HandsWindow
    let id: String
    let clock24: Bool
    let apply: (HandsWindow) -> Void

    var body: some View {
        VStack(spacing: 5) {
            WallTimeEdit(title: L.t("availability.from"), hour: binding(start: true, hour: true),
                         minute: binding(start: true, hour: false), id: id + ".start", clock24: clock24)
            WallTimeEdit(title: L.t("availability.to"), hour: binding(start: false, hour: true),
                         minute: binding(start: false, hour: false), id: id + ".end", clock24: clock24)
        }
    }

    private func binding(start: Bool, hour: Bool) -> Binding<Int> {
        Binding(get: {
            let time = start ? window.start : window.end
            return hour ? time / 60 : time % 60
        }, set: { value in
            var updated = window
            let time = start ? window.start : window.end
            let result = hour ? value * 60 + time % 60 : (time / 60) * 60 + value
            if start { updated.start = result } else { updated.end = result }
            apply(updated)
        })
    }
}

struct HistoryPanel: View {
    @ObservedObject var store: BakeStore
    let pro: Bool
    var close: () -> Void
    var locked: () -> Void
    var edit: (BakeNote) -> Void

    private var notes: [BakeNote] {
        var visible = store.data.history.filter { pro || $0.oneUse }
        if let recent = store.data.recent, !visible.contains(where: { $0.id == recent.id }),
           pro || store.data.previews.available(.history) { visible.append(recent) }
        return visible.sorted { ($0.bake.steps.last?.doneAt ?? $0.bake.oven) > ($1.bake.steps.last?.doneAt ?? $1.bake.oven) }
    }

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("history.title"), id: "history", close: close)
            ScrollView {
                VStack(spacing: 11) {
                    if !pro, store.data.previews.available(.history), store.data.recent != nil {
                        Text(L.t("purchase.preview-once")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    if notes.isEmpty {
                        Image("heroLoaf")
                            .resizable().scaledToFit()
                            .frame(width: 148, height: 100)
                            .accessibilityHidden(true)
                        Text(L.t("history.empty")).font(.headline)
                    }
                    ForEach(notes) { note in
                        Button { edit(note) } label: {
                            IconRow(symbol: note.stars > 0 ? "star.fill" : "book.closed", tint: Theme.honey,
                                    title: note.bake.recipe.title, detail: description(note), chevron: true)
                                .padding(9).card()
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("history.note.\(note.id)")
                    }
                    if !pro {
                        ActionButton(title: L.t("purchase.title"), symbol: "lock", id: "history.unlock",
                                     primary: false, action: locked)
                    }
                }.pageMargin().padding(.bottom, 16)
            }
        }
    }

    private func description(_ note: BakeNote) -> String {
        let date = Display.day(note.bake.oven, zone: note.bake.kitchenZone, withDate: true)
        let temp = Display.temperature(note.bake.temperature.effective, fahrenheit: store.data.preferences.fahrenheit)
        return note.stars > 0 ? "\(date) · \(temp) · \(L.f("history.rating", note.stars))" : "\(date) · \(temp)"
    }
}

struct NotePanel: View {
    @State var note: BakeNote
    @ObservedObject var store: BakeStore
    let pro: Bool
    var close: () -> Void
    var saved: () -> Void
    @State private var photo: PhotosPickerItem?
    @State private var photoLoading = false

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("history.note"), id: "note", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    Text(note.bake.recipe.title).font(.headline)
                    HStack(spacing: 4) {
                        ForEach(1...5, id: \.self) { stars in
                            Button { note.stars = stars } label: {
                                Image(systemName: stars <= note.stars ? "star.fill" : "star")
                                    .font(.title2).foregroundStyle(Theme.dark)
                                    .frame(width: 44, height: 44).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(L.f("history.rating", stars))
                            .accessibilityAddTraits(stars == note.stars ? .isSelected : [])
                            .accessibilityIdentifier("note.star.\(stars)")
                        }
                    }
                    TextField(L.t("history.note-placeholder"), text: $note.text, axis: .vertical)
                        .lineLimit(4...10).textFieldStyle(.roundedBorder).accessibilityIdentifier("note.text")
                    if let data = note.photo, let image = UIImage(data: data) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 200)
                            .accessibilityLabel(L.t("history.photo"))
                        ActionButton(title: L.t("history.remove-photo"), symbol: "trash", id: "note.remove-photo", primary: false) {
                            note.photo = nil
                            photo = nil
                        }
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(L.t("history.photo"), systemImage: "photo").font(.subheadline.bold())
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("note.photo")
                }.padding(13).card().pageMargin().padding(.bottom, 15)
            }
            ActionButton(title: L.t("common.save"), symbol: "checkmark", id: "note.save") {
                if store.saveNote(note, pro: pro) { saved() }
            }
            .disabled(photoLoading).pageMargin().padding(.vertical, 8)
        }
        .task(id: photo) { await loadPhoto() }
    }

    private func loadPhoto() async {
        guard let photo else { return }
        photoLoading = true
        defer { photoLoading = false }
        do {
            guard let bytes = try await photo.loadTransferable(type: Data.self), !Task.isCancelled,
                  let image = UIImage(data: bytes), image.size.width > 0, image.size.height > 0 else {
                if !Task.isCancelled { store.status = L.t("error.photo") }
                return
            }
            let ratio = Swift.min(1, 1050 / Swift.max(image.size.width, image.size.height))
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let resized = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.78) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            note.photo = resized
        } catch {
            if !Task.isCancelled { store.status = L.t("error.photo") }
        }
    }
}

struct StarterPanel: View {
    @ObservedObject var store: BakeStore
    let pro: Bool
    var close: () -> Void
    var locked: () -> Void
    @State private var hour = 8
    @State private var minute = 0
    @State private var weekday: Int?
    @State private var enabled = true

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: L.t("starter.title"), id: "starter", close: close)
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    IconRow(symbol: "mason.jar", tint: Theme.sage, title: L.t("starter.title"), detail: L.t("hint.feed"))
                    if !store.data.requestedPermission {
                        Text(L.t("starter.permission")).font(.caption).foregroundStyle(Theme.muted)
                    }
                    if pro {
                        Toggle(L.t("starter.enabled"), isOn: $enabled).accessibilityIdentifier("starter.enabled")
                        if enabled {
                            WallTimeEdit(title: L.t("bake.time"), hour: $hour, minute: $minute, id: "starter.time",
                                         clock24: store.data.preferences.clock24)
                            Picker(L.t("starter.frequency"), selection: $weekday) {
                                Text(L.t("starter.daily")).tag(Int?.none)
                                ForEach(Array(Calendar.current.weekdaySymbols.enumerated()), id: \.offset) { index, day in
                                    Text(day).tag(Optional(index + 1))
                                }
                            }.accessibilityIdentifier("starter.frequency")
                        }
                    }
                    ActionButton(title: L.t(pro ? "common.save" : "purchase.title"), symbol: pro ? "bell" : "lock",
                                 id: "starter.save") { save() }
                }.padding(13).card().pageMargin()
            }
        }
        .onAppear {
            if let starter = store.data.starter {
                hour = starter.minute / 60
                minute = starter.minute % 60
                weekday = starter.weekday
            }
        }
    }

    private func save() {
        guard pro else { locked(); return }
        let reminder = StarterReminder(minute: hour * 60 + minute, weekday: weekday,
                                       zone: TimeZone.current.identifier)
        if store.save({ $0.starter = enabled ? reminder : nil }) {
            store.reconcile(pro: pro)
            close()
            store.status = L.t("status.saved")
        }
    }
}
