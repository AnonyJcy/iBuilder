import GameController
import SwiftUI
import UIKit

/// Minimal Switch-style landscape home screen (default on iPad and iPhone in landscape).
///
/// Design:
/// - Edge-to-edge blurred ambient backdrop tinted by the selected game's cover.
/// - All foreground controls stay inside SwiftUI's safe area (clears iPad Air's left-side camera bezel cleanly).
/// - No permanent sidebar or telemetry card on the main screen: only the selected game's title, a centered
///   single-row cover carousel, a Switch-style bottom circular icon dock (Build, Game Options, Settings, and
///   optional sidebar toggle on iPad), and subtle gamepad glyph hints.
/// - Full `GCController` navigation: D-pad / left stick X selects games, `A` launches / builds / resumes / downloads,
///   `X` / `Y` / `Menu` opens the game's detail sheet (`GameSheet`), `L1` / `R1` cycles tabs, and `B` closes the
///   sheet or returns to Home from Build / Settings. Releases all handlers while a game is running.
struct ConsoleLandscapeLibraryView: View {
    let items: [ShelfItem]
    @Binding var tab: RootView.Tab
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var chain: ChainRunner
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var queue: BuildQueue
    @EnvironmentObject private var shelf: Shelf
    @ObservedObject private var games = GamesFolder.shared
    @ObservedObject private var remoteCovers = RemoteCovers.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var focused: String?
    @StateObject private var gamepad = ConsoleGamepadController()

    private var sortMode: LibrarySort {
        LibrarySort(rawValue: UIPrefs.librarySort) ?? .recent
    }
    private var isPadIdiom: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private var sidePad: CGFloat { isPadIdiom ? 36 : 20 }
    private var selectedCoverSize: CGFloat { isPadIdiom ? 212 : 168 }
    private var idleCoverSize: CGFloat { isPadIdiom ? 168 : 134 }
    private var coverCorner: CGFloat { isPadIdiom ? 32 : 26 }

    private var sortedItems: [ShelfItem] {
        Shelf.sort(items.filter { !$0.isCompanion }, by: sortMode)
    }

    private var current: ShelfItem? {
        let list = sortedItems
        guard !list.isEmpty else { return nil }
        return list.first { $0.id == focused } ?? list[0]
    }

    var body: some View {
        let _ = shelf.prefsVersion
        let _ = remoteCovers.revision
        let list = sortedItems
        let cur = current
        let palette = cur.map { CoverPalette.forItem(name: $0.name, iconData: $0.icon) } ?? CoverPalette.defaultFallback

        ZStack {
            ambientBackdrop(current: cur, palette: palette)

            VStack(spacing: 0) {
                topStatusBar(palette: palette)
                    .padding(.horizontal, sidePad)
                    .padding(.top, isPadIdiom ? 14 : 8)

                Spacer(minLength: 10)

                if let cur {
                    selectedHeader(item: cur, palette: palette)
                        .padding(.horizontal, sidePad)
                        .padding(.bottom, isPadIdiom ? 14 : 8)

                    coverCarousel(list: list, current: cur)

                    primaryActionPill(item: cur, palette: palette)
                        .padding(.top, isPadIdiom ? 18 : 12)
                } else {
                    emptyState
                }

                Spacer(minLength: 10)

                bottomDock(current: cur, palette: palette)
                    .padding(.horizontal, sidePad)
                    .padding(.bottom, isPadIdiom ? 18 : 10)
            }
            .overlay(alignment: .top) {
                if let notice = shelf.notice {
                    Text(notice)
                        .font(Theme.body(12, .medium))
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Theme.surface.opacity(0.92)))
                        .overlay(Capsule().strokeBorder(Theme.line))
                        .padding(.top, isPadIdiom ? 52 : 40)
                        .padding(.horizontal, sidePad)
                        .onTapGesture { shelf.notice = nil }
                }
            }
        }
        .onAppear {
            if focused == nil { focused = sortedItems.first?.id }
            games.prepare()
            library.refresh()
            remoteCovers.scanLocalImports(library.imports)
            configureGamepad()
            if IPAExport.interruptedAtLaunch { IPAExport.interruptedAtLaunch = false; shelf.notice = IPAExport.interruptedText }
        }
        .task {
            // A launch straight into landscape shows this library, not LibraryView: judge the previous run here.
            if let v = await LaunchRecovery.run(library: library, chain: chain, queue: queue, shelf: shelf),
               ResumeBuild.shared.note == nil, shelf.notice == nil {
                shelf.notice = v.notice
            }
        }
        .onDisappear {
            gamepad.stop()
        }
        .onChange(of: shelf.playing?.id) { _, playing in
            if playing != nil {
                gamepad.mode = .disabled
                gamepad.stop()
            } else {
                configureGamepad()
            }
        }
        .onChange(of: shelf.sheet?.id) { _, _ in
            updateGamepadHandlers()
        }
        .onChange(of: items) { _, _ in
            updateGamepadHandlers()
        }
        .onChange(of: tab) { _, _ in
            updateGamepadHandlers()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { games.scan(); library.refresh() }
        }
        .onChange(of: games.files) { _, _ in library.refresh() }
        .onChange(of: library.imports) { _, imports in remoteCovers.scanLocalImports(imports) }
        .onChange(of: sortedItems.map(\.id)) { _, ids in
            if focused == nil || !ids.contains(focused!) { focused = ids.first }
        }
    }

    // MARK: - Backdrop

    @ViewBuilder
    private func ambientBackdrop(current cur: ShelfItem?, palette: CoverPalette) -> some View {
        if let cur {
            CoverView(name: cur.name, icon: cur.icon, cloud: false, radius: 0, initialsSize: 96)
                .blur(radius: 52)
                .opacity(0.28)
                .overlay(
                    LinearGradient(
                        colors: [palette.glow.opacity(0.75), Theme.ground.opacity(0.90), Theme.ground],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.35), value: cur.id)
        } else {
            Theme.ground.ignoresSafeArea()
        }
    }

    // MARK: - Top Minimal Status Strip

    private func topStatusBar(palette: CoverPalette) -> some View {
        HStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 30)) { ctx in
                Text(verbatim: ctx.date.formatted(date: .omitted, time: .shortened))
                    .font(Theme.display(isPadIdiom ? 15 : 13, .semibold))
                    .foregroundStyle(Theme.text.opacity(0.88))
                    .monospacedDigit()
            }

            Spacer()

            if gamepad.connected {
                HStack(spacing: 5) {
                    Circle().fill(Theme.ok).frame(width: 6, height: 6)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: isPadIdiom ? 14 : 12, weight: .semibold))
                    if isPadIdiom {
                        Text("Manette")
                            .font(Theme.body(12, .semibold))
                    }
                }
                .foregroundStyle(Theme.text.opacity(0.88))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Theme.surface.opacity(0.65)))
                .overlay(Capsule().strokeBorder(palette.primary.opacity(0.28), lineWidth: 1))
            }
        }
    }

    // MARK: - Focused Game Title & Carousel

    private func selectedHeader(item: ShelfItem, palette: CoverPalette) -> some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                if UIPrefs.isFavorite(item.favoriteKey) {
                    Image(systemName: "star.fill")
                        .font(.system(size: isPadIdiom ? 15 : 12, weight: .bold))
                        .foregroundStyle(Theme.warn)
                }
                Text(verbatim: item.name)
                    .font(Theme.display(isPadIdiom ? 24 : 18, .bold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor(for: item))
                    .frame(width: 7, height: 7)
                Text(verbatim: statusText(for: item))
                    .font(Theme.body(isPadIdiom ? 13 : 11, .medium))
                    .foregroundStyle(Theme.muted)
                if let version = item.version, !version.isEmpty {
                    Text(verbatim: "· \(version)")
                        .font(Theme.body(isPadIdiom ? 13 : 11))
                        .foregroundStyle(Theme.dim)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.18), value: item.id)
    }

    private func coverCarousel(list: [ShelfItem], current cur: ShelfItem) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: isPadIdiom ? 18 : 14) {
                    ForEach(list) { item in
                        let sel = item.id == cur.id
                        let itemPal = CoverPalette.forItem(name: item.name, iconData: item.icon)
                        let size = sel ? selectedCoverSize : idleCoverSize
                        CoverCard(item: item)
                            .frame(width: size, height: size)
                            .clipShape(RoundedRectangle(cornerRadius: coverCorner, style: .continuous))
                            .id(item.id)
                            .overlay(
                                RoundedRectangle(cornerRadius: coverCorner, style: .continuous)
                                    .strokeBorder(sel ? itemPal.primary : Theme.line.opacity(0.45), lineWidth: sel ? 3.5 : 1)
                            )
                            .overlay(alignment: .bottomLeading) {
                                if UIPrefs.isFavorite(item.favoriteKey) {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Theme.warn)
                                        .padding(7)
                                        .background(Circle().fill(Color.black.opacity(0.65)))
                                        .padding(8)
                                }
                            }
                            .shadow(color: sel ? itemPal.glow : .clear, radius: sel ? 22 : 0, y: 10)
                            .scaleEffect(sel ? 1.0 : 0.94)
                            .animation(.snappy(duration: 0.22), value: cur.id)
                            .onTapGesture {
                                if sel {
                                    triggerPrimary(for: item)
                                } else {
                                    withAnimation(.snappy(duration: 0.22)) {
                                        focused = item.id
                                        proxy.scrollTo(item.id, anchor: .center)
                                    }
                                }
                            }
                            .contextMenu { ItemMenu(item: item) }
                    }
                }
                .padding(.horizontal, sidePad + (isPadIdiom ? 24 : 12))
                .padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity)
            .onChange(of: focused) { _, id in
                guard let id else { return }
                withAnimation(.snappy(duration: 0.20)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    @ViewBuilder
    private func primaryActionPill(item: ShelfItem, palette: CoverPalette) -> some View {
        VStack(spacing: 6) {
            primaryCTA(item: item, palette: palette)
                .frame(minWidth: isPadIdiom ? 184 : 152, maxWidth: isPadIdiom ? 220 : 184)
            if let blocked = buildBlockedReason(item) {
                Text(verbatim: blocked)
                    .font(Theme.body(11))
                    .foregroundStyle(Theme.warn)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, sidePad)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: isPadIdiom ? 44 : 34, weight: .light))
                .foregroundStyle(Theme.dim)
            Text("Aucun jeu dans la bibliothèque")
                .font(Theme.display(isPadIdiom ? 18 : 16, .semibold))
                .foregroundStyle(Theme.muted)
            CapsuleButton(title: "Ajouter un jeu", symbol: "plus", height: 42, font: 14, expand: false) {
                tab = .build
            }
        }
    }

    // MARK: - Bottom Switch-Style Circular Dock & Hints

    private func bottomDock(current cur: ShelfItem?, palette: CoverPalette) -> some View {
        HStack(spacing: 14) {
            // Left: subtle spacer or layout switch on iPad so the circular dock stays visually balanced.
            if isPadIdiom {
                dockCircle(symbol: "sidebar.left", label: "Bibliothèque", active: false, badge: false) {
                    withAnimation(.snappy(duration: 0.2)) { UIPrefs.consoleHome = false }
                }
            } else {
                Spacer(minLength: 0).frame(width: 44)
            }

            Spacer(minLength: 8)

            HStack(spacing: isPadIdiom ? 18 : 14) {
                dockCircle(
                    symbol: "hammer.fill",
                    label: "Build",
                    active: tab == .build,
                    badge: chain.running || queue.queuedCount > 0
                ) {
                    withAnimation(.snappy(duration: 0.18)) { tab = .build }
                }

                if let cur {
                    dockCircle(
                        symbol: "slider.horizontal.3",
                        label: "Réglages de ce jeu",
                        active: false,
                        badge: false
                    ) {
                        shelf.sheet = cur
                    }
                }

                dockCircle(
                    symbol: "gearshape.fill",
                    label: "Réglages",
                    active: tab == .settings,
                    badge: false
                ) {
                    withAnimation(.snappy(duration: 0.18)) { tab = .settings }
                }
            }

            Spacer(minLength: 8)

            // Right: compact gamepad hints (kept minimal, reusing existing localized keys).
            HStack(spacing: isPadIdiom ? 12 : 8) {
                if let cur {
                    glyphHint(button: "A", label: primaryHintKey(for: cur))
                    glyphHint(button: "X", label: "Détails")
                }
                if isPadIdiom {
                    glyphHint(button: "L/R", label: "Réglages")
                }
            }
        }
    }

    private func dockCircle(
        symbol: String,
        label: LocalizedStringKey,
        active: Bool,
        badge: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let size: CGFloat = isPadIdiom ? 48 : 42
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: isPadIdiom ? 18 : 16, weight: .semibold))
                .foregroundStyle(active ? Theme.onAccent : Theme.text.opacity(0.9))
                .frame(width: size, height: size)
                .background(Circle().fill(active ? Theme.accent : Theme.surface.opacity(0.80)))
                .overlay(Circle().strokeBorder(Theme.line.opacity(0.75), lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    if badge {
                        Circle()
                            .fill(Theme.warn)
                            .frame(width: 9, height: 9)
                            .offset(x: -2, y: 2)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func glyphHint(button: String, label: LocalizedStringKey) -> some View {
        HStack(spacing: 4) {
            Text(verbatim: button)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.ground)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.text.opacity(0.88)))
            Text(label)
                .font(Theme.body(11, .medium))
                .foregroundStyle(Theme.text.opacity(0.76))
                .lineLimit(1)
        }
    }

    // MARK: - Status & Primary Action

    private func statusColor(for item: ShelfItem) -> Color {
        switch item.state {
        case .built: Theme.ok
        case .building: Theme.accent
        case .paused: Theme.warn
        case .downloading: Theme.accent
        case .notBuilt, .cloudOnly: Theme.dim
        }
    }

    private func statusText(for item: ShelfItem) -> String {
        if item.state == .building {
            return "Build \(Int(item.progress * 100)) %"
        }
        return item.state.word
    }

    private func primaryHintKey(for item: ShelfItem) -> LocalizedStringKey {
        switch item.state {
        case .built: "Jouer"
        case .notBuilt: chain.running ? "File" : "Build"
        case .paused: "Reprendre"
        case .building: "Build"
        case .cloudOnly: "Télécharger"
        case .downloading: "Annuler"
        }
    }

    private func buildBlockedReason(_ item: ShelfItem) -> String? {
        guard item.state == .notBuilt else { return nil }
        return EngineRebuildBannerLogic.buildBlockedReason(hasSource: true, keysNeeded: item.needsProdKeys, keysPresent: library.keysPresent,
                                                           deviceBlockReason: DeviceCompat.blockReason)
    }

    @ViewBuilder
    private func primaryCTA(item: ShelfItem, palette: CoverPalette) -> some View {
        switch item.state {
        case .built:
            let canPlay = !chain.running && DeviceCompat.canRun
            Button { shelf.play(item) } label: {
                Label("Jouer", systemImage: "play.fill")
                    .font(Theme.display(15, .bold))
                    .foregroundStyle(canPlay ? palette.onPrimary : Theme.dim)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(canPlay ? palette.primary : Theme.raised))
            }
            .buttonStyle(.plain)
            .disabled(!canPlay)
        case .notBuilt:
            let ok = (library.keysPresent || !item.needsProdKeys) && DeviceCompat.canRun
            Button { shelf.build(item, library: library, chain: chain, queue: queue) } label: {
                Label(chain.running ? "File" : "Build", systemImage: "hammer.fill")
                    .font(Theme.display(15, .bold))
                    .foregroundStyle(ok ? palette.onPrimary : Theme.dim)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(ok ? palette.primary : Theme.raised))
            }
            .buttonStyle(.plain)
            .disabled(!ok)
        case .paused:
            let canResume = !chain.running && DeviceCompat.canRun
            Button { shelf.resume(item, library: library, chain: chain, queue: queue) } label: {
                Label("Reprendre", systemImage: "play.fill")
                    .font(Theme.display(15, .bold))
                    .foregroundStyle(canResume ? Theme.onAccent : Theme.dim)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(canResume ? Theme.warn : Theme.raised))
            }
            .buttonStyle(.plain)
            .disabled(!canResume)
        case .building:
            Button { shelf.requestedBuildTab = "builds"; tab = .build } label: {
                Text("Build \(Int(item.progress * 100)) %")
                    .font(Theme.body(14, .semibold))
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(Theme.raised))
            }
            .buttonStyle(.plain)
        case .cloudOnly:
            let paused = item.remote.map(sources.isPaused) ?? false
            Button { if let r = item.remote { sources.download(r) } } label: {
                Label(paused ? "Reprendre" : "Télécharger", systemImage: paused ? "play.fill" : "icloud.and.arrow.down")
                    .font(Theme.display(14, .bold))
                    .foregroundStyle(palette.onPrimary)
                    .frame(maxWidth: .infinity).frame(height: 44)
                    .background(Capsule().fill(palette.primary))
            }
            .buttonStyle(.plain)
        case .downloading:
            let canCancel = sources.downloads[item.remote?.id ?? ""]?.cancellable ?? false
            let canPause = item.remote.map(sources.canPause) ?? false
            let isPausing = item.remote.map(sources.isPausing) ?? false
            HStack(spacing: 8) {
                if canPause || isPausing {
                    Button { if let r = item.remote { sources.pause(r) } } label: {
                        Label(isPausing ? "Pause…" : "Pause", systemImage: "pause.fill")
                            .font(Theme.display(13, .bold))
                            .foregroundStyle(Theme.text)
                            .frame(maxWidth: .infinity).frame(height: 40)
                            .background(Capsule().fill(Theme.raised))
                    }
                    .buttonStyle(.plain)
                    .disabled(!canPause || isPausing)
                }
                Button { if let r = item.remote { sources.cancel(r) } } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.error)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Theme.raised))
                }
                .buttonStyle(.plain)
                .disabled(!canCancel)
            }
        }
    }

    private func triggerPrimary(for cur: ShelfItem) {
        switch cur.state {
        case .built where !chain.running && DeviceCompat.canRun:
            shelf.play(cur)
        case .notBuilt where (library.keysPresent || !cur.needsProdKeys) && DeviceCompat.canRun:
            shelf.build(cur, library: library, chain: chain, queue: queue)
        case .paused where !chain.running && DeviceCompat.canRun:
            shelf.resume(cur, library: library, chain: chain, queue: queue)
        case .building:
            shelf.requestedBuildTab = "builds"
            tab = .build
        case .cloudOnly:
            if let r = cur.remote { sources.download(r) }
        case .notBuilt:
            shelf.notice = buildBlockedReason(cur)
        case .built, .paused:
            if let why = DeviceCompat.blockReason { shelf.notice = why }
        default:
            break
        }
    }

    // MARK: - Gamepad Wiring

    private func cycleTab(_ delta: Int) {
        let all = RootView.Tab.allCases
        guard let i = all.firstIndex(of: tab) else { return }
        let next = (i + delta + all.count) % all.count
        withAnimation(.snappy(duration: 0.18)) { tab = all[next] }
    }

    private func configureGamepad() {
        updateGamepadHandlers()
        gamepad.start()
    }

    private func updateGamepadHandlers() {
        if shelf.playing != nil {
            gamepad.mode = .disabled
        } else if shelf.sheet != nil {
            gamepad.mode = .sheetOpen
        } else if tab == .library {
            gamepad.mode = .home
        } else {
            gamepad.mode = .subTab
        }

        gamepad.onMove = { delta in
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil else { return }
            let list = sortedItems
            guard !list.isEmpty else { return }
            let idx = list.firstIndex { $0.id == focused } ?? 0
            let next = (idx + delta + list.count) % list.count
            focused = list[next].id
            UISelectionFeedbackGenerator().selectionChanged()
        }
        gamepad.onTabDelta = { delta in
            guard AppActions.keysAreFree, shelf.preparing == nil else { return }
            cycleTab(delta)
            UISelectionFeedbackGenerator().selectionChanged()
        }
        gamepad.onPrimary = {
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil, let cur = current else { return }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            triggerPrimary(for: cur)
        }
        gamepad.onDetails = {
            if shelf.sheet != nil {
                shelf.sheet = nil
                return
            }
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil, let cur = current else { return }
            shelf.sheet = cur
            UISelectionFeedbackGenerator().selectionChanged()
        }
        gamepad.onBack = {
            if shelf.sheet != nil {
                shelf.sheet = nil
                UISelectionFeedbackGenerator().selectionChanged()
            } else if tab != .library {
                withAnimation(.snappy(duration: 0.18)) { tab = .library }
                UISelectionFeedbackGenerator().selectionChanged()
            }
        }
    }
}

@MainActor
private final class ConsoleGamepadController: ObservableObject {
    enum Mode {
        case disabled
        case home
        case subTab
        case sheetOpen
    }

    @Published private(set) var connected = false
    var mode: Mode = .home
    var onMove: ((Int) -> Void)?
    var onTabDelta: ((Int) -> Void)?
    var onPrimary: (() -> Void)?
    var onDetails: (() -> Void)?
    var onBack: (() -> Void)?

    private var connectObs: NSObjectProtocol?
    private var disconnectObs: NSObjectProtocol?
    private var lastStickMove = Date.distantPast
    private var stickCentered = true
    private var attached: [GCController] = []

    func start() {
        stop()
        attachAll()
        connectObs = NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.attachAll() }
        }
        disconnectObs = NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.attachAll() }
        }
    }

    func stop() {
        if let connectObs { NotificationCenter.default.removeObserver(connectObs) }
        if let disconnectObs { NotificationCenter.default.removeObserver(disconnectObs) }
        connectObs = nil
        disconnectObs = nil
        clearHandlers(on: attached)
        attached.removeAll()
    }

    private func clearHandlers(on controllers: [GCController]) {
        for c in controllers {
            guard let pad = c.extendedGamepad else { continue }
            pad.dpad.left.pressedChangedHandler = nil
            pad.dpad.right.pressedChangedHandler = nil
            pad.leftThumbstick.xAxis.valueChangedHandler = nil
            pad.leftShoulder.pressedChangedHandler = nil
            pad.rightShoulder.pressedChangedHandler = nil
            pad.buttonA.pressedChangedHandler = nil
            pad.buttonB.pressedChangedHandler = nil
            pad.buttonX.pressedChangedHandler = nil
            pad.buttonY.pressedChangedHandler = nil
            pad.buttonMenu.pressedChangedHandler = nil
        }
    }

    private func attachAll() {
        clearHandlers(on: attached)
        let controllers = GCController.controllers().filter { $0.extendedGamepad != nil }
        attached = controllers
        connected = !controllers.isEmpty

        for c in controllers {
            c.handlerQueue = .main
            guard let pad = c.extendedGamepad else { continue }
            pad.dpad.left.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home else { return }
                self.onMove?(-1)
            }
            pad.dpad.right.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home else { return }
                self.onMove?(1)
            }
            pad.leftThumbstick.xAxis.valueChangedHandler = { [weak self] _, value in
                guard let self else { return }
                if abs(value) < 0.25 {
                    self.stickCentered = true
                    return
                }
                guard self.mode == .home, abs(value) > 0.55 else { return }
                let now = Date()
                if self.stickCentered || now.timeIntervalSince(self.lastStickMove) >= 0.22 {
                    self.stickCentered = false
                    self.lastStickMove = now
                    self.onMove?(value > 0 ? 1 : -1)
                }
            }
            pad.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home || self.mode == .subTab else { return }
                self.onTabDelta?(-1)
            }
            pad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home || self.mode == .subTab else { return }
                self.onTabDelta?(1)
            }
            pad.buttonA.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home else { return }
                self.onPrimary?()
            }
            pad.buttonB.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .sheetOpen || self.mode == .subTab else { return }
                self.onBack?()
            }
            pad.buttonX.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home else { return }
                self.onDetails?()
            }
            pad.buttonY.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home else { return }
                self.onDetails?()
            }
            pad.buttonMenu.pressedChangedHandler = { [weak self] _, _, pressed in
                guard pressed, let self, self.mode == .home || self.mode == .sheetOpen else { return }
                self.onDetails?()
            }
        }
    }
}
