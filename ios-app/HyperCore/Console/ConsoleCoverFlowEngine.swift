import QuartzCore
import SwiftUI
import UIKit

// MARK: - S2Arm 3D Cover Flow Math (exact port from shell/Sources/ShellUI/CoverFlowView.swift)

/// Exact windowing formula from S2Arm's `CoverFlowWindow`:
/// `FlowTilt` / `DeckCardTransform` compress distant card centres to 0.49 cover widths apart
/// (1.04 stride minus 0.55 offset) with 0.27 cover widths outward edge offset; preload 1 extra slot each side.
enum ConsoleCoverFlowWindow {
    static func indices(count: Int, offset: CGFloat, width: CGFloat, cover: CGFloat) -> Range<Int> {
        guard count > 0, cover > 0, cover.isFinite, width.isFinite, offset.isFinite else { return 0..<0 }
        let centre = min(CGFloat(count - 1), max(0, offset))
        let radius = max(1, (max(0, width) / 2 + cover * 0.23) / (cover * 0.49)) + 1
        let lower = Int(max(0, floor(centre - radius)))
        let upper = Int(min(CGFloat(count), ceil(centre + radius) + 1))
        return lower..<upper
    }
}

/// Pure rigid-body deck physics ported verbatim from S2Arm's `DeckMath`.
enum ConsoleDeckMath {
    /// Momentum friction: v(t) = v₀·e^(−λt), total travel v₀/λ.
    static let momentumDecay: CGFloat = 2.6
    /// Below this speed (cards/sec) momentum hands over to the snap: remainder is ≤ half a card.
    static let momentumSnapVelocity: CGFloat = 1.2

    /// Landing card: logical offset + 220 ms velocity projection (cards/ms), rounded and clamped to range.
    static func cardSnap(logicalCards: CGFloat, velocityCards: CGFloat, count: Int) -> Int {
        let projected = logicalCards + velocityCards * 220
        return min(max(0, count - 1), max(0, Int(projected.rounded())))
    }

    /// Display offset: 1:1 inside `[0, count-1]`, overshoot rubber-banded ×0.35.
    static func rubberBand(logical: CGFloat, count: Int) -> CGFloat {
        let maxCards = CGFloat(max(0, count - 1))
        if logical < 0 { return logical * 0.35 }
        if logical > maxCards { return maxCards + (logical - maxCards) * 0.35 }
        return logical
    }

    /// True release velocity (cards/sec) sampled from the drag's last 120 ms window.
    /// DragGesture's own velocity is damped and can understate a flick's tail speed by up to half.
    static func releaseVelocity(
        samples: [(time: Date, logical: CGFloat)],
        endTime: Date,
        endLogical: CGFloat,
        fallback: CGFloat
    ) -> CGFloat {
        let window = samples.filter { endTime.timeIntervalSince($0.time) <= 0.12 }
        guard let first = window.first else { return fallback }
        let span = endTime.timeIntervalSince(first.time)
        guard span >= 0.05 else { return fallback }
        let slope = (endLogical - first.logical) / CGFloat(span)
        if fallback != 0, slope != 0, (slope > 0) != (fallback > 0) { return fallback }
        return min(60, max(-60, slope))
    }

    enum Landing: Equatable {
        case momentum(velocityPerSecond: CGFloat)
        case settle(card: Int, velocityCards: CGFloat)
    }

    static func landing(
        logical: CGFloat,
        samples: [(time: Date, logical: CGFloat)],
        endTime: Date,
        velocityPoints: CGFloat,
        stride: CGFloat,
        offset: CGFloat,
        count: Int,
        reduceMotion: Bool
    ) -> Landing {
        guard count > 1, stride > 0 else { return .settle(card: 0, velocityCards: 0) }
        let velocity = -velocityPoints / 1000 / stride
        let card = cardSnap(logicalCards: logical, velocityCards: velocity, count: count)
        let velocityPerSecond = releaseVelocity(samples: samples, endTime: endTime, endLogical: logical, fallback: velocity * 1000)
        let estimatedCard = cardSnap(logicalCards: logical, velocityCards: velocityPerSecond / 1000, count: count)
        if !reduceMotion,
           abs(velocityPerSecond) > momentumSnapVelocity,
           abs(CGFloat(estimatedCard) - offset) > 1,
           offset >= 0,
           offset <= CGFloat(count - 1) {
            return .momentum(velocityPerSecond: velocityPerSecond)
        }
        return .settle(card: card, velocityCards: velocity)
    }

    /// Analytical frame-rate independent momentum integration: Δoffset = v/λ·(1 − e^(−λΔt)).
    static func momentumStep(offset: CGFloat, velocity: CGFloat, dt: CGFloat) -> (offset: CGFloat, velocity: CGFloat) {
        let decay = CGFloat(exp(Double(-momentumDecay * dt)))
        return (offset + velocity / momentumDecay * (1 - decay), velocity * decay)
    }

    /// Exact S2Arm settle animation curves.
    static func settleAnimation(distanceCards: CGFloat, releaseVelocityCards: CGFloat? = nil, reduceMotion: Bool) -> Animation {
        if reduceMotion { return .linear(duration: 0.2) }
        let strides = Double(abs(distanceCards))
        if strides > 1, releaseVelocityCards != nil {
            return .timingCurve(0.40, 0.46, 0.80, 1, duration: min(0.85, 0.10 + 0.15 * strides))
        }
        return .timingCurve(0.22, 0.61, 0.36, 1, duration: min(0.55, 0.3 + 0.09 * max(0, strides - 1)))
    }
}

// MARK: - Unified Animatable 3D Card Transform (exact port of S2Arm DeckCardTransform)

/// Drives every card's 3D turn, scale, pull-in, far retreat, brightness, zIndex and edge fade
/// as pure functions of one shared scalar `offset` so every card moves on one synchronized clock at 120Hz.
struct ConsoleDeckCardTransform: ViewModifier, Animatable {
    let index: Int
    var offset: CGFloat
    let width: CGFloat
    let stride: CGFloat
    let cover: CGFloat
    let areaH: CGFloat
    let radius: CGFloat
    let perspective: CGFloat
    let tiltDegrees: CGFloat
    let nearScaleDrop: CGFloat
    let displayScale: CGFloat
    let reduceMotion: Bool

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        let place = CGFloat(index) - offset
        let near = max(-1, min(1, place))
        let tilt = max(-1.5, min(1.5, place))
        let far = place > 1 ? place - 1 : place < -1 ? place + 1 : 0
        let edgeOpacity = min(1, max(0, (2.8 - Double(abs(place))) / 0.8))
        let isSettledCenter = abs(place) < 0.001
        let angle = (reduceMotion || isSettledCenter) ? 0 : -tilt * tiltDegrees
        let dimOpacity = isSettledCenter ? 0 : (Double(abs(near)) * 0.28 + Double(min(abs(far), 1)) * 0.12)
        let rawX = width / 2 + place * stride - near * cover * 0.22 - far * cover * 0.46
        let rawY = areaH / 2
        let scale = max(1, displayScale)
        let posX = isSettledCenter ? (rawX * scale).rounded() / scale : rawX
        let posY = isSettledCenter ? (rawY * scale).rounded() / scale : rawY
        content
            // Use a pure scrim overlay instead of `.brightness(...)` so SwiftUI never runs an
            // offscreen CoreImage filter pass that softens foreground artwork on Retina displays.
            .overlay {
                if dimOpacity > 0.001 {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.black.opacity(dimOpacity))
                        .allowsHitTesting(false)
                }
            }
            // Drop perspective warping when settled at center so the active cover stays 1:1 pixel sharp.
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: isSettledCenter ? 0 : perspective)
            .scaleEffect(isSettledCenter ? 1.0 : (1 - abs(near) * nearScaleDrop))
            .position(x: posX, y: posY)
            .zIndex(-Double(abs(place)))
            .opacity(edgeOpacity)
            .allowsHitTesting(edgeOpacity > 0.05)
    }
}

// MARK: - High Refresh Rate (120Hz ProMotion) Display Link Driver

@MainActor
final class ConsoleDeckMomentumDriver: NSObject {
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    var onTick: ((CGFloat) -> Void)?

    func start() {
        invalidateClock()
        lastTimestamp = 0
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        invalidateClock()
        onTick = nil
    }

    private func invalidateClock() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let now = link.timestamp
        if lastTimestamp == 0 {
            lastTimestamp = now
            return
        }
        let dt = CGFloat(now - lastTimestamp)
        lastTimestamp = now
        onTick?(min(dt, 0.05))
    }
}

// MARK: - iOS 17-Compatible Two-Finger Trackpad Scroll (Magic Keyboard / Mouse Wheel)

struct ConsoleDeckTrackpadScroll: ViewModifier {
    var changed: (CGFloat, Date) -> Void
    var ended: (CGFloat, Date) -> Void

    func body(content: Content) -> some View {
        content.background(
            TrackpadScrollHost(changed: changed, ended: ended)
                .allowsHitTesting(true)
        )
    }

    private struct TrackpadScrollHost: UIViewRepresentable {
        var changed: (CGFloat, Date) -> Void
        var ended: (CGFloat, Date) -> Void

        final class Coordinator: NSObject {
            var changed: (CGFloat, Date) -> Void
            var ended: (CGFloat, Date) -> Void

            init(changed: @escaping (CGFloat, Date) -> Void, ended: @escaping (CGFloat, Date) -> Void) {
                self.changed = changed
                self.ended = ended
            }

            @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
                switch recognizer.state {
                case .began, .changed:
                    changed(recognizer.translation(in: recognizer.view).x, Date())
                case .ended:
                    ended(recognizer.velocity(in: recognizer.view).x, Date())
                case .cancelled, .failed:
                    ended(0, Date())
                default:
                    break
                }
            }
        }

        func makeCoordinator() -> Coordinator {
            Coordinator(changed: changed, ended: ended)
        }

        func makeUIView(context: Context) -> UIView {
            let view = UIView()
            view.backgroundColor = .clear
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
            pan.allowedScrollTypesMask = .continuous
            pan.allowedTouchTypes = []
            view.addGestureRecognizer(pan)
            return view
        }

        func updateUIView(_ uiView: UIView, context: Context) {
            context.coordinator.changed = changed
            context.coordinator.ended = ended
        }
    }
}

// MARK: - S2Arm Blurred Ambient Backdrop (uses 48px cached thumbnail for 120Hz fluidity)

struct ConsoleCoverFlowBackdrop: View {
    let item: ShelfItem?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var thumb: (key: String, image: UIImage)?

    private var iconKey: String? { item?.icon.map { CoverImageCache.key($0) } }

    var body: some View {
        let key = iconKey
        let resolved: UIImage? = {
            guard let key else { return nil }
            if let thumb, thumb.key == key { return thumb.image }
            return CoverImageCache.cachedThumbnail(key: key)
        }()
        let fallbackPalette = item.map { CoverPalette.forItem(name: $0.name, iconData: $0.icon) } ?? CoverPalette.defaultFallback

        // Strictly isolate the backdrop inside a clipped GeometryReader so a 1:1 square
        // thumbnail using `.scaledToFill()` can NEVER report width×width back to a parent ZStack
        // (the exact root cause of the post-load downward jump in landscape Cover Flow).
        GeometryReader { bgGeo in
            let w = bgGeo.size.width
            let h = bgGeo.size.height
            ZStack {
                ConsolePalette.background
                Group {
                    if let resolved {
                        Image(uiImage: resolved)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFill()
                            .frame(width: w, height: h)
                            .clipped()
                    } else {
                        LinearGradient(
                            colors: [fallbackPalette.glow.opacity(0.65), ConsolePalette.background],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: w, height: h)
                    }
                }
                .scaleEffect(1.3)
                .blur(radius: 60, opaque: true)
                .saturation(1.25)
                .opacity(0.75)
                .id(item?.id ?? "empty")
                .transition(.opacity)

                // Exact S2Arm contrast vignettes
                RadialGradient(
                    colors: [.clear, ConsolePalette.background.opacity(0.75)],
                    center: .init(x: 0.5, y: 0.4),
                    startRadius: 80,
                    endRadius: max(600, max(w, h) * 0.78)
                )
                LinearGradient(
                    colors: [.black.opacity(0.25), .clear, ConsolePalette.background.opacity(0.85)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: w, height: h)
            .clipped()
        }
        .animation(reduceMotion ? .linear(duration: 0.2) : .easeInOut(duration: 0.45), value: item?.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task(id: key) {
            guard let key, let data = item?.icon else { return }
            if CoverImageCache.cachedThumbnail(key: key) != nil {
                thumb = (key, CoverImageCache.cachedThumbnail(key: key)!)
                return
            }
            let decoded = await Task.detached(priority: .utility) {
                CoverImageCache.thumbnail(for: data, key: key)
            }.value
            if let decoded, !Task.isCancelled {
                thumb = (key, decoded)
            }
        }
    }
}

// MARK: - S2Arm 16:9 Cover Card (crisp square icon over blurred self-backdrop + radial install mask)

struct ConsoleCoverCard: View {
    let item: ShelfItem
    let radius: CGFloat
    var showsState = true
    @State private var fullImg: (key: String, image: UIImage)?

    private var iconKey: String? { item.icon.map { CoverImageCache.key($0) } }
    private var isCloud: Bool { item.state == .cloudOnly }
    private var isFav: Bool { UIPrefs.isFavorite(item.favoriteKey) }

    var body: some View {
        let key = iconKey
        let full = key.flatMap { k in (fullImg?.key == k ? fullImg?.image : nil) ?? CoverImageCache.cached(key: k) }
        let displayTitle = ChineseGameTitleDB.displayName(for: item)

        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let badgePad = max(10, side * 0.045)
            let dotSize = max(8, min(12, side * 0.034))

            ZStack {
                if let full {
                    // Full-bleed edge-to-edge 1:1 Switch game art: zero wasted blurred inner margin, zero blur filter on foreground.
                    Image(uiImage: full)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .scaledToFill()
                        .frame(width: side, height: side)
                        .saturation(isCloud ? 0.15 : 1.0)
                        .brightness(isCloud ? -0.06 : 0)
                } else {
                    ConsolePlaceholderArt(title: displayTitle, seed: item.favoriteKey)
                }

                // Active build or download clockwise radial veil (S2Arm InstallMask)
                if item.state == .building || item.state == .downloading || item.state == .paused {
                    ConsoleInstallMask(
                        fraction: item.progress,
                        paused: item.state == .paused
                    )
                }
            }
            .frame(width: side, height: side)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .background {
                // Separate drop-shadow shape behind the artwork so CoreAnimation never rasterizes the cover image offscreen.
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Color.black.opacity(0.95))
                    .shadow(color: .black.opacity(0.52), radius: radius * 0.72, y: radius * 0.40)
            }
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75)
            )
            .overlay(alignment: .topLeading) {
                if showsState && isFav {
                    Image(systemName: "star.fill")
                        .font(.system(size: max(10, dotSize * 1.05), weight: .bold))
                        .foregroundStyle(Theme.warn)
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.52)))
                        .padding(badgePad)
                }
            }
            .overlay(alignment: .topTrailing) {
                if item.state == .cloudOnly || item.state == .downloading {
                    Image(systemName: "icloud")
                        .font(.system(size: max(11, dotSize * 1.1), weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.52)))
                        .padding(badgePad)
                } else if item.updateAvailable || item.staleReason != nil {
                    Image(systemName: item.staleReason != nil ? "arrow.triangle.2.circlepath" : "arrow.up.circle.fill")
                        .font(.system(size: max(11, dotSize * 1.1), weight: .semibold))
                        .foregroundStyle(ConsolePalette.attention)
                        .padding(6)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .padding(badgePad)
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .task(id: key) {
            guard let key, let data = item.icon else { return }
            if CoverImageCache.cached(key: key) == nil {
                let decoded = await Task.detached(priority: .userInitiated) {
                    CoverImageCache.decodeAndStore(data, key: key)
                }.value
                if let decoded, !Task.isCancelled { fullImg = (key, decoded) }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Deterministic book-cover placeholder art ported from S2Arm `PlaceholderArt`.
private struct ConsolePlaceholderArt: View {
    let title: String
    let seed: String

    private static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(UInt64(5381)) { ($0 &* 33) ^ UInt64($1) }
    }

    var body: some View {
        let hue = Double(Self.stableHash(seed) % 360) / 360.0
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [
                        Color(hue: hue, saturation: 0.42, brightness: 0.36),
                        Color(hue: hue, saturation: 0.55, brightness: 0.13),
                    ],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
                Circle()
                    .fill(Color(hue: hue, saturation: 0.30, brightness: 0.62).opacity(0.30))
                    .frame(width: side * 1.1, height: side * 1.1)
                    .position(x: geo.size.width * 0.8, y: geo.size.height * 0.22)
                Text(title)
                    .font(Theme.display(max(11, side * 0.15), .heavy))
                    .foregroundStyle(ConsolePalette.cream.opacity(0.92))
                    .lineLimit(2)
                    .minimumScaleFactor(0.5)
                    .padding(side * 0.11)
            }
        }
    }
}

struct ConsoleStateDot: View {
    let state: ShelfState
    var stale = false
    var size: CGFloat = 10

    var color: Color {
        if stale { return ConsolePalette.attention }
        switch state {
        case .built: return ConsolePalette.ready
        case .building, .paused, .downloading: return ConsolePalette.attention
        case .notBuilt, .cloudOnly: return ConsolePalette.muted
        }
    }

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .padding(size * 0.32)
            .background(Circle().fill(Color.black.opacity(0.55)))
            .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
            .accessibilityHidden(true)
    }
}

private struct ConsoleInstallMask: View {
    let fraction: Double
    let paused: Bool

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ConsoleRemainingPie(done: paused ? 0 : fraction)
                    .fill(Color.black.opacity(0.56))
                    .animation(.linear(duration: 0.35), value: fraction)
                Circle()
                    .strokeBorder(Color.white.opacity(0.85), lineWidth: max(1.5, side * 0.02))
                    .frame(width: side * 0.34, height: side * 0.34)
                    .overlay {
                        if paused {
                            Image(systemName: "pause.fill")
                                .font(.system(size: side * 0.12, weight: .bold))
                        } else {
                            ConsoleDonePie(fraction: fraction)
                                .fill(Color.white.opacity(0.85))
                                .clipShape(Circle())
                                .padding(side * 0.04)
                                .animation(.linear(duration: 0.35), value: fraction)
                        }
                    }
                    .foregroundStyle(Color.white.opacity(0.9))
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}

private struct ConsoleRemainingPie: Shape {
    var done: Double
    var animatableData: Double {
        get { done }
        set { done = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = hypot(rect.width, rect.height) / 2
        let d = min(1, max(0, done))
        var p = Path()
        if d >= 1 { return p }
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: .degrees(-90 + 360 * d), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

private struct ConsoleDonePie: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = hypot(rect.width, rect.height) / 2
        let f = min(1, max(0, fraction))
        var p = Path()
        if f <= 0 { return p }
        p.move(to: c)
        p.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * f), clockwise: false)
        p.closeSubpath()
        return p
    }
}

// MARK: - Unified 3D Cover Flow Deck Train (works identically on 1..N games, iOS 17+, 120Hz)

struct ConsoleCoverFlowDeck: View {
    let items: [ShelfItem]
    @Binding var selectedID: String?
    let cover: CGFloat
    let width: CGFloat
    var strideRatio: CGFloat = 1.06
    var perspective: CGFloat = 0.45
    var tiltDegrees: CGFloat = 28
    var nearScaleDrop: CGFloat = 0.20
    let onPrimary: (ShelfItem) -> Void
    let onContextMenuOpen: (ShelfItem) -> Void
    let onRequestStep: (() -> Int?)? // optional external trigger hook

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator

    @State private var deckOffset: CGFloat = 0
    @State private var deckDragStart: CGFloat = 0
    @State private var deckDragLogical: CGFloat = 0
    @State private var deckDragSamples: [(time: Date, logical: CGFloat)] = []
    @State private var deckDragging = false
    @State private var deckIsSettled = true
    @State private var deckEpoch = 0
    @State private var deckMomentumActive = false
    @State private var deckMomentumVelocity: CGFloat = 0
    @State private var deckDriver = ConsoleDeckMomentumDriver()
    @State private var deckTapAdjudicatedAt = Date.distantPast

    private var selectedIndex: Int {
        items.firstIndex { $0.id == selectedID } ?? 0
    }

    private var stride: CGFloat { cover * strideRatio }
    private var areaH: CGFloat { cover * 1.04 }

    var body: some View {
        let visible = ConsoleCoverFlowWindow.indices(count: items.count, offset: deckOffset, width: width, cover: cover)

        ZStack {
            // Invisible full-band drag host so swiping empty space beside the cards still scrolls the deck (S2Arm fix).
            Rectangle()
                .fill(Color.white.opacity(0.001))
                .frame(width: width, height: areaH)
                .modifier(ConsoleDeckTrackpadScroll(
                    changed: { deckDragMoved(translation: $0, time: $1) },
                    ended: { deckDragEnded(velocity: $0, time: $1) }
                ))
                .accessibilityHidden(true)

            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if visible.contains(index) || item.id == selectedID {
                    cardButton(item: item, index: index)
                        .modifier(ConsoleDeckCardTransform(
                            index: index,
                            offset: deckOffset,
                            width: width,
                            stride: stride,
                            cover: cover,
                            areaH: areaH,
                            radius: cover * 0.13,
                            perspective: perspective,
                            tiltDegrees: tiltDegrees,
                            nearScaleDrop: nearScaleDrop,
                            displayScale: displayScale,
                            reduceMotion: reduceMotion
                        ))
                }
            }
        }
        .frame(width: width, height: areaH)
        .contentShape(Rectangle())
        .simultaneousGesture(deckDrag)
        .onAppear { snapToSelection() }
        .onChange(of: items.map(\.id)) { _, _ in snapToSelection() }
        .onChange(of: selectedID) { _, _ in syncDeckOffset() }
        .onDisappear { stopMomentum() }
    }

    private func cardButton(item: ShelfItem, index: Int) -> some View {
        let chosen = index == selectedIndex
        let radius = cover * 0.13
        let displayTitle = ChineseGameTitleDB.displayName(for: item)
        return Button {
            deckTapCard(index: index)
        } label: {
            ConsoleCoverCard(item: item, radius: radius, showsState: true)
                .frame(width: cover, height: cover)
        }
        .buttonStyle(.plain)
        .overlay {
            if chosen && coordinator.focusVisible && coordinator.focusedID == "lib.cover" && coordinator.topOverlayLayer == nil {
                RoundedRectangle(cornerRadius: radius + 5, style: .continuous)
                    .strokeBorder(ConsolePalette.cream, lineWidth: 3)
                    .padding(-5)
                    .allowsHitTesting(false)
                    .transition(.identity)
            }
        }
        .background {
            if chosen {
                GeometryReader { geo in
                    let frame = geo.frame(in: .named("consoleShell"))
                    Color.clear
                        .onAppear {
                            coordinator.buffer.set(
                                ConsoleFocusTarget(id: "lib.cover", frame: frame) {
                                    onPrimary(item)
                                },
                                layer: .library
                            )
                        }
                        .onChange(of: frame) { _, newFrame in
                            coordinator.buffer.set(
                                ConsoleFocusTarget(id: "lib.cover", frame: newFrame) {
                                    onPrimary(item)
                                },
                                layer: .library
                            )
                        }
                        .onChange(of: item.id) { _, _ in
                            coordinator.buffer.set(
                                ConsoleFocusTarget(id: "lib.cover", frame: geo.frame(in: .named("consoleShell"))) {
                                    onPrimary(item)
                                },
                                layer: .library
                            )
                        }
                }
            }
        }
        .contextMenu {
            ItemMenu(item: item)
        }
        .accessibilityLabel(displayTitle)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    // MARK: Drag & Trackpad Physics

    private var deckDrag: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                deckDragMoved(translation: value.translation.width, time: value.time)
            }
            .onEnded { value in
                deckDragEnded(velocity: value.velocity.width, time: value.time)
            }
    }

    private func deckDragMoved(translation: CGFloat, time: Date) {
        guard !items.isEmpty, stride > 0 else { return }
        if !deckDragging {
            deckDragging = true
            stopMomentum()
            deckDragStart = deckOffset
            deckDragSamples = [(time: time, logical: deckOffset)]
            beginDeckScroll()
        }
        let logical = deckDragStart - translation / stride
        deckDragLogical = logical
        deckDragSamples.append((time: time, logical: logical))
        deckDragSamples.removeAll { time.timeIntervalSince($0.time) > 0.12 }
        deckOffset = ConsoleDeckMath.rubberBand(logical: logical, count: items.count)
        let nearest = min(items.count - 1, max(0, Int(logical.rounded())))
        if items.indices.contains(nearest), items[nearest].id != selectedID {
            selectedID = items[nearest].id
        }
    }

    private func deckDragEnded(velocity: CGFloat, time: Date) {
        guard deckDragging else { return }
        deckDragging = false
        switch ConsoleDeckMath.landing(
            logical: deckDragLogical,
            samples: deckDragSamples,
            endTime: time,
            velocityPoints: velocity,
            stride: stride,
            offset: deckOffset,
            count: items.count,
            reduceMotion: reduceMotion
        ) {
        case .momentum(let v):
            startMomentum(velocityPerSecond: v)
        case .settle(let card, let vCards):
            withAnimation(ConsoleDeckMath.settleAnimation(
                distanceCards: CGFloat(card) - deckOffset,
                releaseVelocityCards: vCards,
                reduceMotion: reduceMotion
            )) {
                deckOffset = CGFloat(card)
            }
            if items.indices.contains(card) { selectedID = items[card].id }
            finishDeckScroll(epoch: deckEpoch)
        }
    }

    private func deckTapCard(index idx: Int) {
        guard coordinator.allowsDirectPress() else { return }
        stopMomentum()
        let place = CGFloat(idx) - deckOffset
        if Date().timeIntervalSince(deckTapAdjudicatedAt) < 0.4 { return }
        deckTapAdjudicatedAt = Date()
        if idx != selectedIndex || abs(place) > 0.02 {
            beginDeckScroll()
            withAnimation(ConsoleDeckMath.settleAnimation(
                distanceCards: CGFloat(idx) - deckOffset,
                reduceMotion: reduceMotion
            )) {
                deckOffset = CGFloat(idx)
            }
            if items.indices.contains(idx) { selectedID = items[idx].id }
            finishDeckScroll(epoch: deckEpoch)
        } else if deckIsSettled && !deckDragging, items.indices.contains(idx) {
            onPrimary(items[idx])
        }
    }

    private func startMomentum(velocityPerSecond: CGFloat) {
        beginDeckScroll()
        deckMomentumActive = true
        deckMomentumVelocity = velocityPerSecond
        deckDriver.onTick = { dt in
            momentumTick(dt: dt)
        }
        deckDriver.start()
    }

    private func momentumTick(dt: CGFloat) {
        guard !items.isEmpty else { stopMomentum(); return }
        let velocity = deckMomentumVelocity
        let step = ConsoleDeckMath.momentumStep(offset: deckOffset, velocity: velocity, dt: dt)
        deckMomentumVelocity = step.velocity
        var next = step.offset
        let maxCards = CGFloat(items.count - 1)
        var hitBound = false
        if next <= 0, velocity < 0 {
            next = 0
            hitBound = true
        } else if next >= maxCards, velocity > 0 {
            next = maxCards
            hitBound = true
        }
        deckOffset = next
        let nearest = min(items.count - 1, max(0, Int(next.rounded())))
        if items.indices.contains(nearest), items[nearest].id != selectedID {
            selectedID = items[nearest].id
        }
        if hitBound {
            endMomentum(snapTo: Int(next))
        } else if abs(deckMomentumVelocity) <= ConsoleDeckMath.momentumSnapVelocity {
            endMomentum(snapTo: nearest)
        }
    }

    private func endMomentum(snapTo card: Int) {
        stopMomentum()
        withAnimation(ConsoleDeckMath.settleAnimation(
            distanceCards: CGFloat(card) - deckOffset,
            reduceMotion: reduceMotion
        )) {
            deckOffset = CGFloat(card)
        }
        if items.indices.contains(card) { selectedID = items[card].id }
        finishDeckScroll(epoch: deckEpoch)
    }

    private func stopMomentum() {
        deckDriver.stop()
        deckMomentumActive = false
        deckMomentumVelocity = 0
    }

    private func beginDeckScroll() {
        deckEpoch += 1
        deckIsSettled = false
    }

    private func finishDeckScroll(epoch: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            if deckEpoch == epoch { deckIsSettled = true }
        }
    }

    private func snapToSelection() {
        guard !deckDragging else { return }
        stopMomentum()
        deckEpoch += 1
        deckIsSettled = true
        let target = CGFloat(selectedIndex)
        guard deckOffset != target else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { deckOffset = target }
    }

    private func syncDeckOffset() {
        guard !deckDragging, !deckMomentumActive else { return }
        let target = CGFloat(selectedIndex)
        guard abs(deckOffset - target) > 0.001 else { return }
        beginDeckScroll()
        withAnimation(ConsoleDeckMath.settleAnimation(
            distanceCards: target - deckOffset,
            reduceMotion: reduceMotion
        )) {
            deckOffset = target
        }
        finishDeckScroll(epoch: deckEpoch)
    }
}
