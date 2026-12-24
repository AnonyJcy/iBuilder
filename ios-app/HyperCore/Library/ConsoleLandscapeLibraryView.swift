import SwiftUI
import UIKit

/// S2Arm-inspired 3D Cover Flow landscape home screen (default on iPad and iPhone in landscape).
///
/// Design (exact spatial & animation formulas ported from S2Arm `CoverFlowView.swift`):
/// - Edge-to-edge blurred ambient backdrop generated from a cached 48 px thumbnail with radial vignette.
/// - Unified 3D rigid-body deck train (`ConsoleCoverFlowDeck`): perspective `0.45`, tilt `±1.5 × 30°`,
///   scale `1 − |near| × 0.22`, pull-in/retreat offsets, brightness attenuation, zIndex ordering,
///   rubber-band drag (`×0.35`), 120 ms tail velocity sampling, analytical friction decay (`λ = 2.6`),
///   and 120Hz ProMotion `CADisplayLink`.
/// - Clean top bar (`YOUR GAMES` + `i / N`, Quick Menu/Sort, Build, Controllers count chip, Settings gear,
///   classic sidebar toggle on iPad).
/// - Fixed-height reserved title & state/action block underneath the center cover so switching games
///   never shifts the deck vertically.
/// - Dynamic gamepad/keyboard button hints at the bottom (auto-switches Xbox / PlayStation / Switch / Keyboard,
///   hides silently during touch mode without shifting layout).
/// - Native focus navigation driven by the app-wide `ConsoleFocusCoordinator` (zero stick-as-mouse).
struct ConsoleLandscapeLibraryView: View {
    let items: [ShelfItem]
    @Binding var tab: RootView.Tab
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var chain: ChainRunner
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var queue: BuildQueue
    @EnvironmentObject private var shelf: Shelf
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator
    @ObservedObject private var games = GamesFolder.shared
    @ObservedObject private var remoteCovers = RemoteCovers.shared
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("libraryFocusID") private var persistedFocusID = ""
    @State private var selectedID: String?
    @State private var activeFilter: LibraryView.LibraryFilter = .all
    @Namespace private var filterGlassNS

    private var sortMode: LibrarySort {
        LibrarySort(rawValue: UIPrefs.librarySort) ?? .recent
    }

    private var isPadIdiom: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private var filteredItems: [ShelfItem] {
        let base = items.filter { !$0.isCompanion }
        let filtered = base.filter { item in
            switch activeFilter {
            case .all: return true
            case .ready: return item.state == .built
            case .switch2: return item.kind == "NUP" || (item.titleId?.uppercased().hasPrefix("04") ?? false)
            case .unbuilt: return item.state == .notBuilt || item.state == .paused
            }
        }
        return Shelf.sort(filtered, by: sortMode)
    }

    private var current: ShelfItem? {
        let list = filteredItems
        guard !list.isEmpty else { return nil }
        return list.first { $0.id == selectedID } ?? list[0]
    }

    private var currentIndex: Int {
        let list = filteredItems
        guard let cur = current else { return 0 }
        return (list.firstIndex { $0.id == cur.id } ?? 0) + 1
    }

    var body: some View {
        let _ = shelf.prefsVersion
        let _ = remoteCovers.revision
        let list = filteredItems
        let cur = current

        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let width = geo.size.width
            let height = geo.size.height
            let short = height < 520
            let barTop: CGFloat = short ? 10 : 16
            let barHeight: CGFloat = 44
            let middle = (height + insets.top + insets.bottom) / 2 - insets.top
            let gap: CGFloat = short ? 10 : 22
            let infoH = Self.infoHeight(short: short)
            let below: CGFloat = short ? 8 : 54
            let byBottom = 2 * (height - middle - gap - infoH - below)
            let byTop = 2 * (middle - barTop - barHeight - (short ? 8 : 16))
            let cardHeight = max(96, min(byBottom, byTop, width * 0.54 * 9 / 16) / 1.06)
            let cover = cardHeight * 16 / 9

            ZStack(alignment: .top) {
                ConsoleCoverFlowBackdrop(item: cur)

                if let cur, !list.isEmpty {
                    VStack(spacing: 0) {
                        ConsoleCoverFlowDeck(
                            items: list,
                            selectedID: $selectedID,
                            cover: cover,
                            width: width,
                            onPrimary: { triggerPrimary(for: $0) },
                            onContextMenuOpen: { shelf.sheet = $0 },
                            onRequestStep: nil
                        )
                        .frame(height: cardHeight * 1.06)

                        infoBlock(item: cur, short: short, width: width)
                            .padding(.top, gap)
                            .padding(.horizontal, 24)
                    }
                    .padding(.top, max(barTop + barHeight + 6, middle - cardHeight * 1.06 / 2))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    emptyState
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                VStack(spacing: 8) {
                    topBar(short: short, total: list.count, position: currentIndex, current: cur)
                        .padding(.horizontal, isPadIdiom ? 28 : 20)
                        .padding(.top, barTop)

                    ResumeBanner()
                        .padding(.horizontal, isPadIdiom ? 28 : 20)

                    if let notice = shelf.notice {
                        Text(notice)
                            .font(Theme.body(12, .medium))
                            .foregroundStyle(Theme.text)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .glassEffect(.regular.interactive(), in: Capsule())
                            .padding(.horizontal, 24)
                            .onTapGesture { shelf.notice = nil }
                            .transition(.opacity.combined(with: .scale(scale: 0.94)))
                    }
                }

                if !short {
                    hintBar(current: cur)
                        .opacity(coordinator.showsHints ? 1 : 0)
                        .padding(.bottom, 18)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .animation(.easeInOut(duration: 0.18), value: coordinator.showsHints)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selectedID)
        .onAppear {
            restoreSelection()
            games.prepare()
            library.refresh()
            remoteCovers.scanLocalImports(library.imports)
            wireCoordinatorHooks()
            if IPAExport.interruptedAtLaunch {
                IPAExport.interruptedAtLaunch = false
                shelf.notice = IPAExport.interruptedText
            }
        }
        .task {
            if let v = await LaunchRecovery.run(library: library, chain: chain, queue: queue, shelf: shelf),
               ResumeBuild.shared.note == nil, shelf.notice == nil {
                shelf.notice = v.notice
            }
        }
        .onChange(of: selectedID) { _, id in
            if let id, !id.isEmpty {
                persistedFocusID = id
            }
            wireCoordinatorHooks()
        }
        .onChange(of: tab) { _, newTab in
            if newTab == .library {
                wireCoordinatorHooks()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { games.scan(); library.refresh() }
        }
        .onChange(of: games.files) { _, _ in library.refresh() }
        .onChange(of: library.imports) { _, imports in remoteCovers.scanLocalImports(imports) }
        .onChange(of: filteredItems.map(\.id)) { _, ids in
            if selectedID == nil || !ids.contains(selectedID!) {
                selectedID = ids.first
            }
        }
    }

    static func infoHeight(short: Bool) -> CGFloat {
        let titleSize: CGFloat = short ? 19 : 28
        return titleSize * 1.28 * 2 + 8 + 46
    }

    // MARK: - Top Bar (S2Arm CoverFlowView layout)

    private func topBar(short: Bool, total: Int, position: Int, current cur: ShelfItem?) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: ConsoleStrings.yourGames.uppercased())
                    .font(Theme.display(short ? 11 : 12, .bold))
                    .tracking(1.6)
                    .foregroundStyle(ConsolePalette.cream.opacity(0.80))
                if total > 0 {
                    Text(verbatim: ConsoleStrings.positionOf(position, total))
                        .font(Theme.body(12, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.50))
                }
            }
            .fixedSize()

            if !short {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text(verbatim: ctx.date.formatted(date: .omitted, time: .shortened))
                        .font(Theme.body(12, .medium))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.42))
                }
                .padding(.leading, 4)
            }

            Spacer(minLength: 8)

            // Quick filter pills on regular iPad landscape (clean, compact)
            if isPadIdiom && !short && !items.isEmpty {
                filterStrip
            }

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // Quick Menu / Sort
                    Button {
                        coordinator.openQuickMenu()
                    } label: {
                        Image(systemName: "arrow.up.arrow.down")
                            .frame(minWidth: 16)
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .accessibilityLabel(ConsoleStrings.quickMenu)
                    .consoleTarget("lib.quick", layer: .library, radius: 20) {
                        coordinator.openQuickMenu()
                    }

                    // Build tab chip with active progress dot
                    Button {
                        withAnimation(.snappy(duration: 0.18)) { tab = .build }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "hammer.fill")
                            if chain.running || queue.queuedCount > 0 {
                                Circle().fill(ConsolePalette.attention).frame(width: 6, height: 6)
                            }
                        }
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .accessibilityLabel(ConsoleStrings.build)
                    .consoleTarget("lib.build", layer: .library, radius: 20) {
                        withAnimation(.snappy(duration: 0.18)) { tab = .build }
                    }

                    // Game settings for focused game
                    if let cur {
                        Button {
                            shelf.sheet = cur
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                                .frame(minWidth: 16)
                        }
                        .buttonStyle(ConsoleChipButtonStyle())
                        .accessibilityLabel(ConsoleStrings.gameOptions)
                        .consoleTarget("lib.settings", layer: .library, radius: 20) {
                            shelf.sheet = cur
                        }
                    }

                    // Controllers chip (exact S2Arm icon + count pill)
                    Button {
                        coordinator.openControllers()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: coordinator.controllers.isEmpty ? "gamecontroller" : "gamecontroller.fill")
                            Text(verbatim: "\(coordinator.controllers.count)")
                                .monospacedDigit()
                        }
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .accessibilityLabel("\(ConsoleStrings.controllers), \(coordinator.controllers.count)")
                    .consoleTarget("lib.controllers", layer: .library, radius: 20) {
                        coordinator.openControllers()
                    }

                    // Classic sidebar toggle (iPad only)
                    if isPadIdiom {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) { UIPrefs.consoleHome = false }
                        } label: {
                            Image(systemName: "sidebar.left")
                                .frame(minWidth: 16)
                        }
                        .buttonStyle(ConsoleChipButtonStyle())
                        .accessibilityLabel(ConsoleStrings.classicLayout)
                        .consoleTarget("lib.layout", layer: .library, radius: 20) {
                            withAnimation(.snappy(duration: 0.22)) { UIPrefs.consoleHome = false }
                        }
                    }

                    // App Settings gear
                    Button {
                        withAnimation(.snappy(duration: 0.18)) { tab = .settings }
                    } label: {
                        Image(systemName: "gearshape")
                            .frame(minWidth: 16)
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .accessibilityLabel(ConsoleStrings.settings)
                    .consoleTarget("lib.sysSettings", layer: .library, radius: 20) {
                        withAnimation(.snappy(duration: 0.18)) { tab = .settings }
                    }
                }
            }
        }
        .frame(height: 44)
    }

    private var filterStrip: some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                ForEach(LibraryView.LibraryFilter.allCases) { f in
                    let on = activeFilter == f
                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) { activeFilter = f }
                    } label: {
                        Text(verbatim: filterLabel(f))
                            .font(Theme.body(11.5, .semibold))
                            .padding(.horizontal, 11)
                            .frame(minHeight: 32)
                            .foregroundStyle(on ? Color.black : Color.white.opacity(0.84))
                            .background {
                                if on {
                                    Capsule()
                                        .fill(.clear)
                                        .glassEffect(.regular.tint(ConsolePalette.cream).interactive(), in: Capsule())
                                        .glassEffectID("activeFilter", in: filterGlassNS)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .consoleTarget("lib.flt.\(f.rawValue)", layer: .library, radius: 16) {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.78)) { activeFilter = f }
                    }
                }
            }
            .padding(3)
            .glassEffect(.regular, in: Capsule())
        }
    }

    private func filterLabel(_ f: LibraryView.LibraryFilter) -> String {
        switch f {
        case .all: return ConsoleStrings.filterAll
        case .ready: return ConsoleStrings.filterReady
        case .switch2: return ConsoleStrings.filterSwitch2
        case .unbuilt: return ConsoleStrings.filterUnbuilt
        }
    }

    // MARK: - Reserved Info Block Under Center Card (no vertical jitter)

    private func infoBlock(item: ShelfItem, short: Bool, width: CGFloat) -> some View {
        let titleSize: CGFloat = short ? 19 : 28
        return VStack(spacing: short ? 6 : 10) {
            ZStack(alignment: .top) {
                Text(verbatim: "M\nM")
                    .font(Theme.display(titleSize, .bold))
                    .lineLimit(2)
                    .hidden()
                    .accessibilityHidden(true)

                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        if UIPrefs.isFavorite(item.favoriteKey) {
                            Image(systemName: "star.fill")
                                .font(.system(size: short ? 12 : 15, weight: .bold))
                                .foregroundStyle(Theme.warn)
                        }
                        Text(verbatim: item.name)
                            .font(Theme.display(titleSize, .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.4), radius: 10)
                            .accessibilityAddTraits(.isHeader)
                    }

                    HStack(spacing: 6) {
                        ConsoleStateDot(state: item.state, stale: item.staleReason != nil, size: 7)
                        Text(verbatim: statusText(for: item))
                            .font(Theme.body(short ? 11.5 : 12.5, .semibold))
                            .foregroundStyle(statusColor(for: item))
                        if let version = item.version, !version.isEmpty {
                            Text(verbatim: "· \(version)")
                                .font(Theme.body(short ? 11.5 : 12.5))
                                .foregroundStyle(Color.white.opacity(0.52))
                        }
                        if item.size > 0 {
                            Text(verbatim: "· \(byteText(item.size))")
                                .font(Theme.body(short ? 11.5 : 12.5))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }
                    }
                    .lineLimit(1)
                }
            }

            primaryCTA(item: item)
                .frame(minWidth: short ? 160 : 196, maxWidth: short ? 210 : 250)

            if let blocked = buildBlockedReason(item) {
                Text(verbatim: blocked)
                    .font(Theme.body(11))
                    .foregroundStyle(ConsolePalette.attention)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: min(620, width - 48))
        .animation(.easeOut(duration: 0.18), value: item.id)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: isPadIdiom ? 48 : 36, weight: .light))
                .foregroundStyle(Color.white.opacity(0.35))
            Text(verbatim: ConsoleStrings.emptyTitle)
                .font(Theme.display(isPadIdiom ? 20 : 17, .semibold))
                .foregroundStyle(Color.white.opacity(0.75))
            Button {
                tab = .build
            } label: {
                Label(ConsoleStrings.addGame, systemImage: "plus")
            }
            .buttonStyle(ConsolePrimaryPillStyle())
            .consoleTarget("lib.emptyAdd", layer: .library, radius: 24) {
                tab = .build
            }
        }
    }

    // MARK: - Dynamic Hint Row

    private func hintBar(current cur: ShelfItem?) -> some View {
        HStack(spacing: 22) {
            if let cur {
                ConsoleGlyphHint(role: .activate, label: primaryHintLabel(for: cur))
                ConsoleGlyphHint(role: .settings, label: ConsoleStrings.gameOptions)
            }
            ConsoleGlyphHint(role: .controllers, label: ConsoleStrings.controllers)
            ConsoleGlyphHint(role: .tabs, label: ConsoleStrings.tabs)
            ConsoleGlyphHint(role: .menu, label: ConsoleStrings.quickMenu)
        }
        .frame(minHeight: 24)
        .accessibilityHidden(true)
    }

    // MARK: - Status & Primary Action

    private func statusColor(for item: ShelfItem) -> Color {
        if item.staleReason != nil { return ConsolePalette.attention }
        switch item.state {
        case .built: return ConsolePalette.ready
        case .building, .paused, .downloading: return ConsolePalette.attention
        case .notBuilt, .cloudOnly: return Color.white.opacity(0.65)
        }
    }

    private func statusText(for item: ShelfItem) -> String {
        if item.state == .building {
            return "\(ConsoleStrings.building) \(Int(item.progress * 100))%"
        }
        if item.state == .downloading {
            return "\(ConsoleStrings.downloading) \(Int(item.progress * 100))%"
        }
        if item.staleReason != nil {
            return ConsoleStrings.needsRebuild
        }
        switch item.state {
        case .built: return ConsoleStrings.readyToPlay
        case .paused: return ConsoleStrings.paused
        case .notBuilt: return ConsoleStrings.needsBuild
        case .cloudOnly: return ConsoleStrings.cloudOnly
        case .building, .downloading: return item.state.word
        }
    }

    private func primaryHintLabel(for item: ShelfItem) -> String {
        switch item.state {
        case .built: return ConsoleStrings.play
        case .notBuilt: return chain.running ? ConsoleStrings.queueBuild : ConsoleStrings.buildNow
        case .paused: return ConsoleStrings.resume
        case .building: return ConsoleStrings.viewBuild
        case .cloudOnly: return ConsoleStrings.download
        case .downloading: return ConsoleStrings.pause
        }
    }

    private func buildBlockedReason(_ item: ShelfItem) -> String? {
        guard item.state == .notBuilt else { return nil }
        return EngineRebuildBannerLogic.buildBlockedReason(
            hasSource: true,
            keysNeeded: item.needsProdKeys,
            keysPresent: library.keysPresent,
            deviceBlockReason: DeviceCompat.blockReason
        )
    }

    @ViewBuilder
    private func primaryCTA(item: ShelfItem) -> some View {
        switch item.state {
        case .built:
            let canPlay = !chain.running && DeviceCompat.canRun
            Button {
                guard coordinator.allowsDirectPress() else { return }
                triggerPrimary(for: item)
            } label: {
                Label(ConsoleStrings.play, systemImage: "play.fill")
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: canPlay ? ConsolePalette.cream : Color.white.opacity(0.12),
                ink: canPlay ? .black : Color.white.opacity(0.45)
            ))
            .disabled(!canPlay)
            .consoleTarget("lib.primary", layer: .library, radius: 24) {
                triggerPrimary(for: item)
            }

        case .notBuilt:
            let ok = (library.keysPresent || !item.needsProdKeys) && DeviceCompat.canRun
            Button {
                guard coordinator.allowsDirectPress() else { return }
                triggerPrimary(for: item)
            } label: {
                Label(chain.running ? ConsoleStrings.queueBuild : ConsoleStrings.buildNow, systemImage: "hammer.fill")
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: ok ? ConsolePalette.cream : Color.white.opacity(0.12),
                ink: ok ? .black : Color.white.opacity(0.45)
            ))
            .disabled(!ok)
            .consoleTarget("lib.primary", layer: .library, radius: 24) {
                triggerPrimary(for: item)
            }

        case .paused:
            let canResume = !chain.running && DeviceCompat.canRun
            Button {
                guard coordinator.allowsDirectPress() else { return }
                triggerPrimary(for: item)
            } label: {
                Label(ConsoleStrings.resume, systemImage: "play.fill")
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: canResume ? ConsolePalette.attention : Color.white.opacity(0.12),
                ink: canResume ? .black : Color.white.opacity(0.45)
            ))
            .disabled(!canResume)
            .consoleTarget("lib.primary", layer: .library, radius: 24) {
                triggerPrimary(for: item)
            }

        case .building:
            Button {
                guard coordinator.allowsDirectPress() else { return }
                shelf.requestedBuildTab = "builds"
                tab = .build
            } label: {
                Text(verbatim: "\(ConsoleStrings.viewBuild) · \(Int(item.progress * 100))%")
            }
            .buttonStyle(ConsolePrimaryPillStyle(expands: true, tint: Color.white.opacity(0.14), ink: .white))
            .consoleTarget("lib.primary", layer: .library, radius: 24) {
                shelf.requestedBuildTab = "builds"
                tab = .build
            }

        case .cloudOnly:
            let isPaused = item.remote.map(sources.isPaused) ?? false
            Button {
                guard coordinator.allowsDirectPress() else { return }
                if let r = item.remote { sources.download(r) }
            } label: {
                Label(isPaused ? ConsoleStrings.resume : ConsoleStrings.download, systemImage: isPaused ? "play.fill" : "icloud.and.arrow.down")
            }
            .buttonStyle(ConsolePrimaryPillStyle(expands: true))
            .consoleTarget("lib.primary", layer: .library, radius: 24) {
                if let r = item.remote { sources.download(r) }
            }

        case .downloading:
            let canCancel = sources.downloads[item.remote?.id ?? ""]?.cancellable ?? false
            let canPause = item.remote.map(sources.canPause) ?? false
            let isPausing = item.remote.map(sources.isPausing) ?? false
            HStack(spacing: 8) {
                if canPause || isPausing {
                    Button {
                        guard coordinator.allowsDirectPress() else { return }
                        if let r = item.remote { sources.pause(r) }
                    } label: {
                        Label(isPausing ? "…" : ConsoleStrings.pause, systemImage: "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .disabled(!canPause || isPausing)
                    .consoleTarget("lib.primary", layer: .library, radius: 20) {
                        if let r = item.remote, canPause, !isPausing { sources.pause(r) }
                    }
                }
                Button {
                    guard coordinator.allowsDirectPress() else { return }
                    if let r = item.remote { sources.cancel(r) }
                } label: {
                    Image(systemName: "xmark")
                        .foregroundStyle(Theme.error)
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .disabled(!canCancel)
                .consoleTarget("lib.dlCancel", layer: .library, radius: 20) {
                    if let r = item.remote, canCancel { sources.cancel(r) }
                }
            }
        }
    }

    private func triggerPrimary(for cur: ShelfItem) {
        guard AppActions.keysAreFree, shelf.preparing == nil else { return }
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
        case .downloading:
            if let r = cur.remote, sources.canPause(r), !sources.isPausing(r) {
                sources.pause(r)
            }
        case .notBuilt:
            shelf.notice = buildBlockedReason(cur)
        case .built, .paused:
            if let why = DeviceCompat.blockReason { shelf.notice = why }
        }
    }

    // MARK: - Selection & Coordinator Wiring

    private func restoreSelection() {
        let list = filteredItems
        guard !list.isEmpty else { return }
        if !persistedFocusID.isEmpty, list.contains(where: { $0.id == persistedFocusID }) {
            selectedID = persistedFocusID
        } else if selectedID == nil || !list.contains(where: { $0.id == selectedID! }) {
            selectedID = list[0].id
        }
    }

    private func wireCoordinatorHooks() {
        coordinator.onLibraryHorizontal = { delta in
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil else { return false }
            let list = filteredItems
            guard !list.isEmpty else { return false }
            let idx = list.firstIndex { $0.id == selectedID } ?? 0
            let next = min(list.count - 1, max(0, idx + delta))
            if next != idx {
                selectedID = list[next].id
                UISelectionFeedbackGenerator().selectionChanged()
            }
            return true
        }
        coordinator.onGlobalSettings = {
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil, let cur = current else { return }
            shelf.sheet = cur
            UISelectionFeedbackGenerator().selectionChanged()
        }
        coordinator.onGlobalQuickMenu = {
            guard tab == .library, AppActions.keysAreFree, shelf.preparing == nil else { return }
            coordinator.openQuickMenu()
        }
        if coordinator.focusedID == nil {
            coordinator.focusedID = "lib.cover"
        }
    }
}
