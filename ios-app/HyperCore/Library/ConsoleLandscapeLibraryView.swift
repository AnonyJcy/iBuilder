import SwiftUI
import UIKit

/// Refined, console-grade 3D Cover Flow landscape home screen.
///
/// Visual hierarchy:
/// - Edge-to-edge ambient cover backdrop (48 px cached thumbnail + radial vignette).
/// - Minimal 2-end top bar: eyebrow + `i / N` on the left; ONLY 3 Liquid Glass icons on the right
///   (Quick Menu with filter/sort/build/layout, Controllers with live count, Settings).
/// - Full-bleed `1:1` 3D Cover Flow deck (`ConsoleCoverFlowDeck`) with S2Arm momentum physics and 120Hz ProMotion.
/// - Clean, tightly-coupled bottom info area showing ONLY the localized game title, single-line playable
///   status, and proportionally scaled launch button. Version, file size, and Title ID live in `GameSheet`.
/// - Dynamic gamepad/keyboard button hints that fade silently away in touch mode.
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
    @Environment(\.displayScale) private var displayScale
    @AppStorage("libraryFocusID") private var persistedFocusID = ""
    @State private var selectedID: String?

    private var activeFilter: LibraryView.LibraryFilter {
        LibraryView.LibraryFilter(rawValue: coordinator.libraryFilterRaw) ?? .all
    }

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
            let profile = ConsoleDeviceProfile.capture(
                windowSize: geo.size,
                displayScale: displayScale,
                safeAreaInsets: geo.safeAreaInsets
            )
            let metrics = ConsoleCoverFlowLayoutMetrics.compute(for: profile)
            let short = profile.isCompactHeight

            Group {
                if let cur, !list.isEmpty {
                    // Sole foreground layout child: the complete (Cover Flow + Title + Status + CTA) group.
                    // Backdrop and chrome live strictly in .background/.overlay so neither can ever shift its center.
                    VStack(spacing: 0) {
                        ConsoleCoverFlowDeck(
                            items: list,
                            selectedID: $selectedID,
                            cover: metrics.coverSize,
                            width: profile.windowSize.width,
                            strideRatio: metrics.strideRatio,
                            perspective: metrics.perspective,
                            tiltDegrees: metrics.tiltDegrees,
                            nearScaleDrop: metrics.nearScaleDrop,
                            onPrimary: { triggerPrimary(for: $0) },
                            onContextMenuOpen: { shelf.sheet = $0 },
                            onRequestStep: nil
                        )
                        .frame(width: profile.windowSize.width, height: metrics.deckHeight)

                        infoBlock(item: cur, metrics: metrics)
                            .padding(.top, metrics.coverToTitleSpacing)
                            .padding(.horizontal, max(20, metrics.topBarHorizontalPadding))
                    }
                    .padding(.top, metrics.extraTopNudge > 0 ? (metrics.topBarTopPadding + metrics.topBarHeight + 8) : 0)
                    .frame(
                        width: profile.windowSize.width,
                        height: profile.windowSize.height,
                        alignment: metrics.extraTopNudge > 0 ? .top : .center
                    )
                } else {
                    emptyState
                        .frame(width: profile.windowSize.width, height: profile.windowSize.height, alignment: .center)
                }
            }
            .frame(width: profile.windowSize.width, height: profile.windowSize.height, alignment: .center)
            .background {
                ConsoleCoverFlowBackdrop(item: cur)
            }
            .overlay(alignment: .top) {
                VStack(spacing: 8) {
                    topBar(short: short, total: list.count, position: currentIndex, height: metrics.topBarHeight)
                        .padding(.horizontal, metrics.topBarHorizontalPadding)
                        .padding(.top, metrics.topBarTopPadding)

                    ResumeBanner()
                        .padding(.horizontal, metrics.topBarHorizontalPadding)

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
                .frame(maxWidth: .infinity, alignment: .top)
            }
            .overlay(alignment: .bottom) {
                if metrics.showsBottomHintBar {
                    hintBar(current: cur)
                        .opacity(coordinator.showsHints ? 1 : 0)
                        .padding(.bottom, metrics.bottomHintPadding)
                        .animation(.easeInOut(duration: 0.18), value: coordinator.showsHints)
                }
            }
            .onAppear {
                ConsoleLayoutLogger.record(phase: "appear", metrics: metrics, itemCount: list.count)
            }
            .onChange(of: metrics) { _, next in
                ConsoleLayoutLogger.record(phase: "resize", metrics: next, itemCount: list.count)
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

    // MARK: - Minimal Top Toolbar (3 calm Liquid Glass actions only)

    private func topBar(short: Bool, total: Int, position: Int, height: CGFloat = 42) -> some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: ConsoleStrings.yourGames.uppercased())
                    .font(Theme.display(short ? 11 : 12, .bold))
                    .tracking(1.6)
                    .foregroundStyle(ConsolePalette.cream.opacity(0.78))
                if total > 0 {
                    Text(verbatim: ConsoleStrings.positionOf(position, total))
                        .font(Theme.body(12, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.white.opacity(0.46))
                }
            }
            .fixedSize()

            if activeFilter != .all {
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        coordinator.libraryFilterRaw = LibraryView.LibraryFilter.all.rawValue
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: filterLabel(activeFilter))
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                    }
                    .font(Theme.body(11.5, .semibold))
                    .foregroundStyle(ConsolePalette.cream)
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
                .consoleTarget("lib.clearFilter", layer: .library, radius: 13) {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                        coordinator.libraryFilterRaw = LibraryView.LibraryFilter.all.rawValue
                    }
                }
            }

            Spacer(minLength: 12)

            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    // 1. Secondary actions menu (Filter, Sort, Build, Game options, Add, Refresh, Classic layout)
                    Button {
                        coordinator.openQuickMenu()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "line.3.horizontal")
                                .font(.system(size: 14, weight: .semibold))
                            if chain.running || queue.queuedCount > 0 {
                                Circle()
                                    .fill(ConsolePalette.attention)
                                    .frame(width: 6, height: 6)
                            }
                        }
                        .frame(minWidth: 18)
                    }
                    .buttonStyle(ConsoleChipButtonStyle())
                    .accessibilityLabel(ConsoleStrings.quickMenu)
                    .consoleTarget("lib.quick", layer: .library, radius: 20) {
                        coordinator.openQuickMenu()
                    }

                    // 2. Controllers status & live tester
                    Button {
                        coordinator.openControllers()
                    } label: {
                        HStack(spacing: 5) {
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

                    // 3. System Settings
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
        .frame(height: height)
    }

    private func filterLabel(_ f: LibraryView.LibraryFilter) -> String {
        switch f {
        case .all: return ConsoleStrings.filterAll
        case .ready: return ConsoleStrings.filterReady
        case .switch2: return ConsoleStrings.filterSwitch2
        case .unbuilt: return ConsoleStrings.filterUnbuilt
        }
    }

    // MARK: - Minimal Cohesive Bottom Info (Title + Playable Status + Launch Button only)

    private func infoBlock(item: ShelfItem, metrics: ConsoleCoverFlowLayoutMetrics) -> some View {
        let displayTitle = ChineseGameTitleDB.displayName(for: item)
        let short = metrics.profile.isCompactHeight

        return VStack(spacing: metrics.titleToStatusSpacing) {
            Text(verbatim: displayTitle)
                .font(Theme.display(metrics.titleFontSize, .bold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.45), radius: 12)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 6) {
                Circle()
                    .fill(statusColor(for: item))
                    .frame(width: 7, height: 7)
                Text(verbatim: statusText(for: item))
                    .font(Theme.body(metrics.statusFontSize, .semibold))
                    .foregroundStyle(statusColor(for: item).opacity(0.95))
            }
            .lineLimit(1)

            primaryCTA(item: item, short: short)
                .frame(minWidth: metrics.buttonMinWidth, maxWidth: metrics.buttonMaxWidth)
                .padding(.top, max(0, metrics.statusToButtonSpacing - metrics.titleToStatusSpacing))
        }
        .frame(maxWidth: min(600, max(240, metrics.profile.windowSize.width - 56)))
        .animation(.easeOut(duration: 0.18), value: item.id)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: isPadIdiom ? 44 : 34, weight: .light))
                .foregroundStyle(Color.white.opacity(0.32))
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

    // MARK: - Dynamic Hint Row (hidden silently in touch mode)

    private func hintBar(current cur: ShelfItem?) -> some View {
        HStack(spacing: 22) {
            if let cur {
                ConsoleGlyphHint(role: .activate, label: primaryHintLabel(for: cur))
                ConsoleGlyphHint(role: .settings, label: ConsoleStrings.gameOptions)
            }
            ConsoleGlyphHint(role: .controllers, label: ConsoleStrings.controllers)
            ConsoleGlyphHint(role: .menu, label: ConsoleStrings.menu)
        }
        .frame(minHeight: 22)
        .accessibilityHidden(true)
    }

    // MARK: - Status & Primary Action

    private func statusColor(for item: ShelfItem) -> Color {
        if item.staleReason != nil { return ConsolePalette.attention }
        switch item.state {
        case .built: return ConsolePalette.ready
        case .building, .paused, .downloading: return ConsolePalette.attention
        case .notBuilt, .cloudOnly: return Color.white.opacity(0.68)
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
    private func primaryCTA(item: ShelfItem, short: Bool) -> some View {
        switch item.state {
        case .built:
            let canPlay = !chain.running && DeviceCompat.canRun
            Button {
                guard coordinator.allowsDirectPress() else { return }
                triggerPrimary(for: item)
            } label: {
                Label(ConsoleStrings.play, systemImage: "play.fill")
                    .font(Theme.display(short ? 14 : 15.5, .bold))
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: canPlay ? ConsolePalette.cream : Color.white.opacity(0.14),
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
                    .font(Theme.display(short ? 14 : 15.5, .bold))
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: ok ? ConsolePalette.cream : Color.white.opacity(0.14),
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
                    .font(Theme.display(short ? 14 : 15.5, .bold))
            }
            .buttonStyle(ConsolePrimaryPillStyle(
                expands: true,
                tint: canResume ? ConsolePalette.attention : Color.white.opacity(0.14),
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
                    .font(Theme.display(short ? 14 : 15, .bold))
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
                    .font(Theme.display(short ? 14 : 15.5, .bold))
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
