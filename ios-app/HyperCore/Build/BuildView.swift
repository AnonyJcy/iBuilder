import SwiftUI
import UniformTypeIdentifiers

/// Build tab — Proposal 2 ("Onglets Build & Transferts"):
/// Top segmented switcher separating `Builds` (active build, queue, ready-to-build 1:1 cards, compatibility footer)
/// from `Transferts` (live download cards with `%`, `done / total`, `Mo/s`, `temps restant`, error banner + retry,
/// active uploads/folder imports, and clean NAS/Cloud catalog rows).
struct BuildView: View {
    enum BuildTab: String, CaseIterable {
        case builds, transfers
    }

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var chain: ChainRunner
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var queue: BuildQueue
    @EnvironmentObject private var shelf: Shelf
    @EnvironmentObject private var consoleFocus: ConsoleFocusCoordinator
    @ObservedObject private var games = GamesFolder.shared
    @ObservedObject private var uploads = UploadStore.shared
    @ObservedObject private var remoteCovers = RemoteCovers.shared
    @State private var activeTab: BuildTab = .builds
    @State private var copyChoice = false
    @State private var pickFolder = false
    @State private var folderSheet: FolderImportModel?
    @State private var howTo = false
    @State private var showLog = false
    @State private var showCompatible = false
    @State private var showUpstream = false
    @State private var confirmCancel = false
    @AppStorage(UpstreamProfiles.defaultsKey) private var upstreamEnabled = false
    @State private var dismissedRun = -1
    @State private var dismissedProvisional = -1
    @State private var buildScreenItem: ShelfItem?
    @ObservedObject private var resume = ResumeBuild.shared
    @Namespace private var buildTabGlassNS

    private var items: [ShelfItem] { shelf.items(library: library, sources: sources, chain: chain, queue: queue) }
    private var activeTransferCount: Int { sources.downloads.count + sources.pausedDownloads.count + uploads.jobs.count }

    var body: some View {
        let _ = remoteCovers.revision
        let all = items
        let matchedCurrent = all.first { $0.state == .building || $0.state == .paused }
        let current = matchedCurrent ?? fallbackActiveRunItem(all: all)
        let ready = all.filter {
            ($0.state == .notBuilt || ($0.state == .built && $0.updateAvailable))
                && $0.id != current?.id && !isQueued($0)
        }
        let downloading = all.filter { $0.state == .downloading }
        let cloudOnly = all.filter { $0.state == .cloudOnly }
        let base = AnyView(
            NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    statusSummary(local: all.count - downloading.count - cloudOnly.count, cloud: downloading.count + cloudOnly.count)
                        .id("build.top")
                    if consoleFocus.showsHints || !consoleFocus.controllers.isEmpty {
                        ConsoleFormHints(shortcut: consoleFocus.focusedID?.hasPrefix("bld.ready.") == true ? Text(verbatim: ConsoleStrings.gameOptions) : Text("Ajouter un jeu"))
                    }
                    segmentedSwitcher(cloudCount: cloudOnly.count)
                    if let receipt = sources.folderReceipt {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: receipt).font(Theme.body(13)).foregroundStyle(Theme.text)
                            Button("Fermer") { sources.folderReceipt = nil }
                        }
                    }

                    if activeTab == .builds {
                        buildsContent(all: all, ready: ready, downloading: downloading, current: current)
                    } else {
                        transfersContent(downloading: downloading, cloudOnly: cloudOnly)
                    }
                }
                .padding(.horizontal, Theme.inset).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: UIDevice.current.userInterfaceIdiom == .pad ? 1120 : 700).frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .onChange(of: consoleFocus.focusedID) { _, id in
                guard consoleFocus.focusVisible, let id, id.hasPrefix("bld.") else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    if id.hasPrefix("bld.seg.") || id == "bld.add" { proxy.scrollTo("build.top", anchor: .top) }
                    else { proxy.scrollTo(id) }
                }
            }
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Build")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !sources.sources.isEmpty {
                        if sources.refreshing {
                            Button { sources.cancelRefresh() } label: {
                                Image(systemName: "xmark")
                            }
                            .accessibilityLabel("Arrêter l'actualisation")
                        } else {
                            Button { sources.refreshAll() } label: {
                                Image(systemName: "arrow.triangle.2.circlepath")
                            }
                            .accessibilityLabel("Actualiser les sources")
                        }
                    }
                    Menu {
                        Button { addFile() } label: { Label("Ajouter un fichier de jeu", systemImage: "doc.badge.plus") }
                        if ImportMode.copyOnly {
                            Button { howTo = true } label: { Label("Dossier indisponible avec cette signature : dépose dans Fichiers", systemImage: "folder.badge.questionmark") }
                        } else {
                            Button { pickFolder = true } label: { Label("Ajouter depuis un dossier sans copier", systemImage: "folder.badge.plus") }
                        }
                        Button { shelf.requestedTab = "Sources" } label: { Label("Depuis iCloud ou un NAS", systemImage: "icloud") }
                        Button { howTo = true } label: { Label("Comment ajouter depuis Fichiers", systemImage: "square.and.arrow.up") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Ajouter un jeu")
                    .consoleTarget("bld.add", layer: .build, radius: 21) { openBuildOptions(nil) }
                }
            }
            }
            .preferredColorScheme(.dark)
        )
        return applyBuildDialogs(to: applyBuildLifecycle(to: base))
    }

    private func applyBuildLifecycle(to view: AnyView) -> AnyView {
        AnyView(
            view
                .onAppear {
                    applyRequestedBuildTab()
                    remoteCovers.scanLocalImports(library.imports)
                    consoleFocus.onBuildOptions = openBuildOptions
                }
                .onDisappear { consoleFocus.onBuildOptions = nil }
                .onChange(of: library.imports) { _, imports in remoteCovers.scanLocalImports(imports) }
                .onChange(of: shelf.requestedBuildTab) { _, _ in applyRequestedBuildTab() }
                .onChange(of: chain.runEndCount) { _, _ in confirmCancel = false }
                .onChange(of: chain.running) { _, running in
                    if running { GPUNotice.showOnce() }
                }
                .task { resume.load(library: library) }
                .task {
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-runChain") {
                        // the library scan runs off the main thread: wait for its first result (15 s at most) instead of reading an empty list
                        for _ in 0..<30 where !library.hasLoaded {
                            try? await Task.sleep(nanoseconds: 500_000_000)
                        }
                        if !chain.running, let e = library.imports.first {
                            chain.start(game: nil, container: URL(fileURLWithPath: e.id))
                        }
                    }
                    if let i = args.firstIndex(of: "-demoBuild"), i + 1 < args.count {
                        if library.imports.isEmpty {
                            library.refresh()
                            try? await Task.sleep(nanoseconds: 500_000_000)
                        }
                        if let e = library.imports.first {
                            chain.applyDemo(args[i + 1], container: URL(fileURLWithPath: e.id).lastPathComponent)
                            if args.contains("-demoBuildScreen"),
                               let match = items.first(where: { $0.state == .building || $0.state == .paused }) ?? items.first {
                                buildScreenItem = match
                            }
                        }
                    }
                }
        )
    }

    private func applyBuildDialogs(to view: AnyView) -> some View {
        view
            .confirmationDialog("Cette installation ne permet pas l'ouverture sur place", isPresented: $copyChoice, titleVisibility: .visible) {
                Button("Ouvrir le dossier Games (aucune copie)") { games.openInFiles() }
                Button("Choisir un fichier (copie temporaire)") { presentPicker() }
                Button("Annuler", role: .cancel) { }
            } message: {
                Text("Le sélecteur copiera le jeu dans l'app (espace libre : \(byteText(library.freeBytes))), puis le déplacera dans games. Déposer directement dans games ne copie rien.")
            }
            .confirmationDialog("Annuler le build ?", isPresented: $confirmCancel, titleVisibility: .visible) {
                Button("Annuler le build", role: .destructive) { chain.stop(cancel: true) }
                Button("Continuer", role: .cancel) {}
            } message: {
                Text(verbatim: BuildScreenLogic.cancelText(stage: chain.stageIndex))
            }
            .alert("Ajouter depuis Fichiers", isPresented: $howTo) {
                Button("Ouvrir Fichiers") { games.openInFiles() }
                Button("Fermer", role: .cancel) {}
            } message: {
                Text("Dans Fichiers, touche longuement le jeu, Partager, Switch Play : il est ajouté là où il est, sans copie. Plusieurs fichiers (un jeu, sa mise à jour et ses DLC) peuvent être partagés ensemble.")
            }
            .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
                switch result {
                case .success(let url): folderSheet = FolderImportModel(folder: url)
                case .failure(let error): shelf.flashNotice(error.localizedDescription, duration: 6)
                }
            }
            .sheet(item: $folderSheet) { model in FolderImportSheet(model: model).environmentObject(sources).environmentObject(library) }
            .sheet(isPresented: $showLog) { BuildLogSheet().environmentObject(chain).consoleSheetHost(layer: .utilitySheet) { showLog = false } }
            .sheet(isPresented: $showCompatible) { CompatibleGamesView().environmentObject(library).environmentObject(chain).consoleSheetHost(layer: .utilitySheet) { showCompatible = false } }
            .sheet(isPresented: $showUpstream) {
                ToolsSheet { ScrollView { UpstreamProfilesCard().padding(Theme.inset) }.environmentObject(library).environmentObject(chain) }
                    .consoleSheetHost(layer: .utilitySheet) { showUpstream = false }
            }
            .fullScreenCover(item: $buildScreenItem) { it in BuildScreen(item: it) }
    }

    /// The game waits in the queue, listed just above « Prêts à construire ».  One whose build failed or is paused there stays: its button starts it again.
    private func isQueued(_ item: ShelfItem) -> Bool {
        guard let file = item.fileName ?? item.external.map(\.containerName) else { return false }
        return queue.items.contains { $0.state == .queued && ChainRunner.sameContainer($0.name, file) }
    }

    private func fallbackActiveRunItem(all: [ShelfItem]) -> ShelfItem? {
        guard chain.running, !chain.lastRunWasPlay else { return nil }
        if let tid = chain.lastRunGameID, !tid.isEmpty,
           let match = all.first(where: { $0.titleId?.caseInsensitiveCompare(tid) == .orderedSame }) {
            var copy = match
            copy.state = .building
            copy.progress = chain.stageFraction
            return copy
        }
        let title: String
        if chain.lastRunWasReassembly {
            title = String(localized: "Réassemblage du moteur")
        } else if let cur = chain.currentContainer, !cur.isEmpty {
            title = Shelf.clean(cur)
        } else {
            title = String(localized: "Build en cours")
        }
        return ShelfItem(
            id: "active-run",
            name: title,
            titleId: chain.lastRunGameID,
            kind: "",
            size: 0,
            icon: nil,
            state: .building,
            progress: chain.stageFraction
        )
    }

    private func applyRequestedBuildTab() {
        guard let want = shelf.requestedBuildTab else { return }
        if want == "transfers" {
            withAnimation(.snappy(duration: 0.2)) { activeTab = .transfers }
        } else if want == "builds" {
            withAnimation(.snappy(duration: 0.2)) { activeTab = .builds }
        }
        shelf.requestedBuildTab = nil
    }

    // MARK: Header & Segmented Switcher

    private func statusSummary(local: Int, cloud: Int) -> some View {
        HStack(spacing: 8) {
            Text([String(localized: "\(local) sur cet \(DeviceCompat.deviceWord)"), cloud > 0 ? String(localized: "\(cloud) dans le cloud") : nil,
                  queue.queuedCount > 0 ? String(localized: "\(queue.queuedCount) en file") : nil].compactMap { $0 }.joined(separator: " · "))
                .font(Theme.body(13, .medium)).foregroundStyle(Theme.muted)
            Spacer()
        }
    }

    private func segmentedSwitcher(cloudCount: Int) -> some View {
        GlassEffectContainer(spacing: 4) {
            HStack(spacing: 4) {
                tabPill(title: "Builds", tab: .builds) {
                    if chain.running {
                        Circle().fill(Theme.accent).frame(width: 6, height: 6)
                    }
                }
                tabPill(title: "Transferts", tab: .transfers) {
                    if activeTransferCount > 0 {
                        Text("\(activeTransferCount)")
                            .font(Theme.display(11, .heavy))
                            .foregroundStyle(Theme.onAccent)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.accent))
                    } else if cloudCount > 0 {
                        Text("\(cloudCount)")
                            .font(Theme.body(11, .semibold))
                            .foregroundStyle(Theme.muted)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.raised))
                    }
                }
            }
            .padding(4)
            .glassEffect(.regular, in: Capsule())
        }
    }

    private func tabPill<Badge: View>(title: LocalizedStringKey, tab: BuildTab, @ViewBuilder badge: () -> Badge) -> some View {
        let selected = activeTab == tab
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { activeTab = tab }
        } label: {
            HStack(spacing: 6) {
                Text(title)
                    .font(Theme.body(13, .semibold))
                    .foregroundStyle(selected ? Theme.text : Theme.muted)
                badge()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                Group {
                    if selected {
                        Capsule()
                            .fill(.clear)
                            .glassEffect(.regular.tint(Theme.accent.opacity(0.24)).interactive(), in: Capsule())
                            .glassEffectID("buildSegLens", in: buildTabGlassNS)
                    }
                }
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(Text("Affiche l'onglet sélectionné."))
        .consoleTarget("bld.seg.\(tab.rawValue)", layer: .build, radius: 18) {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { activeTab = tab }
        }
    }

    // MARK: Tab 1 — Builds

    @ViewBuilder
    private func buildsContent(all: [ShelfItem], ready: [ShelfItem], downloading: [ShelfItem], current: ShelfItem?) -> some View {
        if let state = sources.importState { importCard(state) }
        if let firstDL = downloading.first, let st = firstDL.downloadState {
            compactTransferStrip(item: firstDL, state: st)
        }
        if !chain.running, !chain.lastRunWasReassembly, !chain.lastRunWasPlay, current == nil, let rc = chain.lastRC, rc != 0, rc != 75, rc != 131, rc != 130, dismissedRun != chain.finishCount {
            failedCard(rc)
        }
        if !chain.running, chain.provisionalWithUpstreamOff, !upstreamEnabled, dismissedProvisional != chain.finishCount {
            provisionalCard
        }
        HeatWaitCard()
        ResumeBanner()
        if let current { nowCard(current) }
        ShaderPrepBuildCard()
        if !queue.items.isEmpty { queueCard(all) }
        if !ready.isEmpty { readySection(ready) }
        if current == nil && ready.isEmpty && queue.items.isEmpty && sources.importState == nil { emptyBuildCard }
        if let notice = shelf.notice ?? queue.notice {
            Text(notice).font(Theme.body(12)).foregroundStyle(Theme.muted).onTapGesture { shelf.notice = nil; queue.notice = nil }
        }
        footer
    }

    private func compactTransferStrip(item: ShelfItem, state: DownloadState) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) { activeTab = .transfers }
        } label: {
            HStack(spacing: 10) {
                Circle().fill(Theme.accent).frame(width: 8, height: 8)
                Text(item.name)
                    .font(Theme.display(13, .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                Spacer()
                Text("\(Int((state.fraction * 100).rounded())) % · \(DownloadMetricsFormatter.formatSpeed(state.rate))")
                    .font(Theme.body(12, .semibold))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent.opacity(0.32)))
            )
        }
        .buttonStyle(.plain)
    }

    private func readySection(_ rows: [ShelfItem]) -> some View {
        let cols = [GridItem(.adaptive(minimum: 152, maximum: 220), spacing: 14, alignment: .top)]
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Prêts à construire", trailing: String(rows.count))
            LazyVGrid(columns: cols, spacing: 16) {
                ForEach(rows) { item in
                    readySquareCard(item)
                        .contextMenu { ItemMenu(item: item) }
                        .consoleTarget("bld.ready.\(item.id)", layer: .build, radius: 18) {
                            guard let current = items.first(where: { $0.id == item.id }) else { return }
                            guard (library.keysPresent || !current.needsProdKeys) && DeviceCompat.canRun else {
                                shelf.sheet = current
                                return
                            }
                            shelf.build(current, library: library, chain: chain, queue: queue)
                        }
                }
            }
        }
    }

    private func readySquareCard(_ item: ShelfItem) -> some View {
        let palette = CoverPalette.forItem(name: item.name, iconData: item.icon)
        let lowSpace = item.size > 0 && library.freeBytes > 0 && Double(library.freeBytes) < Double(item.size) * 1.3
        let enabled = (library.keysPresent || !item.needsProdKeys) && DeviceCompat.canRun
        // why the button is greyed, under it (a missing file is said by `Shelf.build` when tapped: the button is not greyed for it)
        let blocked = enabled ? nil : EngineRebuildBannerLogic.buildBlockedReason(hasSource: true, keysNeeded: item.needsProdKeys,
                                                                                  keysPresent: library.keysPresent, deviceBlockReason: DeviceCompat.blockReason)

        return VStack(alignment: .leading, spacing: 8) {
            CoverView(name: item.name, icon: item.icon, radius: 18, initialsSize: 44)
                .aspectRatio(1, contentMode: .fit)
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(lowSpace ? Theme.warn.opacity(0.75) : Theme.line, lineWidth: lowSpace ? 1.5 : 1))
                .overlay(alignment: .topLeading) {
                    if item.state == .built && item.updateAvailable {
                        Pill(text: String(localized: "MàJ"), tone: Theme.accent).padding(8)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if lowSpace {
                        HStack(spacing: 3) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 9, weight: .bold))
                            Text("Espace juste").font(Theme.display(9, .bold))
                        }
                        .foregroundStyle(Theme.warn)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.78)))
                        .padding(8)
                    }
                }
                .onTapGesture { shelf.sheet = item }

            Text(item.name)
                .font(Theme.display(14, .bold))
                .foregroundStyle(Theme.text)
                .lineLimit(2, reservesSpace: true)   // a one-line title takes two lines too: the Build buttons of a row stay level

            Text([item.version, item.size > 0 ? byteText(item.size) : nil].compactMap { $0 }.joined(separator: " · "))
                .font(Theme.body(11))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)

            Button { shelf.build(item, library: library, chain: chain, queue: queue) } label: {
                HStack(spacing: 6) {
                    Image(systemName: chain.running ? "list.number" : (item.state == .built ? "arrow.triangle.2.circlepath" : "hammer.fill"))
                        .font(.system(size: 12, weight: .semibold))
                    Text(chain.running ? "Mettre en file" : (item.state == .built ? "Mettre à jour" : "Build"))
                        .font(Theme.body(13, .semibold))
                }
                .foregroundStyle(enabled ? palette.onAccent : Theme.dim)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(Capsule().fill(enabled ? palette.bright : Theme.raised))
            }
            .buttonStyle(.plain)
            .disabled(!enabled)

            if let blocked {
                Text(verbatim: blocked)
                    .font(Theme.body(11))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Tab 2 — Transferts

    @ViewBuilder
    private func transfersContent(downloading: [ShelfItem], cloudOnly: [ShelfItem]) -> some View {
        if let err = sources.lastFailure {
            transferFailureBanner(err)
        }

        if let st = sources.importState {
            importCard(st)
        }

        let pausedList = sources.pausedDownloads.values.sorted {
            $0.file.display.localizedCaseInsensitiveCompare($1.file.display) == .orderedAscending
        }
        let visibleCloudOnly = cloudOnly.filter { item in
            guard let id = item.remote?.id else { return true }
            return sources.pausedDownloads[id] == nil
        }

        if !downloading.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(title: "Téléchargements en cours", trailing: String(downloading.count))
                ForEach(downloading) { item in
                    liveDownloadCard(item)
                }
            }
        }

        if !pausedList.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(title: "Téléchargements en pause", trailing: String(pausedList.count))
                ForEach(pausedList) { paused in
                    pausedDownloadCard(paused)
                }
            }
        }

        if !sources.queuedCompanions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionLabel(title: "En attente (mises à jour & DLC)", trailing: String(sources.queuedCompanions.count))
                GroupCard {
                    ForEach(Array(sources.queuedCompanions.enumerated()), id: \.element.id) { idx, q in
                        if idx > 0 { Hairline() }
                        HStack(spacing: 10) {
                            Image(systemName: "clock")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.muted)
                            Text(GameTitleFormatter.cleanTitle(q.file.display))
                                .font(Theme.body(13, .medium))
                                .foregroundStyle(Theme.text)
                                .lineLimit(1)
                            Spacer()
                            Button {
                                sources.cancelQueued(q)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(Theme.muted)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                    }
                }
            }
        }

        if !uploads.jobs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(title: "Envois en cours", trailing: String(uploads.jobs.count))
                ForEach(Array(uploads.jobs.values)) { job in
                    liveUploadCard(job)
                }
            }
        }

        if !visibleCloudOnly.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(title: "Sur la NAS & dans le cloud", trailing: String(visibleCloudOnly.count))
                GroupCard {
                    ForEach(Array(visibleCloudOnly.enumerated()), id: \.element.id) { idx, item in
                        if idx > 0 { Hairline() }
                        cloudCatalogRow(item)
                    }
                }
            }
        }

        if downloading.isEmpty && pausedList.isEmpty && sources.queuedCompanions.isEmpty && sources.importState == nil && uploads.jobs.isEmpty && visibleCloudOnly.isEmpty {
            emptyTransfersCard
        }
    }

    private func transferFailureBanner(_ error: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.error)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Transfert interrompu")
                        .font(Theme.display(15, .bold))
                        .foregroundStyle(Theme.text)
                    Text(error)
                        .font(Theme.body(12))
                        .foregroundStyle(Theme.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Button {
                    sources.clearFailure()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(Theme.raised))
                }
                .buttonStyle(.plain)
            }
            if let failedFile = sources.lastFailedFile {
                CapsuleButton(title: "Réessayer", symbol: "arrow.clockwise", height: 40, font: 13) {
                    if sources.retryCompanions?.contains(where: { $0.id == failedFile.id }) == true {
                        sources.retryFailedCompanions()
                    } else {
                        sources.download(failedFile)
                    }
                }
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(Theme.error.opacity(0.12))
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.error.opacity(0.35)))
        )
    }

    private func liveDownloadCard(_ item: ShelfItem) -> some View {
        let st = item.downloadState ?? DownloadState(done: 0, total: item.size, rate: 0)
        let pct = Int((st.fraction * 100).rounded())
        let palette = CoverPalette.forItem(name: item.name, iconData: item.icon)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CoverView(name: item.name, icon: item.icon, cloud: true, radius: 14, initialsSize: 20)
                    .frame(width: 56, height: 56)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))

                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name)
                        .font(Theme.display(16, .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        StatusPill(text: item.whereText ?? String(localized: "NAS / Cloud"), tint: Theme.accent, symbol: "icloud.and.arrow.down")
                        Text(st.phase)
                            .font(Theme.body(11))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text("\(pct) %")
                    .font(Theme.display(22, .bold))
                    .foregroundStyle(Theme.accent)
                    .monospacedDigit()
            }

            ProgressBar(value: st.fraction, height: 8, tint: palette.bright)

            HStack(spacing: 8) {
                metricPill(icon: "internaldrive", value: DownloadMetricsFormatter.formatTransferred(done: st.done, total: st.total))
                metricPill(icon: "speedometer", value: st.rate > 0 ? DownloadMetricsFormatter.formatSpeed(st.rate) : String(localized: "Calcul…"))
                metricPill(icon: "clock", value: DownloadMetricsFormatter.formatETA(st.etaSeconds))
            }

            let isPausing = item.remote.map(sources.isPausing) ?? false
            let canPause = item.remote.map(sources.canPause) ?? false
            HStack(spacing: 10) {
                if canPause || isPausing {
                    CapsuleButton(
                        title: isPausing ? "Mise en pause…" : "Pause",
                        symbol: "pause.fill",
                        kind: .secondary,
                        height: 42,
                        font: 14,
                        enabled: canPause && !isPausing
                    ) {
                        if let r = item.remote { sources.pause(r) }
                    }
                    .consoleTarget("bld.pause.\(item.id)", layer: .build, enabled: canPause && !isPausing) {
                        if let r = item.remote { sources.pause(r) }
                    }
                }
                CapsuleButton(
                    title: "Annuler",
                    symbol: "xmark",
                    kind: .destructive,
                    height: 42,
                    font: 14,
                    enabled: st.cancellable
                ) {
                    if let r = item.remote { sources.cancel(r) }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.accent.opacity(0.32)))
        )
    }

    private func pausedDownloadCard(_ paused: SourceStore.PausedDownload) -> some View {
        let name = GameTitleFormatter.cleanTitle(paused.file.display)
        let icon = RemoteCovers.shared.icon(for: paused.file)
        let pct = Int((paused.fraction * 100).rounded())

        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                CoverView(name: name, icon: icon, cloud: true, radius: 14, initialsSize: 20)
                    .frame(width: 56, height: 56)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))

                VStack(alignment: .leading, spacing: 4) {
                    Text(name)
                        .font(Theme.display(16, .bold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        StatusPill(text: String(localized: "En pause"), tint: Theme.warn, symbol: "pause.circle.fill")
                        Text(sources.whereText(paused.file))
                            .font(Theme.body(11))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text("\(pct) %")
                    .font(Theme.display(22, .bold))
                    .foregroundStyle(Theme.warn)
                    .monospacedDigit()
            }

            ProgressBar(value: paused.fraction, height: 8, tint: Theme.warn)

            HStack(spacing: 8) {
                metricPill(icon: "internaldrive", value: DownloadMetricsFormatter.formatTransferred(done: paused.done, total: paused.total))
                metricPill(icon: "pause.fill", value: String(localized: "En pause"))
            }

            HStack(spacing: 10) {
                CapsuleButton(
                    title: "Reprendre",
                    symbol: "play.fill",
                    height: 42,
                    font: 14
                ) {
                    sources.resume(paused.file)
                }
                .consoleTarget("bld.resume.\(paused.file.id)", layer: .build) { sources.resume(paused.file) }
                CapsuleButton(
                    title: "Annuler",
                    symbol: "xmark",
                    kind: .destructive,
                    height: 42,
                    font: 14
                ) {
                    sources.cancel(paused.file)
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                .fill(Theme.surface)
                .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.warn.opacity(0.32)))
        )
    }

    private func liveUploadCard(_ job: UploadJob) -> some View {
        let st = job.state
        let pct = Int((st.fraction * 100).rounded())
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "icloud.and.arrow.up.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.title).font(Theme.display(15, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                    Text(job.sourceName).font(Theme.body(12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer()
                Text("\(pct) %").font(Theme.display(20, .bold)).foregroundStyle(Theme.accent).monospacedDigit()
            }
            ProgressBar(value: st.fraction, height: 6)
            HStack(spacing: 8) {
                metricPill(icon: "arrow.up.doc", value: DownloadMetricsFormatter.formatTransferred(done: st.done, total: st.total))
                metricPill(icon: "speedometer", value: DownloadMetricsFormatter.formatSpeed(st.rate))
                Spacer()
                Button("Annuler") { uploads.cancel(jobId: job.id) }
                    .font(Theme.body(13, .semibold))
                    .foregroundStyle(Theme.error)
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
            .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.line)))
    }

    private func metricPill(icon: String, value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.muted)
            Text(value)
                .font(Theme.body(11, .semibold))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(Capsule().fill(Theme.raised))
    }

    private func cloudCatalogRow(_ item: ShelfItem) -> some View {
        HStack(spacing: 12) {
            CoverView(name: item.name, icon: item.icon, cloud: true, radius: 12, initialsSize: 18)
                .frame(width: 52, height: 52)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(Theme.display(15, .semibold))
                    .foregroundStyle(Theme.text)
                    .lineLimit(2)
                Text([item.version, item.size > 0 ? byteText(item.size) : nil, item.whereText].compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture { shelf.sheet = item }

            Spacer(minLength: 6)

            Button {
                if let r = item.remote { sources.download(r) }
            } label: {
                Image(systemName: "arrow.down")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Theme.deepAccent))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Télécharger \(item.name)")
            .consoleTarget("bld.cloud.\(item.id)", layer: .build, enabled: item.remote != nil) {
                if let r = item.remote { sources.download(r) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contextMenu { ItemMenu(item: item) }
    }

    // MARK: Actions & Existing Build Cards

    private func openBuildOptions(_ target: String?) {
        guard AppActions.keysAreFree else { return }
        if let target, target.hasPrefix("bld.ready."), let item = items.first(where: { "bld.ready.\($0.id)" == target }) {
            shelf.sheet = item
            return
        }
        var options = [ConsoleChoiceOption(id: "file", label: String(localized: "Ajouter un fichier de jeu"))]
        if !ImportMode.copyOnly {
            options.append(ConsoleChoiceOption(id: "folder", label: String(localized: "Ajouter depuis un dossier sans copier")))
        }
        options.append(ConsoleChoiceOption(id: "cloud", label: String(localized: "Depuis iCloud ou un NAS")))
        options.append(ConsoleChoiceOption(id: "help", label: String(localized: "Comment ajouter depuis Fichiers")))
        consoleFocus.openChoice(ConsoleChoiceRequest(title: String(localized: "Ajouter un jeu"), note: nil, selectedID: "file", options: options) { choice in
            switch choice {
            case "file": addFile()
            case "folder": pickFolder = true
            case "cloud": shelf.requestedTab = "Sources"
            default: howTo = true
            }
        })
    }

    private func addFile() {
        let signing = SigningInspector.current
        if signing.hasMismatch || signing.isWildcard { copyChoice = true } else { presentPicker() }
    }

    private func presentPicker() {
        library.presentGamePicker()
    }

    private func importCard(_ st: DownloadState) -> some View {
        Theme.card(VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Ajout depuis un dossier").font(Theme.display(15, .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Button("Annuler") { sources.cancelImport() }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.error)
            }
            Text(st.phase + (st.total > 0 ? " · \(Int(st.fraction * 100)) %" : "")).font(Theme.body(12)).foregroundStyle(Theme.muted)
            ProgressBar(value: st.fraction, height: 6)
        })
    }

    private func failedCard(_ rc: Int32) -> some View {
        let said = chain.lines.last(where: { $0.contains("FAILED") || $0.localizedCaseInsensitiveContains("error") || $0.localizedCaseInsensitiveContains("cannot") || $0.localizedCaseInsensitiveContains("no ") }) ?? chain.lines.last ?? ""
        return Theme.card(VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.error)
                Text("Le dernier build s'est arrêté").font(Theme.display(15, .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Button { dismissedRun = chain.finishCount } label: { Image(systemName: "xmark").foregroundStyle(Theme.muted) }.buttonStyle(.plain)
            }
            Text("\(chain.currentContainer.map { Shelf.clean(($0 as NSString).deletingPathExtension) } ?? String(localized: "Le jeu")) · code \(rc)").font(Theme.body(12)).foregroundStyle(Theme.muted)
            if !said.isEmpty { Text(said).font(.system(size: 12, design: .monospaced)).foregroundStyle(Theme.warn).lineLimit(4) }
            CapsuleButton(title: "Voir le log", symbol: "doc.text", kind: .secondary, height: 44, font: 14) { showLog = true }
        })
    }

    /// After a build that used a provisional profile with Profils en ligne off: the switch one tap away (it stays off by default).
    private var provisionalCard: some View {
        Theme.card(VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "arrow.triangle.2.circlepath.circle").foregroundStyle(Theme.tint)
                Text("Profil provisoire").font(Theme.display(15, .semibold)).foregroundStyle(Theme.text)
                Spacer()
                Button { dismissedProvisional = chain.finishCount } label: { Image(systemName: "xmark").foregroundStyle(Theme.muted) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Fermer"))
            }
            Text("Ce jeu n'est pas intégré à l'app : son profil a été deviné. Avec les Profils en ligne, l'app peut récupérer son vrai profil sur GitHub (seedds/nxnative), puis le rebuild l'utilise.")
                .font(Theme.body(12)).foregroundStyle(Theme.muted)
            CapsuleButton(title: "Profils en ligne", symbol: "arrow.triangle.2.circlepath.circle", kind: .secondary, height: 44, font: 14) { showUpstream = true }
                .accessibilityIdentifier("provisional-upstream-open")
        })
    }

    private var stageNames: [String] {
        switch chain.stageCount {
        case 5: [String(localized: "Lecture et profil"), String(localized: "Réécriture"), String(localized: "Shaders"), String(localized: "Assemblage et signature"), String(localized: "Démarrage")]
        case 4: [String(localized: "Lecture et profil"), String(localized: "Réécriture"), String(localized: "Shaders"), String(localized: "Assemblage et signature")]
        default: []
        }
    }

    private func nowCard(_ item: ShelfItem) -> some View {
        let palette = CoverPalette.forItem(name: item.name, iconData: item.icon)
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: item.state == .paused ? "En pause" : "En cours")
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    CoverView(name: item.name, icon: item.icon, radius: 12, initialsSize: 18)
                        .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(Theme.display(16, .bold)).foregroundStyle(Theme.text).lineLimit(1)
                        Text(statusLine(item)).font(Theme.body(12)).foregroundStyle(Theme.muted).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    Pill(text: pillText(item), tone: pillTone(item))
                    RoundIconButton(symbol: "list.bullet.rectangle", size: 32, label: "Voir le log") { showLog = true }
                }
                .contentShape(Rectangle())
                .onTapGesture { buildScreenItem = item }

                if chain.running && !stageNames.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(stageNames.enumerated()), id: \.offset) { i, name in
                            timelineRow(i + 1, name, isLast: i == stageNames.count - 1, accent: palette.primary)
                        }
                    }
                    .padding(.vertical, 2)
                }

                ProgressBar(value: chain.running ? chain.stageFraction : 0, height: 6, tint: palette.bright)

                HStack(spacing: 10) {
                    if chain.running {
                        if !chain.lastRunWasReassembly {
                            smallButton(Text("Pause"), "pause.fill", Theme.text) { chain.stop(cancel: false) }
                                .disabled(chain.stopRequest != 0)
                                .consoleTarget("bld.run.pause", layer: .build, enabled: chain.stopRequest == 0) { chain.stop(cancel: false) }
                        }
                        smallButton(Text("Annuler"), "xmark", Theme.error) { confirmCancel = true }.disabled(chain.stopRequest == 2)
                    } else {
                        smallButton(Text("Reprendre"), "play.fill", Theme.accent) { shelf.resume(item, library: library, chain: chain, queue: queue) }
                            .consoleTarget("bld.run.resume.\(item.id)", layer: .build) { shelf.resume(item, library: library, chain: chain, queue: queue) }
                    }
                }
                CapsuleButton(title: "Écran de build", symbol: "circle.dashed", kind: .secondary, height: 44, font: 14) { buildScreenItem = item }
                    .accessibilityIdentifier("open-build-screen")
                if item.state == .paused { discardButton(item) }
                Text(chain.running ? (BackgroundBuild.available ? "Le build continue si tu quittes l'app (progression sur l'écran verrouillé)." : "Le build continue tant qu'iOS garde l'app.")
                                   : "Rien n'est jeté : la reprise continue où le build s'est arrêté.")
                    .font(Theme.body(12)).foregroundStyle(Theme.muted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [palette.glow.opacity(0.24), Theme.surface],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .strokeBorder(palette.primary.opacity(0.32), lineWidth: 1)
                    )
            )
        }
    }

    @ViewBuilder private func discardButton(_ item: ShelfItem) -> some View {
        let offer = PartialBuild.offer(for: item, chain: chain)
        if offer != .none {
            VStack(alignment: .leading, spacing: 4) {
                smallButton(Text(PartialBuild.title), "trash", Theme.error) {
                    PartialBuild.confirm(item, library: library, chain: chain, queue: queue) { shelf.notice = $0 }
                }
                .disabled(offer != .offered)
                .accessibilityIdentifier("discard-partial")
                if case .refused(let why) = offer { Text(why).font(Theme.body(11)).foregroundStyle(Theme.muted) }
            }
        }
    }

    private func timelineRow(_ n: Int, _ name: String, isLast: Bool, accent: Color) -> some View {
        let done = n < chain.stageIndex, now = n == chain.stageIndex
        return HStack(alignment: .top, spacing: 10) {
            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .fill(done ? Theme.ok : now ? accent : Color.white.opacity(0.12))
                        .frame(width: 18, height: 18)
                        .shadow(color: now ? accent.opacity(0.65) : .clear, radius: 6)
                    if done {
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.black)
                    } else if now {
                        Circle().fill(.black).frame(width: 6, height: 6)
                    }
                }
                if !isLast {
                    Rectangle()
                        .fill(done ? Theme.ok.opacity(0.75) : now ? accent.opacity(0.45) : Theme.line)
                        .frame(width: 2, height: 18)
                }
            }
            HStack(spacing: 8) {
                Text(name)
                    .font(Theme.body(13, now ? .semibold : .regular))
                    .foregroundStyle(done || now ? Theme.text : Theme.dim)
                Spacer()
                if now {
                    Text(StageTextLogic.shown(chain.stageText))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                }
            }
            .padding(.top, 1)
        }
    }

    private func statusLine(_ item: ShelfItem) -> String {
        if item.state == .paused { return chain.lastRC == 75 ? String(localized: "Prêt à continuer (shaders)") : String(localized: "En pause") }
        if chain.stopRequest == 1 { return BuildScreenLogic.pauseText(stage: chain.stageIndex) }
        if chain.stopRequest == 2 { return String(localized: "Annulation…") }
        let pct = Int(chain.stageFraction * 100)
        let heat = BuildHeat.chip(BuildHeat.state).map { " · \(DeviceCompat.deviceWord) \($0)" } ?? ""
        if chain.stageText.isEmpty { return String(localized: "Démarrage") + heat }
        return "\(StageTextLogic.shown(chain.stageText)) · \(pct) %" + heat
    }

    private func pillText(_ item: ShelfItem) -> String {
        if item.state == .paused { return chain.lastRC == 75 ? String(localized: "À suivre") : String(localized: "En pause") }
        if chain.stopRequest == 1 { return String(localized: "Pause…") }
        if chain.stopRequest == 2 { return String(localized: "Annulation…") }
        return String(localized: "Build")
    }

    private func pillTone(_ item: ShelfItem) -> Color {
        if item.state == .paused || chain.stopRequest == 1 { return Theme.warn }
        if chain.stopRequest == 2 { return Theme.error }
        return Theme.accent
    }

    private func smallButton(_ title: Text, _ symbol: String, _ tone: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label { title } icon: { Image(systemName: symbol) }.font(Theme.body(15, .medium)).foregroundStyle(tone)
                .frame(maxWidth: .infinity).frame(height: 40)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised))
        }.buttonStyle(.plain)
    }

    private func queueCard(_ all: [ShelfItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "File", trailing: String(queue.items.count))
            Theme.card(VStack(alignment: .leading, spacing: 10) {
                ForEach(queue.items) { q in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Shelf.clean((q.name as NSString).deletingPathExtension)).font(Theme.display(15, .medium)).foregroundStyle(Theme.text).lineLimit(1)
                            Text(queueLine(q)).font(Theme.body(12)).foregroundStyle(q.state == .failed ? Theme.error : Theme.muted)
                        }
                        Spacer()
                        if q.state == .queued && queue.canMoveUp(q.name) {
                            Button { queue.moveUp(q.name) } label: {
                                Image(systemName: "arrow.up")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(Theme.accent)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(Theme.raised))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Monter \(q.name)")
                        }
                        if q.state != .running {
                            Button { queue.remove(q.name) } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).frame(width: 32, height: 32) }
                                .buttonStyle(.plain).accessibilityLabel("Retirer \(q.name)")
                        }
                    }
                    .contextMenu {
                        if q.state == .queued && queue.canMoveUp(q.name) {
                            Button { queue.moveToFront(q.name) } label: { Label("Passer en premier", systemImage: "arrow.up.to.line") }
                            Button { queue.moveUp(q.name) } label: { Label("Monter", systemImage: "arrow.up") }
                        }
                        if q.state != .running {
                            Button(role: .destructive) { queue.remove(q.name) } label: { Label("Retirer", systemImage: "trash") }
                        }
                    }
                }
                Text(queueStatus).font(Theme.body(12)).foregroundStyle(Theme.muted)
                CapsuleButton(title: queue.autostart ? "Arrêter la file" : "Démarrer la file", symbol: queue.autostart ? "stop.fill" : "play.fill",
                              height: 52, enabled: queue.queuedCount > 0 || queue.autostart, action: toggleQueue)
                    .consoleTarget("bld.queue", layer: .build, enabled: queue.queuedCount > 0 || queue.autostart, action: toggleQueue)
            })
        }
    }

    private func toggleQueue() {
        if queue.autostart { queue.stop() }
        else { shelf.notice = nil; queue.notice = nil; queue.start(library: library, chain: chain); queue.startHeat() }
    }

    private func queueLine(_ q: BuildQueue.Item) -> String {
        switch q.state {
        case .running: return String(localized: "En cours")
        case .paused: return q.note.isEmpty ? String(localized: "En pause · reprends-le ci-dessus") : q.note
        case .failed: return String(localized: "Arrêté : \(q.note)")
        case .queued:
            let next = queue.nextQueued?.name == q.name
            if q.rebuild { return next ? String(localized: "Reconstruction · le prochain") : String(localized: "Reconstruction · en attente") }
            return next ? String(localized: "Build · le prochain") : String(localized: "Build · en attente")
        }
    }

    private var queueStatus: String {
        if queue.autostart { return chain.running ? String(localized: "Build en cours. Le jeu suivant démarre après celui-ci.") : String(localized: "La file démarre.") }
        if queue.queuedCount == 0 { return String(localized: "Rien en attente : touche longuement un jeu non construit, puis « Ajouter à la file de build ».") }
        if queue.heldFor != nil { return String(localized: "La file continue quand tu reprends le build en pause.") }
        return String(localized: "La file attend que tu la démarres.")
    }

    private var emptyBuildCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "hammer")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.muted)
            Text("Rien à construire")
                .font(Theme.display(16, .semibold))
                .foregroundStyle(Theme.text)
            Text("Ajoute un .nsp, .xci, .nsz ou .nup avec le « + », ou télécharge un jeu depuis l'onglet Transferts.")
                .font(Theme.body(13))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .padding(26)
        .frame(maxWidth: .infinity)
        .shellStitched(radius: 20)
    }

    private var emptyTransfersCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(Theme.muted)
            Text("Aucun transfert ni jeu distant")
                .font(Theme.display(16, .semibold))
                .foregroundStyle(Theme.text)
            Text("Ajoute iCloud Drive ou un serveur NAS (SFTP) dans Réglages pour télécharger tes jeux ici.")
                .font(Theme.body(13))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            CapsuleButton(title: "Configurer iCloud ou un NAS", symbol: "icloud", height: 44, font: 14) {
                shelf.requestedTab = "Sources"
            }
            .frame(maxWidth: 260)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .shellStitched(radius: 22)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Compatibilité & Profils")
            GroupCard {
                Button { showCompatible = true } label: {
                    ListRow(title: "Jeux compatibles", value: "liste & fiches", symbol: "checkmark.seal")
                }.buttonStyle(.plain)
                    .consoleTarget("bld.compatible", layer: .build) { showCompatible = true }
                Hairline()
                Button { showUpstream = true } label: {
                    ListRow(title: "Profils en ligne", value: upstreamEnabled ? String(localized: "actif") : String(localized: "désactivé"),
                            valueTint: upstreamEnabled ? Theme.ok : Theme.dim, symbol: "arrow.triangle.2.circlepath.circle")
                }.buttonStyle(.plain)
                    .consoleTarget("bld.upstream", layer: .build) { showUpstream = true }
                Hairline()
                Button { showLog = true } label: {
                    ListRow(title: "Log de build", value: chain.lines.isEmpty ? "" : (chain.lines.count == 1 ? String(localized: "1 ligne") : String(localized: "\(chain.lines.count) lignes")), symbol: "doc.text")
                }.buttonStyle(.plain)
                    .consoleTarget("bld.log", layer: .build) { showLog = true }
            }
        }
    }
}

struct Pill: View {
    let text: String
    let tone: Color
    var body: some View {
        Text(text).font(Theme.body(11, .medium)).foregroundStyle(tone)
            .padding(.horizontal, 9).frame(height: 22)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tone.opacity(0.18)))
    }
}

/// Opens a heavy page of the previous version as a sheet with its own close button.
struct ToolsSheet<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            content.safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.text)
                            .frame(width: 36, height: 36).background(Circle().fill(Theme.raised))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fermer")
                }
                .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 4)
                .background(Theme.ground)
            }
        }
        .preferredColorScheme(.dark)
    }
}

/// « Journal de build »: the lines of this run, then the files the chain appends to.
struct BuildLogSheet: View {
    @EnvironmentObject private var chain: ChainRunner
    @Environment(\.dismiss) private var dismiss
    @State private var errorsOnly = false

    private var lines: [String] {
        let l = chain.lines
        return errorsOnly ? l.filter { LogPane.isErrorOrWarningLine($0[...]) } : l
    }

    var body: some View {
        ToolsSheet {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Log de build").font(Theme.display(28, .bold)).foregroundStyle(Theme.text).padding(.trailing, 48)
                    HStack(spacing: 10) {
                        tile("dernier run", chain.lastRC.map { $0 == 0 ? String(localized: "terminé") : $0 == 75 ? String(localized: "à continuer") : String(localized: "code \($0)") } ?? (chain.running ? String(localized: "en cours") : "—"))
                        tile("lignes", String(chain.lines.count))
                    }
                    Toggle("Erreurs et avertissements seulement", isOn: $errorsOnly).toggleStyle(SwitchToggleStyle(tint: Theme.ok))
                        .font(Theme.body(14)).foregroundStyle(Theme.text)
                    LogPane(title: "ce run", source: .text(lines.isEmpty ? String(localized: "Rien pour l'instant.") : lines.joined(separator: "\n")))
                    LogPane(title: Text(verbatim: "pipeline.stages.log"), source: .file("pipeline.stages.log"), errorsOnly: errorsOnly)
                    LogPane(title: Text(verbatim: "gameapp.chain.log"), source: .file("gameapp.chain.log"), errorsOnly: errorsOnly)
                    LogPane(title: Text(verbatim: "gameapp.guest.log"), source: .file("gameapp.guest.log"), errorsOnly: errorsOnly)
                }
                .padding(Theme.inset)
            }
        }
    }

    private func tile(_ label: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(Theme.body(11)).foregroundStyle(Theme.muted)
            Text(value).font(Theme.display(17, .semibold)).foregroundStyle(Theme.text)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.surface))
    }
}

// MARK: - « Ajouter depuis un dossier sans copier »

@MainActor
final class FolderImportModel: ObservableObject, Identifiable {
    let id = UUID()
    let folder: URL
    @Published var files: [RemoteFile] = []
    @Published var chosen = Set<String>()
    @Published var loading = true
    @Published var note: String?
    @Published var result: String?
    @Published var submitted = false
    @Published var cancelling = false
    var backgrounded = false

    init(folder: URL) {
        self.folder = folder
        let f = folder
        Task.detached {
            let scoped = f.startAccessingSecurityScopedResource()
            defer { if scoped { f.stopAccessingSecurityScopedResource() } }
            let r = FolderScan.scan(f, sourceId: "import")
            await MainActor.run {
                let present = Set(((try? FileManager.default.contentsOfDirectory(atPath: Engine.gamesDir.path)) ?? []).map { $0.lowercased() })
                self.files = r.files
                self.chosen = Set(r.files.filter { !present.contains($0.name.lowercased()) }.map(\.id))
                self.note = r.failed ? String(localized: "dossier illisible (le serveur ou le service est-il joignable ?)") : r.note
                self.loading = false
            }
        }
    }
}

struct FolderImportSheet: View {
    @ObservedObject var model: FolderImportModel
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var consoleFocus: ConsoleFocusCoordinator
    @Environment(\.dismiss) private var dismiss

    private var chosenFiles: [RemoteFile] { model.files.filter { model.chosen.contains($0.id) } }

    var body: some View {
        Group {
            if model.submitted { importStatus } else { selection }
        }
        .background(Theme.sheet.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(model.submitted && model.result == nil)
        .consoleSheetHost(layer: .utilitySheet, onClose: close)
        .onChange(of: model.loading, initial: true) { _, loading in
            guard !loading, !model.submitted else { return }
            consoleFocus.focusedID = model.chosen.isEmpty ? "util.all" : "util.add"
        }
        .onChange(of: model.submitted) { _, _ in consoleFocus.focusedID = "util.close" }
    }

    private func close() {
        model.backgrounded = model.submitted && model.result == nil
        dismiss()
    }

    private func submit() {
        guard !model.submitted, sources.importState == nil, !model.chosen.isEmpty else { return }
        model.submitted = true
        sources.importFiles(chosenFiles, from: model.folder) { [model, sources] msg in
            if model.backgrounded { sources.folderReceipt = msg }
            model.result = msg
        }
    }

    private func toggleAll() {
        model.chosen = model.chosen.count == model.files.count ? [] : Set(model.files.map(\.id))
    }

    private var importStatus: some View {
        VStack(spacing: 18) {
            Text("Ajout depuis un dossier").font(Theme.display(22, .bold))
            if let result = model.result {
                ScrollView {
                    Text(verbatim: result).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                Button("Fermer", action: close).buttonStyle(.glassProminent)
                    .consoleTarget("util.close", layer: .utilitySheet, action: close)
            } else {
                Spacer()
                if let state = sources.importState {
                    Text(verbatim: state.phase).lineLimit(3)
                    ProgressView(value: state.fraction)
                    Text(verbatim: "\(byteText(state.done)) / \(byteText(state.total))")
                } else { ProgressView() }
                Spacer()
                Button("Annuler", role: .destructive) {
                    model.cancelling = true
                    sources.cancelImport()
                }.disabled(model.cancelling)
                Button("Fermer", action: close)
                    .consoleTarget("util.close", layer: .utilitySheet, action: close)
            }
        }
        .padding(24).foregroundStyle(Theme.text).tint(Theme.accent)
    }

    private var selection: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Annuler") { dismiss() }.foregroundStyle(Theme.muted)
                    .consoleTarget("util.back", layer: .utilitySheet, action: close)
                Spacer()
                Button(model.chosen.count == model.files.count ? "Tout décocher" : "Tout cocher") {
                    toggleAll()
                }.foregroundStyle(Theme.accent)
                    .consoleTarget("util.all", layer: .utilitySheet, action: toggleAll)
            }
            .padding(16)
            VStack(alignment: .leading, spacing: 4) {
                Text("Ajouter depuis un dossier").font(Theme.display(22, .bold)).foregroundStyle(Theme.text)
                Text(verbatim: "\(model.folder.lastPathComponent) · " + (model.files.count == 1 ? String(localized: "1 fichier de jeu") : String(localized: "\(model.files.count) fichiers de jeu"))).font(Theme.body(13)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 10)
            if model.loading {
                ProgressView().tint(Theme.accent).frame(maxHeight: .infinity)
            } else if model.files.isEmpty && model.note != nil {
                Spacer()
            } else if model.files.isEmpty {
                Text("Aucun fichier de jeu : ce dossier ne contient ni .nsp, .xci, .nsz ou .nup, ni à sa racine ni un dossier plus bas.")
                    .font(Theme.body(14)).foregroundStyle(Theme.muted).padding(20).frame(maxHeight: .infinity, alignment: .top)
            } else {
                ScrollViewReader { proxy in
                List {
                    ForEach(model.files) { f in
                        Button { toggle(f) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: model.chosen.contains(f.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(model.chosen.contains(f.id) ? Theme.accent : Theme.dim).font(Theme.display(20, .regular))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(f.name).font(Theme.body(14)).foregroundStyle(Theme.text).lineLimit(2)
                                    Text(detail(f)).font(Theme.body(12)).foregroundStyle(Theme.muted)
                                }
                            }
                        }
                        .buttonStyle(.plain).listRowBackground(Theme.surface)
                        .consoleTarget("util.file.\(f.id)", layer: .utilitySheet, radius: 5) { toggle(f) }
                    }
                }
                .scrollContentBackground(.hidden)
                .onChange(of: consoleFocus.focusedID) { _, id in
                    guard consoleFocus.focusVisible, let id, id.hasPrefix("util.file.") else { return }
                    proxy.scrollTo(id)
                }
                }
            }
            VStack(spacing: 10) {
                Text(summary).font(Theme.body(12)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                if let note = model.note { Text(note).font(Theme.body(12)).foregroundStyle(Theme.warn).multilineTextAlignment(.center) }
                if let active = sources.importState {
                    Text(verbatim: active.phase).font(Theme.body(13)).foregroundStyle(Theme.warn)
                    ProgressView(value: active.fraction)
                }
                Button(action: submit) {
                    Label {
                        if model.chosen.isEmpty { Text("Ajouter") } else { Text("Ajouter \(model.chosen.count)") }
                    } icon: { Image(systemName: "plus") }
                        .font(Theme.body(16, .semibold)).foregroundStyle(Theme.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.glassProminent).tint(Theme.deepAccent)
                .disabled(model.chosen.isEmpty || sources.importState != nil || model.submitted)
                .consoleTarget("util.add", layer: .utilitySheet, enabled: !model.chosen.isEmpty && sources.importState == nil, radius: 24, action: submit)
            }
            .padding(16)
        }
    }

    private func toggle(_ f: RemoteFile) {
        if model.chosen.contains(f.id) { model.chosen.remove(f.id) }
        else {
            for o in model.files where o.id != f.id && o.name.lowercased() == f.name.lowercased() { model.chosen.remove(o.id) }
            model.chosen.insert(f.id)
        }
    }

    private func detail(_ f: RemoteFile) -> String {
        let here = FileManager.default.fileExists(atPath: Engine.gamesDir.appendingPathComponent(f.name).path)
        var s = f.placeholder ? String(localized: "Dans iCloud, pas encore téléchargé") : (here ? String(localized: "Déjà dans la bibliothèque") : byteText(f.size))
        let sub = (f.remote as NSString).deletingLastPathComponent
        if !sub.isEmpty { s += " · " + sub }
        return s
    }

    private var summary: String {
        if model.chosen.isEmpty { return String(localized: "Rien de coché.") }
        let total = chosenFiles.reduce(Int64(0)) { $0 + $1.size }
        if model.chosen.count == 1 { return String(localized: "1 coché · \(byteText(total)). Cloné, pas copié, quand il est sur le stockage de cet \(DeviceCompat.deviceWord).") }
        return String(localized: "\(model.chosen.count) cochés · \(byteText(total)). Cloné, pas copié, quand ils sont sur le stockage de cet \(DeviceCompat.deviceWord).")
    }
}
