import SwiftUI
import ImageIO
import UIKit

/// The palette of the app iBuilderRust ships, as its final theme draws it (`GameAppTheme.cs` after the
/// redesign patches 0062 / 0080-0082 of that repository): a warm black ground, cards one step lighter,
/// the ivory `#F1ECE3` text, mint for OK, red for errors, and ONE accent, amber `#EFB15A`, which is also
/// the colour of warnings.  No blue and no gradient anywhere except the ambient light behind a cover.
/// (The first version of this app used a night-blue/violet theme: that is not what the shipped app looks like.)
enum Theme {
    static let ground = Color(hex: 0x0B0B0F)
    /// cards (« Surface »)
    static let surface = Color(hex: 0x16161C)
    /// secondary buttons, tiles (« Raised »)
    static let raised = Color(hex: 0x22222A)
    /// sheets and the sidebar
    static let sheet = Color(hex: 0x101015)
    static let panel = surface
    static let text = Color(hex: 0xF1ECE3)
    static let muted = Color.white.opacity(0.62)
    static let dim = Color.white.opacity(0.55)
    static let ok = Color(hex: 0x34D399)
    static let warn = Color(hex: 0xEFB15A)
    static let error = Color(hex: 0xEC6B66)
    static let experimental = Color(hex: 0xFB7185)
    /// primary interactive accent: warm amber (NXPocketApple ShellInk), for icons, numbers, tabs, badges
    static let accent = Color(hex: 0xEFB15A)
    /// deeper amber for filled buttons so large amber surfaces never glare on dark ground
    static let deepAccent = Color(hex: 0xC98F4A)
    static let tint = accent
    /// text on the accent: warm near-black
    static let onAccent = Color(hex: 0x14100A)
    static let line = Color.white.opacity(0.09)
    static let edge = Color.white.opacity(0.16)

    static let cardRadius: CGFloat = 20
    static let inset: CGFloat = 18

    static func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    /// Top-lit specular hairline matching Apple iOS 26 dark surfaces.
    static var cardBorder: LinearGradient {
        LinearGradient(
            colors: [Color.white.opacity(0.16), Color.white.opacity(0.05)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// The ground: flat warm black.  `Ambient` adds the soft light of a cover's dominant hue.
    static var ambient: some View {
        ground.ignoresSafeArea()
    }

    static func card(_ content: some View) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                    .fill(surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: cardRadius, style: .continuous)
                            .strokeBorder(cardBorder, lineWidth: 1))
            )
    }

    /// The fallback cover colours, picked by the name's hash (`GameAppTheme.cs`, `NameColour`).
    static let coverColours: [UInt32] = [0x6B4BD8, 0xD8322F, 0xF2C230, 0x2FB6A0, 0xFF6FAE, 0x3D8BFF, 0xFF8A3D, 0x8BC34A]

    static func coverColour(for name: String) -> Color {
        var h: UInt32 = 5381
        for u in name.unicodeScalars { h = (h &* 33) &+ u.value }
        return Color(hex: coverColours[Int(h % UInt32(coverColours.count))])
    }

    /// First letters of the first two words, skipping the small ones (`Initials`).
    static func initials(_ name: String) -> String {
        let skip: Set<String> = ["the", "of", "de", "la", "le", "les", "et", "du", "a", "an", "&", "and"]
        let words = name.split(separator: " ").filter { !skip.contains($0.lowercased()) }
        let picked = (words.isEmpty ? name.split(separator: " ") : words).prefix(2)
        return picked.compactMap { $0.first.map { String($0) } }.joined().uppercased()
    }
}

private struct GameAccentKey: EnvironmentKey { static let defaultValue: Color = Theme.accent }
private struct GameOnAccentKey: EnvironmentKey { static let defaultValue: Color = Theme.onAccent }

extension EnvironmentValues {
    /// Per-game accent hue injected by `GameSheet`, `ExportSheet`, and `PlayerSheets`.
    var gameAccent: Color {
        get { self[GameAccentKey.self] }
        set { self[GameAccentKey.self] = newValue }
    }
    var gameOnAccent: Color {
        get { self[GameOnAccentKey.self] }
        set { self[GameOnAccentKey.self] = newValue }
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

extension Font {
    /// Display face (Outfit) for titles, initials and numbers (as NXPocketApple).
    static func hyper(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Theme.display(size, weight)
    }
}

/// A small status pill: a dot in the tone colour and a word.
struct StatusPill: View {
    let text: Text
    let tint: Color
    var symbol: String?

    init(text: Text, tint: Color, symbol: String? = nil) { self.text = text; self.tint = tint; self.symbol = symbol }
    /// A literal is a localization key (extracted, translated).
    init(text: LocalizedStringKey, tint: Color, symbol: String? = nil) { self.init(text: Text(text), tint: tint, symbol: symbol) }
    /// A `String` variable is final text (data, or already localized with `String(localized:)`): shown as is.
    @_disfavoredOverload init<S: StringProtocol>(text: S, tint: Color, symbol: String? = nil) { self.init(text: Text(verbatim: String(text)), tint: tint, symbol: symbol) }

    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .bold)) }
            text.font(.hyper(11, .semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.14)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.25)))
    }
}

/// The state pill on a cover: black 62 %, a dot in the tone colour, ivory text.
struct CoverPill: View {
    let text: Text
    let tone: Color

    init(text: Text, tone: Color) { self.text = text; self.tone = tone }
    init(text: LocalizedStringKey, tone: Color) { self.init(text: Text(text), tone: tone) }
    @_disfavoredOverload init<S: StringProtocol>(text: S, tone: Color) { self.init(text: Text(verbatim: String(text)), tone: tone) }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tone).frame(width: 7, height: 7)
            text.font(Theme.body(13, .semibold)).foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glassEffect(.regular, in: Capsule())
    }
}

/// Primary / secondary capsule button of the reference app: amber with black words, or raised with a
/// hairline.  `height` 54 in the carousel, 52 in the sheet, 36 in a grid card, 32 in a row.
struct CapsuleButton: View {
    enum Kind { case primary, secondary, destructive }
    let title: Text
    var symbol: String?
    var kind: Kind = .primary
    var height: CGFloat = 52
    var font: CGFloat = 16
    var enabled = true
    var expand = true
    let action: () -> Void

    init(title: Text, symbol: String? = nil, kind: Kind = .primary, height: CGFloat = 52, font: CGFloat = 16,
         enabled: Bool = true, expand: Bool = true, action: @escaping () -> Void) {
        self.title = title; self.symbol = symbol; self.kind = kind; self.height = height; self.font = font
        self.enabled = enabled; self.expand = expand; self.action = action
    }
    /// A literal (or a ternary of literals) is a localization key.
    init(title: LocalizedStringKey, symbol: String? = nil, kind: Kind = .primary, height: CGFloat = 52, font: CGFloat = 16,
         enabled: Bool = true, expand: Bool = true, action: @escaping () -> Void) {
        self.init(title: Text(title), symbol: symbol, kind: kind, height: height, font: font, enabled: enabled, expand: expand, action: action)
    }
    /// A `String` variable is final text: shown as is.
    @_disfavoredOverload
    init<S: StringProtocol>(title: S, symbol: String? = nil, kind: Kind = .primary, height: CGFloat = 52, font: CGFloat = 16,
                            enabled: Bool = true, expand: Bool = true, action: @escaping () -> Void) {
        self.init(title: Text(verbatim: String(title)), symbol: symbol, kind: kind, height: height, font: font, enabled: enabled, expand: expand, action: action)
    }

    var body: some View {
        let btn = Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: font - 2, weight: .semibold)) }
                title.font(Theme.body(font, .semibold)).lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(maxWidth: expand ? .infinity : nil)
            .frame(height: max(32, height - 12))
            .opacity(enabled ? 1 : 0.45)
        }
        .buttonBorderShape(.capsule)
        .disabled(!enabled)

        switch kind {
        case .primary:
            btn.buttonStyle(.glassProminent).tint(Theme.deepAccent)
        case .secondary:
            btn.buttonStyle(.glass)
        case .destructive:
            btn.buttonStyle(.glass).tint(Theme.error)
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: Theme.onAccent
        case .secondary: Theme.text
        case .destructive: Theme.error
        }
    }
}

/// A round icon button (44 by default).
struct RoundIconButton: View {
    let symbol: String
    var size: CGFloat = 44
    var filled = false
    /// The VoiceOver name of the button: a literal is a localization key.
    var label: LocalizedStringKey = ""
    let action: () -> Void

    var body: some View {
        let btn = Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(filled ? Theme.onAccent : Theme.text)
                .frame(width: max(28, size - 12), height: max(28, size - 12))
        }
        .buttonBorderShape(.circle)
        .accessibilityLabel(label)

        if filled {
            btn.buttonStyle(.glassProminent).tint(Theme.accent)
        } else {
            btn.buttonStyle(.glass)
        }
    }
}

/// An uppercase 11-pt section label with an optional count on the right.
struct SectionLabel: View {
    let title: Text
    var trailing: Text?

    init(title: Text, trailing: Text? = nil) { self.title = title; self.trailing = trailing }
    init(title: LocalizedStringKey, trailing: LocalizedStringKey? = nil) { self.init(title: Text(title), trailing: trailing.map { Text($0) }) }
    @_disfavoredOverload init<T: StringProtocol>(title: LocalizedStringKey, trailing: T?) { self.init(title: Text(title), trailing: trailing.map { Text(verbatim: String($0)) }) }

    var body: some View {
        HStack {
            // upper-cased for display only: the key stays « Réglages », not « RÉGLAGES »
            title.font(Theme.display(11, .semibold)).tracking(1.1).foregroundStyle(Theme.muted).textCase(.uppercase)
            Spacer()
            if let trailing { trailing.font(Theme.display(11, .semibold)).foregroundStyle(Theme.muted) }
        }
    }
}

/// A row of a hairline-grouped card: title, optional value, chevron.
struct ListRow: View {
    let title: Text
    var value: Text?
    var valueTint: Color = Theme.muted
    var symbol: String?
    var chevron = true
    var caption: Text?

    init(title: Text, value: Text? = nil, valueTint: Color = Theme.muted, symbol: String? = nil, chevron: Bool = true, caption: Text? = nil) {
        self.title = title; self.value = value; self.valueTint = valueTint; self.symbol = symbol; self.chevron = chevron; self.caption = caption
    }
    /// Literals (and ternaries of literals) are localization keys.
    init(title: LocalizedStringKey, value: LocalizedStringKey? = nil, valueTint: Color = Theme.muted, symbol: String? = nil,
         chevron: Bool = true, caption: LocalizedStringKey? = nil) {
        self.init(title: Text(title), value: value.map { Text($0) }, valueTint: valueTint, symbol: symbol, chevron: chevron, caption: caption.map { Text($0) })
    }
    /// A literal title with a `String` value (a size, a name, a count already localized): the value is shown as is.
    @_disfavoredOverload
    init<V: StringProtocol>(title: LocalizedStringKey, value: V?, valueTint: Color = Theme.muted, symbol: String? = nil,
                            chevron: Bool = true, caption: LocalizedStringKey? = nil) {
        self.init(title: Text(title), value: value.map { Text(verbatim: String($0)) }, valueTint: valueTint, symbol: symbol, chevron: chevron, caption: caption.map { Text($0) })
    }
    /// A `String` title (a file name, a source's name), a literal value or none.
    @_disfavoredOverload
    init<T: StringProtocol>(title: T, value: LocalizedStringKey? = nil, valueTint: Color = Theme.muted, symbol: String? = nil,
                            chevron: Bool = true, caption: LocalizedStringKey? = nil) {
        self.init(title: Text(verbatim: String(title)), value: value.map { Text($0) }, valueTint: valueTint, symbol: symbol, chevron: chevron, caption: caption.map { Text($0) })
    }

    var body: some View {
        HStack(spacing: 12) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.muted).frame(width: 22)
            }
            if caption == nil, let value {
                // Title and value side by side when both fit on one line; otherwise the value goes UNDER the title.  Side by side at
                // any cost, the title (which keeps its line: « Ajouter une source » broke in two) left the value a sliver, and a short
                // value came out one letter per line (« aucune » beside « Ajouter mise à jour ou DLC… » on an iPhone 12 mini).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) {
                        titleText
                        Spacer(minLength: 8)
                        valueText(value).lineLimit(1)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        titleText
                        valueText(value).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                // With a caption, the value sits on the TITLE's line when both fit there, else under the title; the caption always has the
                // row's whole width under them. A value beside the whole block kept its width (layoutPriority) and squeezed title and caption
                // into a column one word wide (« Fiche du jeu » beside « ce qui a été mesuré, en texte », iPhone 15 Pro, 2026-12-07).
                VStack(alignment: .leading, spacing: 2) {
                    if let value {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                titleText
                                Spacer(minLength: 8)
                                valueText(value).lineLimit(1)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                titleText
                                valueText(value).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    } else {
                        titleText
                    }
                    if let caption { caption.font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if chevron { Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim) }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private var titleText: some View {
        title.font(Theme.body(16, .medium)).foregroundStyle(Theme.text).lineLimit(1).minimumScaleFactor(0.85)
    }

    private func valueText(_ value: Text) -> some View {
        value.font(Theme.body(14)).foregroundStyle(valueTint)
    }
}

/// Rows separated by hairlines, in one Surface card (« groupe » of the reference app).
struct GroupCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.cardBorder, lineWidth: 1)))
            .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
}

/// Compact `(i)` button that shows a dark popover with the title and concise explanation on tap.
struct InfoHintButton: View {
    let title: Text
    let message: Text

    init(title: LocalizedStringKey, message: LocalizedStringKey) {
        self.title = Text(title)
        self.message = Text(message)
    }

    /// A `String` message is verbatim (already localized, or data).  Disfavored so that a literal `message:` is a key
    /// (`LocalizedStringKey`), as for `ListRow` and `Text`: without it every literal message was shown in French.
    @_disfavoredOverload
    init(title: LocalizedStringKey, message: String) {
        self.title = Text(title)
        self.message = Text(verbatim: message)
    }

    init(title: Text, message: Text) {
        self.title = title
        self.message = message
    }

    @Environment(\.gameAccent) private var gameAccent
    @Environment(\.gameOnAccent) private var gameOnAccent

    var body: some View {
        Button {
            InfoHintPresenter.present(title: title, message: message, accent: gameAccent, onAccent: gameOnAccent)
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private enum InfoHintPresenter {
    private final class DismissBox { weak var vc: UIViewController? }

    static func present(title: Text, message: Text, accent: Color, onAccent: Color) {
        TopPresenter.presentWhenReady { _ in
            let box = DismissBox()
            let content = InfoHintSheet(title: title, message: message, accent: accent, onAccent: onAccent) {
                box.vc?.dismiss(animated: true)
            }
            let vc = UIHostingController(rootView: content)
            box.vc = vc
            vc.overrideUserInterfaceStyle = .dark
            vc.view.backgroundColor = UIColor(Theme.sheet)
            vc.modalPresentationStyle = .pageSheet
            if let sp = vc.sheetPresentationController {
                sp.detents = [
                    .custom(identifier: .init("infoHint")) { ctx in max(240, ctx.maximumDetentValue * 0.36) },
                    .medium(),
                ]
                sp.prefersGrabberVisible = true
            }
            return vc
        }
    }
}

private struct InfoHintSheet: View {
    let title: Text
    let message: Text
    let accent: Color
    let onAccent: Color
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(accent)
                title
                    .font(Theme.display(16, .bold))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Fermer")
            }

            ScrollView {
                message
                    .font(Theme.body(14))
                    .foregroundStyle(Theme.text.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)

            CapsuleButton(title: "Compris", height: 42, font: 14, action: close)
        }
        .padding(20)
        .background(Theme.sheet.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .environment(\.gameAccent, accent)
        .environment(\.gameOnAccent, onAccent)
    }
}

/// Cover views share their ImageIO work. Only the two active jobs have worker tasks; leaving the
/// viewport removes a queued job when its last consumer goes away. GameScreen flushes this at boot.
enum CoverImageCache {
    static let maxPixels = 1280

    /// The sample is a hash bucket, not identity. Two edits of an equal-sized icon can differ
    /// only between sample points; compare the bytes as well (Data shares storage across views).
    final class Key: NSObject, @unchecked Sendable {
        let data: Data
        let pixels: Int
        private let bucket: Int

        init(_ data: Data, pixels: Int = CoverImageCache.maxPixels) {
            self.data = data
            self.pixels = pixels
            var h = data.count ^ pixels
            data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                let samples = min(raw.count, 64)
                for i in 0..<samples {
                    h = (h &* 16777619) ^ Int(raw[i * (raw.count - 1) / max(1, samples - 1)])
                }
            }
            bucket = h
        }

        override var hash: Int { bucket }
        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return bucket == other.bucket && pixels == other.pixels && data == other.data
        }
    }

    final class Entry: @unchecked Sendable {
        let key: Key
        let image: UIImage
        let backdrop: UIImage?

        init(key: Key, image: UIImage) {
            self.key = key
            self.image = image
            // The deck and its blurred backdrop share one source decode, even during a fling.
            backdrop = key.pixels == CoverImageCache.maxPixels ? Self.downsample(image) : nil
        }

        // Draw from the ready pixels; UIImage's thumbnail API can need the original encoded source.
        private static func downsample(_ image: UIImage) -> UIImage? {
            guard let source = image.cgImage else { return nil }
            let scale = min(1.0, 48.0 / Double(max(source.width, source.height)))
            let w = max(1, Int(Double(source.width) * scale))
            let h = max(1, Int(Double(source.height) * scale))
            guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                         space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            bitmap.interpolationQuality = .medium
            bitmap.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let thumbnail = bitmap.makeImage() else { return nil }
            return UIImage(cgImage: thumbnail)
        }

        var cost: Int {
            func bytes(_ image: UIImage?) -> Int {
                guard let cg = image?.cgImage else { return 0 }
                return cg.bytesPerRow * cg.height
            }
            return key.data.count + bytes(image) + bytes(backdrop)
        }
    }

    @MainActor private static let cache: NSCache<Key, Entry> = {
        let c = NSCache<Key, Entry>()
        c.totalCostLimit = ProcessInfo.processInfo.physicalMemory <= (8 << 30) ? 96 << 20 : 144 << 20
        c.countLimit = 160
        return c
    }()

    @MainActor private final class Job {
        let key: Key
        var priority: Int
        var waiters: [UUID: CheckedContinuation<Entry?, Never>] = [:]
        init(key: Key, priority: Int) { self.key = key; self.priority = priority }
    }

    @MainActor private static var jobs: [Key: Job] = [:]
    @MainActor private static var pending: [Job] = []
    @MainActor private static var running = 0

    @MainActor static func cached(_ key: Key) -> Entry? { cache.object(forKey: key) }

    /// The selected artwork jumps ahead of visible rows; padded deck slots are speculative.
    @MainActor static func load(_ key: Key, priority: Int = 1) async -> Entry? {
        guard !Task.isCancelled else { return nil }
        if let hit = cached(key) { return hit }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning: nil); return }
                if let job = jobs[key] {
                    job.priority = max(job.priority, priority)
                    job.waiters[id] = continuation
                } else {
                    let job = Job(key: key, priority: priority)
                    job.waiters[id] = continuation
                    jobs[key] = job
                    pending.append(job)
                    startNext()
                }
            }
        } onCancel: {
            Task { @MainActor in
                guard let job = jobs[key], let waiter = job.waiters.removeValue(forKey: id) else { return }
                waiter.resume(returning: nil)
                // Keep a running decode joinable if the user reverses direction before it finishes.
                if job.waiters.isEmpty, let index = pending.firstIndex(where: { $0 === job }) {
                    pending.remove(at: index)
                    jobs[key] = nil
                }
            }
        }
    }

    @MainActor private static func startNext() {
        guard running < 2, !pending.isEmpty else { return }
        let index = pending.firstIndex { $0.priority == 2 } ?? pending.firstIndex { $0.priority == 1 } ?? 0
        let job = pending.remove(at: index)
        let key = job.key
        running += 1
        Task.detached(priority: job.priority == 0 ? .utility : .userInitiated) {
            let result: Entry? = autoreleasepool {
                decode(key.data, maxPixels: key.pixels).map { Entry(key: key, image: $0) }
            }
            await MainActor.run {
                running -= 1
                // A game may have started, or a new job may own this same key after a flush.
                if jobs[key] === job {
                    jobs[key] = nil
                    if let result, !job.waiters.isEmpty { cache.setObject(result, forKey: key, cost: result.cost) }
                    for waiter in job.waiters.values { waiter.resume(returning: result) }
                }
                startNext()
            }
        }
    }

    @MainActor static func removeAll() {
        for job in jobs.values {
            for waiter in job.waiters.values { waiter.resume(returning: nil) }
            job.waiters.removeAll()
        }
        jobs.removeAll()
        pending.removeAll()
        cache.removeAllObjects()
    }

    nonisolated private static func decode(_ data: Data, maxPixels: Int) -> UIImage? {
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithData(data as CFData, opts as CFDictionary) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts as CFDictionary) as? [CFString: Any]
        let srcW = (props?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
        let srcH = (props?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
        let orientation = (props?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        // When the source already fits within `maxPixels` and is upright, decode directly without thumbnail resampling.
        if srcW > 0, srcH > 0, max(srcW, srcH) <= maxPixels, orientation == 1 {
            let directOpts: [CFString: Any] = [kCGImageSourceShouldCacheImmediately: true]
            if let cg = CGImageSourceCreateImageAtIndex(src, 0, directOpts as CFDictionary) {
                let img = UIImage(cgImage: cg)
                return img.preparingForDisplay() ?? img
            }
        }
        let targetMax = (srcW > 0 && srcH > 0) ? min(maxPixels, max(srcW, srcH)) : maxPixels
        let thumb: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: targetMax,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumb as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        return img.preparingForDisplay() ?? img
    }
}

/// A cover: the icon, else the name's colour with its initials; strictly clipped so square covers never leak corners.
struct CoverView: View {
    let name: String
    var icon: Data?
    var cloud = false
    var desaturateCloud = true
    var radius: CGFloat = 10
    var initialsSize: CGFloat = 26
    @Environment(\.displayScale) private var displayScale
    @State private var pixels = 0
    @State private var loaded: CoverImageCache.Entry?

    var body: some View {
        let k = pixels > 0 ? icon.map { CoverImageCache.Key($0, pixels: pixels) } : nil
        let img = k.flatMap { key in loaded?.key == key ? loaded?.image : CoverImageCache.cached(key)?.image }
        let shouldDesaturate = cloud && desaturateCloud
        Color.clear
            .background {
                if shouldDesaturate {
                    LinearGradient(colors: [Color(hex: 0x45454C), Color(hex: 0x26262C)], startPoint: .topLeading, endPoint: .bottomTrailing)
                } else {
                    Theme.coverColour(for: name)
                }
            }
            .overlay {
                if let img {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                        .saturation(shouldDesaturate ? 0 : 1)
                        .brightness(shouldDesaturate ? -0.08 : 0)
                        .opacity(shouldDesaturate ? 0.75 : 1)
                } else if icon == nil {
                    Text(Theme.initials(name))
                        .font(Theme.display(initialsSize, .heavy))
                        .foregroundStyle(Color.white.opacity(0.88))
                }
                // a cover still decoding shows its colour alone (no initials flashing before the picture)
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .onGeometryChange(for: Int.self) { geometry in
                let side = max(geometry.size.width, geometry.size.height) * displayScale
                return side <= 0 ? 0 : side <= 256 ? 256 : side <= 640 ? 640 : CoverImageCache.maxPixels
            } action: { pixels = $0 }
            .task(id: k) {
                guard !Task.isCancelled, loaded?.key != k else { return }
                loaded = nil
                guard let k, let result = await CoverImageCache.load(k), !Task.isCancelled else { return }
                loaded = result
            }
            .onDisappear { loaded = nil }
    }
}

extension View {
    /// The dashed amber line marking an empty place or an item in progress (NXPocketApple ShellStyle).
    func shellStitched(radius: CGFloat = 20) -> some View {
        overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        )
    }
}

func byteText(_ n: Int64) -> String {
    let f = ByteCountFormatter()
    f.allowedUnits = [.useMB, .useGB, .useTB]
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f.string(fromByteCount: n)
}

/// File size formatter that includes bytes/KB and never spells out zero ("0 ko", not "Zéro ko").
func fileByteText(_ n: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f.string(fromByteCount: n)
}
