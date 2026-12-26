import SwiftUI

/// A single focusable header for touch, VoiceOver and gamepad. Callers only build the rows when open.
struct SettingsFoldButton: View {
    let title: String
    let hint: String
    let symbol: String
    let target: String
    var layer: ConsoleFocusLayer = .settings
    var warning = false
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 16, weight: .medium))
                    .frame(width: 24).foregroundStyle(warning ? Theme.warn : Theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: title).font(Theme.body(15, .semibold)).foregroundStyle(Theme.text)
                    Text(verbatim: hint).font(Theme.body(12)).foregroundStyle(warning ? Theme.warn : Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted).rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(verbatim: expanded ? ConsoleStrings.collapseSection : ConsoleStrings.expandSection))
        .consoleTarget(target, layer: layer, radius: 12, action: toggle)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { expanded.toggle() }
    }
}

extension LocalizedStringKey {
    /// The texts a search reads for this key: what is on screen, and its English version, so that a setting is also found by the name
    /// it has in guides and forums (« auto mode », « game language »).  Variable parts stay as `%@`.
    var searchTexts: [String] {
        // SwiftUI gives no public accessor to the key; without it the setting is only found by its other texts
        guard let key = Mirror(reflecting: self).children.first(where: { $0.label == "key" })?.value as? String, !key.isEmpty else { return [] }
        let shown = Bundle.main.localizedString(forKey: key, value: key, table: nil)
        guard let english = Self.englishBundle?.localizedString(forKey: key, value: key, table: nil), english != shown else { return [shown] }
        return [shown, english]
    }

    private static let englishBundle: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))
}

/// How many settings a search shows: each result adds one, the screen says when there is none.
struct SettingsMatchCount: PreferenceKey {
    static let defaultValue = 0
    static func reduce(value: inout Int, nextValue: () -> Int) { value += nextValue() }
}

/// The search field of the settings screens.
struct SettingsSearchField: View {
    @Binding var query: String
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            TextField("Rechercher un réglage…", text: $query)
                .font(Theme.body(14)).foregroundStyle(Theme.text)
                .autocorrectionDisabled().textInputAutocapitalization(.never)
                .submitLabel(.done)
                .focused($focused)
                .accessibilityIdentifier("settings-search")
            if !query.isEmpty {
                Button { query = ""; focused = false } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(Theme.dim)
                        .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Effacer la recherche")
                .accessibilityIdentifier("settings-search-clear")
            }
        }
        .padding(.horizontal, 12).frame(height: 40)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
        )
    }
}
