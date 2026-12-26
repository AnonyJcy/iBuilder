import MessageUI
import SwiftUI
import UniformTypeIdentifiers

/// Réglages tab, in the reference app's order: four tiles, the storage bar, the BUILD group, SOURCES,
/// DIAGNOSTICS, a footer.  Everything the previous Réglages held (storage, signature, profils en ligne, the
/// Memoryless card, the saves, the certificate import) is the « Avancé » row.
struct SettingsHome: View {
    var isActive: Bool = true
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var chain: ChainRunner
    @EnvironmentObject private var sources: SourceStore
    @EnvironmentObject private var shelf: Shelf
    @EnvironmentObject private var consoleFocus: ConsoleFocusCoordinator
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var optimizeRequest = StorageOptimizeRequest.shared
    @ObservedObject private var prep = ShaderPrep.shared
    @State private var page: String?
    // State initializers run whenever SwiftUI constructs a view, including for inactive tabs.
    // Load the saved choices together on activation rather than stat the TSV for every row.
    @State private var parallel = true
    @State private var lowPerf = false
    @State private var optimized = false
    @State private var fast = false
    @State private var gentleBg = false
    @State private var keepCache = false
    @State private var adaptiveThermal = false
    @State private var fastBootMode = AppSettings.fastBootDefault
    @State private var sharingLogs = false
    @State private var minify = false
    @State private var shaderCarve = false
    @State private var fp16Relax = false
    @State private var structDedup = false
    @State private var glCapture = false
    @State private var gameHUD = false
    @State private var pipelinedPrep = false
    @State private var autoOvernightPrep = false
    @State private var singleFileCas = true
    @State private var airEmit = true
    @State private var autoShaderPrep = true
    @State private var appleTurbo = false
    @State private var mirrorEnabled = false
    @State private var mirrorURL = ""
    @State private var autoSaveSourceId = ""
    @State private var shaderSyncSourceId = ""
    @State private var prefsOpen = false
    @State private var shaderSettingsOpen = false
    @State private var buildAdvancedOpen = false
    @State private var buildExperimentalOpen = false
    @State private var logsOpen = false
    @State private var notify = UIPrefs.notifyOnBuildEnd
    @State private var impactBadges = true
    @State private var quitClosesApp = UIPrefs.quitClosesApp
    @AppStorage(UIPrefs.consolePadHapticsKey) private var padHaptics = true
    @State private var storage = StorageBar()
    @State private var reloadGen: UInt64 = 0
    @State private var storageTask: Task<Void, Never>?
    /// the app language chosen in the « Langue » row (nil: « Système »), and whether the running app still shows another one
    @State private var identity = -1
    @State private var identityGeneration = 0
    @State private var confirmClear = false
    @State private var shaderCache: Int64 = 0
    @State private var cacheLimitGiB = "4"
    @State private var pruningCache = false
    @State private var confirmShow = false
    @State private var shareURL: URL?
    @State private var airMailPayload: AirReportStore.Payload?
    @State private var buildingAirReport = false
    @State private var note = ""
    @State private var notifyDenied = false
    @State private var logsMessage: String?
    /// what is typed in the search field: the matching rows of the whole screen, in one list
    @State private var query = ""
    @State private var queryWords: [String] = []
    @State private var keepFocusTargets = false
    @State private var matchCount = 0
    @State private var showCompatible = false
    /// the card of the « Avancé » sheet to open on (its `.id`), nil: its top
    @State private var advancedSection: String?
    @State private var wideTiles = false

    private var canMeasureStorage: Bool {
        isActive && scenePhase == .active && shelf.playing == nil && page == nil && !showAdvanced
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Color.clear.frame(height: 0).id("settings.top")
                    if consoleFocus.showsHints || !consoleFocus.controllers.isEmpty {
                        AnyView(ConsoleFormHints(shortcut: Text("Cadence de build")))
                    }
                    if SigningInspector.current.hasMismatch || SigningInspector.current.isWildcard {
                        Banner(text: "Profil décalé : le sélecteur copie au lieu d'ouvrir sur place", level: .warn, symbol: "exclamationmark.triangle.fill") {
                            GamesFolder.shared.openInFiles()
                        }
                    }
                    // `AnyView`, here and in `found`: the nested type of the whole screen took more than the 1 MB stack an iPhone gives the main
                    // thread (the simulator gives 8 MB), so the app crashed at launch in the Swift runtime. Keep each section erased.
                    if searching {
                        AnyView(searchResults)
                    } else {
                        AnyView(tiles)
                        AnyView(storageCard)
                        AnyView(GlobalPresetCard())
                        AnyView(GroupCard { StartupWarmupPicker().padding(16) })
                        AnyView(settingsSections)
                    }
                    Text("Tes propres jeux et clés uniquement. Rien n'est inclus ni envoyé, sauf les sources NAS/iCloud que tu actives.")
                        .font(Theme.body(12)).foregroundStyle(Theme.dim)
                    AnyView(aboutBrandCard)
                    if !note.isEmpty { Text(note).font(Theme.body(12)).foregroundStyle(Theme.ok) }
                }
                .padding(.horizontal, Theme.inset).padding(.top, 8).padding(.bottom, 24)
                .frame(maxWidth: wideTiles ? 1080 : 700).frame(maxWidth: .infinity)
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 940 } action: { wideTiles = $0 }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .onChange(of: consoleFocus.focusedID) { _, id in
                guard isActive, page == nil, consoleFocus.focusVisible, let id, id.hasPrefix("set.") else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    if id == "set.tile.keys" || id == "set.tile.cert" {
                        proxy.scrollTo("settings.top", anchor: .top)
                    } else { proxy.scrollTo(id) }
                }
            }
            }
            .background(Theme.ground.ignoresSafeArea())
            .preferredColorScheme(.dark)
            // Inside the stack, not only around it: the NavigationStack is hosted by UIKit and an
            // `.accessibilityHidden` set outside it does not reach its content, so VoiceOver read this tab
            // from under Bibliothèque/Build (the tabs stay mounted, RootView).
            .accessibilityHidden(!isActive)
            .navigationTitle("Réglages")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: Binding(get: { query }, set: { value in
                query = value
                queryWords = SettingsSearchLogic.words(value)
            }), prompt: Text(verbatim: ConsoleStrings.searchSettings))
            .navigationDestination(item: $page) { p in
                Group {
                    switch p {
                    case "sources": SourcesPage()
                    case "cles": KeysPage()
                    case "stockage": StoragePage()
                    case "labo": EngineLabView()
                    case "pourquoi": WhyView()
                    default: EmptyView()
                    }
                }
                .accessibilityHidden(!isActive) // a pushed page too (same reason as above)
            }
        }
        .onChange(of: isActive, initial: true) { _, active in
            consoleFocus.settingsDetailActive = active && page != nil
            if active {
                consoleFocus.onGlobalBack = {
                    if page != nil {
                        page = nil
                    } else {
                        AppActions.events.send(.tab(.library))
                    }
                }
            }
        }
        .onChange(of: page) { _, next in
            if isActive { consoleFocus.settingsDetailActive = next != nil }
        }
        .onChange(of: consoleFocus.needsSpatialTargets, initial: true) { _, needed in
            if needed && !keepFocusTargets { keepFocusTargets = true }
        }
        .task(id: isActive) { if isActive { reload() } }
        .task(id: canMeasureStorage) {
            if canMeasureStorage { refreshStorage() } else { storageTask?.cancel() }
        }
        .onDisappear { storageTask?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .identityDidChange)) { _ in
            identityGeneration &+= 1
            if isActive { reload() }
        }
        .onChange(of: showAdvanced) { _, shown in if !shown { advancedSection = nil; if isActive { reload() } } }
        .onChange(of: optimizeRequest.pending, initial: true) { _, asked in if asked { openAdvanced("stockage") } }
        .onChange(of: chain.runEndCount) { _, _ in
            if isActive { reload(); refreshStorage() }
        }
        .onChange(of: library.freeBytes) { _, _ in if canMeasureStorage { refreshStorage() } }
        .onChange(of: sources.sources) { _, _ in validateAutoSaveTarget() }
        .onChange(of: shelf.settingsPage) { _, p in if let p { page = p; shelf.settingsPage = nil } }
        .task { if let p = shelf.settingsPage { page = p; shelf.settingsPage = nil } }
        .sheet(isPresented: $showAdvanced) {
            ToolsSheet { SettingsView(openAt: advancedSection).environmentObject(library) }
                .consoleSheetHost(layer: .utilitySheet) { showAdvanced = false }
        }
        .sheet(isPresented: $showLog) { BuildLogSheet().environmentObject(chain).consoleSheetHost(layer: .utilitySheet) { showLog = false } }
        .sheet(isPresented: $showCompatible) { CompatibleGamesView().environmentObject(library).environmentObject(chain) }
        .sheet(item: $shareURL) { ShareSheet(url: $0) }
        .sheet(item: $airMailPayload) { MailComposerSheet(payload: $0) }
        .alert("Vider le cache de shaders ?", isPresented: $confirmClear) {
            Button("Vider", role: .destructive) {
                // the state may have changed while the confirmation was up
                guard !busy else {
                    note = String(localized: "Un build, un jeu ou une préparation de shaders est en cours : rien n'est vidé.")
                    return
                }
                // off the main thread, the size shown on the tile (not walked again)
                Task { let n = await Storage.clearShaderCache(bytes: shaderCache); note = String(localized: "Cache libéré : \(byteText(n))"); refreshStorage() }
            }
            Button("Annuler", role: .cancel) {}
        } message: { Text("Libère \(byteText(shaderCache)). Les jeux déjà construits gardent leurs shaders ; les prochains builds retraduisent chaque shader.") }
        .alert("Remontrer les jeux masqués ?", isPresented: $confirmShow) {
            Button("Les remontrer") { shelf.showHidden() }
            Button("Annuler", role: .cancel) {}
        }
    }

    // A touch scroll only needs visible cards. Spatial navigation needs the whole form's anchors,
    // including off-screen section shortcuts. Keep them after the first controller/keyboard input.
    @ViewBuilder private var settingsSections: some View {
        if keepFocusTargets || consoleFocus.needsSpatialTargets {
            VStack(alignment: .leading, spacing: 16) { sectionCards }
        } else {
            LazyVStack(alignment: .leading, spacing: 16) { sectionCards }
        }
    }

    @ViewBuilder private var sectionCards: some View {
        DeferredSettingsCard { AnyView(preferencesCard) }
        DeferredSettingsCard { AnyView(buildGroup) }
        DeferredSettingsCard { AnyView(sourcesCard) }
        DeferredSettingsCard { AnyView(diagnostics) }
    }

    /// Same rule as the storage page (G-1.27): a build, a game or a shader preparation reads the shader cache, so it is not emptied under them.
    private var busy: Bool { prep.busyElsewhere || prep.current != nil || prep.clearing || RunJournal.running }
    private var hasActiveExperiment: Bool {
        appleTurbo || optimized || pipelinedPrep || shaderCarve || fp16Relax || structDedup || glCapture
    }
    @State private var showAdvanced = false
    @State private var showLog = false

    // MARK: Tiles

    private var tiles: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
        return LazyVGrid(columns: cols, spacing: 12) {
            tile(String(localized: "Clés"), "key.fill", library.keysPresent ? String(localized: "Importées") : String(localized: "Manquantes"), library.keysPresent ? Theme.ok : Theme.error,
                 library.keysPresent ? String(localized: "prod.keys, sur cet \(DeviceCompat.deviceWord) seulement") : String(localized: "Touche pour importer ton prod.keys")) { page = "cles" }
                .consoleTarget("set.tile.keys", layer: .settings, radius: 16) { page = "cles" }
            let _ = identityGeneration
            let profileWarn = SigningInspector.current.isExpired || SigningInspector.current.isExpiringSoon
            let certEval = CertTeamCheck.evaluate(identityPresent: identity == 1, metadata: CertTeamCheck.loadMetadata())
            let certTone: Color = (certEval.health.isProblem || profileWarn) ? Theme.warn : (certEval.health.isHealthy ? Theme.ok : Theme.muted)
            let certValue: String = {
                guard identity == 1 else { return identityText }
                switch certEval.health {
                case .expired: return String(localized: "Expiré")
                case .wrongTeam: return String(localized: "Mauvaise équipe")
                case .distribution: return String(localized: "Distribution")
                case .valid, .presentUnknown, .missing: return identityText
                }
            }()
            let certNote: String = {
                if certEval.health.isProblem {
                    return certEval.label
                }
                if let exp = SigningInspector.current.expirationSummary, profileWarn {
                    return String(localized: "Profil : \(exp)")
                }
                return identity == 1 ? String(localized: "Pour jouer dans Switch Play") : String(localized: "Utile seulement pour jouer dans Switch Play : sans lui, un build s'exporte")
            }()
            tile(String(localized: "Certificat"), "checkmark.seal.fill", certValue, certTone,
                 certNote) { page = "cles" }
                .consoleTarget("set.tile.cert", layer: .settings, radius: 16) { page = "cles" }
        }
    }

    private var aboutBrandCard: some View {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.7"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return GroupCard {
            HStack(spacing: 14) {
                if let img = UIImage(named: "BrandMark") {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: ConsoleStrings.brandName)
                        .font(Theme.display(17, .bold))
                        .foregroundStyle(Theme.text)
                    Text(verbatim: "v\(short) (\(build))")
                        .font(Theme.body(12, .medium))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                    Text(verbatim: ConsoleStrings.upstreamCredit)
                        .font(Theme.body(11))
                        .foregroundStyle(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
        }
    }

    private var preferencesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: Text(verbatim: ConsoleStrings.preferences))
            GroupCard { preferenceRows }
        }
    }

    @ViewBuilder private var preferenceRows: some View {
        foundText([ConsoleStrings.controllers, "手柄", "控制器", "controller", "gamepad", "manettes"]) {
                Button { consoleFocus.openControllers() } label: {
                    ListRow(
                        title: Text(verbatim: ConsoleStrings.controllers),
                        value: Text(verbatim: "\(consoleFocus.controllers.count) \(ConsoleStrings.connectedLabel)"),
                        symbol: "gamecontroller.fill"
                    )
                }
                .buttonStyle(.plain)
                .consoleTarget("set.console.controllers", layer: .settings, radius: 14) {
                    consoleFocus.openControllers()
                }
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            separator
            foundText([ConsoleStrings.consoleLayout, ConsoleStrings.classicLayout, "3D Cover Flow", "封面流", "layout"]) {
                    let on = UIPrefs.consoleHome
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            UIPrefs.consoleHome = !on
                            shelf.prefsVersion &+= 1
                        }
                    } label: {
                        ListRow(
                            title: Text(verbatim: ConsoleStrings.consoleLayout),
                            value: Text(verbatim: on ? "3D Cover Flow" : ConsoleStrings.classicLayout),
                            symbol: "square.stack.3d.forward.dottedline",
                            chevron: false
                        )
                    }
                    .buttonStyle(.plain)
                    .consoleTarget("set.console.layout", layer: .settings, radius: 14) {
                        withAnimation(.snappy(duration: 0.2)) {
                            UIPrefs.consoleHome.toggle()
                            shelf.prefsVersion &+= 1
                        }
                    }
            }
        }
        if !searching {
            separator
            SettingsFoldButton(
                title: ConsoleStrings.morePreferences,
                hint: ConsoleStrings.preferencesHint,
                symbol: "slider.horizontal.3",
                target: "set.prefs",
                expanded: $prefsOpen
            )
        }
        if prefsOpen || searching {
            separator
            found("Langue", "La langue de l'app ; « Système » suit celle de l'\(DeviceCompat.deviceWord).", names: ["Language", "语言"]) {
                AppLanguageRow()
            }
            separator
            foundText([ConsoleStrings.padHaptics, ConsoleStrings.padHapticsNote, "震动", "haptics", "vibrations"]) {
                HStack(spacing: 12) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: ConsoleStrings.padHaptics)
                            .font(Theme.body(15, .medium))
                            .foregroundStyle(Theme.text)
                        Text(verbatim: ConsoleStrings.padHapticsNote)
                            .font(Theme.body(12))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Toggle("", isOn: Binding(
                        get: { padHaptics },
                        set: { on in
                            padHaptics = on
                            UIPrefs.consolePadHaptics = on
                            if on { consoleFocus.playFeedback(.confirm, source: .controller(.xbox)) }
                        }
                    ))
                    .labelsHidden()
                    .tint(Theme.accent)
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
                .consoleTarget("set.console.haptics", layer: .settings, radius: 14) {
                    padHaptics.toggle()
                    UIPrefs.consolePadHaptics = padHaptics
                    if padHaptics { consoleFocus.playFeedback(.confirm) }
                }
            }
            separator
            switchRow("Barre de diagnostic en jeu", "La barre en haut de l'écran pendant la partie : temps GPU, thermique, chemin MetalFX et état de CoolBoost. Éteinte par défaut. En jeu : le petit bouton en haut de l'écran, « Image », puis « Compteur à l'écran » choisit entre rien, FPS et cette barre.", $gameHUD, names: ["HUD", "FPS", "GPU", "性能"]) { AppSettings.set("game_hud", bool: $0) }
            separator
            switchRow("Fermer l'app en quittant un jeu", "Désactivé : Quitter arrête le jeu et te ramène dans Switch Play (rouvrir l'app pour lancer un autre jeu). Activé : Quitter ferme l'app, comme avant.", $quitClosesApp, names: ["退出", "quit"]) { UIPrefs.quitClosesApp = $0 }
            separator
            switchRow("Me prévenir à la fin d'un build", "Une notification quand un build ou la file se termine. iOS demande l'autorisation la première fois.", $notify, names: ["通知", "notification"]) { on in
                if on { BuildQueue.requestPermission { ok in notify = ok; UIPrefs.notifyOnBuildEnd = ok; notifyDenied = !ok } } else { UIPrefs.notifyOnBuildEnd = false; notifyDenied = false }
            }
            if notifyDenied, !searching {
                // iOS asks only once: after a refusal only its Settings can turn notifications back on
                VStack(alignment: .leading, spacing: 6) {
                    Text(BuildQueue.permissionDeniedMessage).font(Theme.body(12)).foregroundStyle(Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(String(localized: "Ouvrir les Réglages")) { BuildQueue.openSystemSettings() }
                        .font(Theme.body(13, .medium)).foregroundStyle(Theme.accent)
                }
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
            separator
            switchRow("Estimations d'impact des réglages", "Sur la fiche d'un jeu, trois pastilles (images par seconde, chauffe, mémoire) estiment l'effet de ses réglages. Ce sont des ordres de grandeur, pas des mesures.", $impactBadges) { AppSettings.set("perf_impact_badges", bool: $0) }
        }
    }

    /// The certificate tile's value, from the status `gameapp_identity_status` gave (1 in the Keychain, 0 not imported, else unreadable).
    private var identityText: String {
        identity == 1 ? String(localized: "Dans le Keychain") : identity == 0 ? String(localized: "Non importé") : identity < 0 ? "—" : String(localized: "Illisible")
    }

    /// The four strings are already localized (or data): shown as they are.
    private func tile(_ head: String, _ symbol: String, _ value: String, _ tone: Color, _ note: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(tone)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(tone.opacity(0.16)))
                    Text(verbatim: head.uppercased())
                        .font(Theme.body(11, .semibold))
                        .tracking(0.6)
                        .foregroundStyle(Theme.muted)
                    Spacer(minLength: 0)
                }
                Text(verbatim: value).font(Theme.display(18, .bold)).foregroundStyle(tone)
                Text(verbatim: note).font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                            .strokeBorder(tone.opacity(0.24), lineWidth: 1)
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Storage

    struct StorageBar {
        var games: Int64 = 0, builds: Int64 = 0, shaders: Int64 = 0, apps: Int64 = 0, free: Int64 = 0, total: Int64 = 0
    }

    private var storageCard: some View {
        Button { page = "stockage" } label: {
            Theme.card(VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Stockage").font(Theme.body(13, .semibold)).foregroundStyle(Theme.text)
                    Spacer()
                    HStack(spacing: 4) {
                        Text(storage.total > 0 ? "\(byteText(storage.free)) libres sur \(byteText(storage.total))" : "\(byteText(library.freeBytes)) libres")
                            .font(Theme.body(12, .semibold)).foregroundStyle(Theme.muted)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.dim)
                    }
                }
                GeometryReader { g in
                    let total = Double(max(storage.total, 1))
                    let parts: [(Int64, Color)] = [(storage.games, Theme.accent), (storage.builds, Theme.ok), (storage.shaders, Theme.text.opacity(0.6)),
                                                   (storage.apps, Theme.text.opacity(0.34)), (storage.free, Color.white.opacity(0.16))]
                    HStack(spacing: 2) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                            if p.0 > 0 { RoundedRectangle(cornerRadius: 2).fill(p.1).frame(width: max(3, g.size.width * Double(p.0) / total)) }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .frame(height: 8)
                FlowLegend(items: [(String(localized: "Jeux"), byteText(storage.games), Theme.accent), (String(localized: "Builds"), byteText(storage.builds), Theme.ok),
                                   (String(localized: "Shaders"), byteText(storage.shaders), Theme.text.opacity(0.6))]
                           + (storage.apps > 0 ? [(String(localized: "Exports"), byteText(storage.apps), Theme.text.opacity(0.34))] : [])
                           + [(String(localized: "Libre"), byteText(storage.free), Color.white.opacity(0.4))])
            })
        }
        .buttonStyle(.plain)
        .consoleTarget("set.storage", layer: .settings, radius: 16) { page = "stockage" }
    }

    // MARK: Build group

    private var buildGroup: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Moteur de Build")
            GroupCard { buildRows }
        }
    }

    @ViewBuilder private var buildRows: some View {
        let curPace = buildPaceSelection.wrappedValue
        found("Cadence de build", "Doux : une tâche sur les cœurs éco, continue en arrière-plan. Équilibré : tous les cœurs (recommandé). Rapide : priorité haute (plus chaud).") {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Cadence de build").font(Theme.body(14, .medium)).foregroundStyle(Theme.text)
                    InfoHintButton(
                        title: "Cadence de build",
                        message: "Doux : une tâche sur les cœurs éco, continue en arrière-plan. Équilibré : tous les cœurs (recommandé). Rapide : priorité haute (plus chaud)."
                    )
                }
                HStack(spacing: 8) {
                    ForEach([
                        ("gentle", "wind", String(localized: "Doux")),
                        ("balanced", "scalemass", String(localized: "Équilibré")),
                        ("fast", "bolt.fill", String(localized: "Rapide")),
                    ], id: \.0) { key, symbol, label in
                        let on = curPace == key
                        Button { buildPaceSelection.wrappedValue = key } label: {
                            VStack(spacing: 5) {
                                Image(systemName: symbol)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(on ? Theme.accent : Theme.muted)
                                HStack(spacing: 3) {
                                    Text(label)
                                        .font(Theme.body(12, .semibold))
                                        .foregroundStyle(on ? Theme.text : Theme.muted)
                                    if on {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(Theme.accent)
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(on ? Theme.accent.opacity(0.14) : Theme.ground)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(on ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: 1)
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                        .consoleTarget("set.pace.\(key)", layer: .settings) { buildPaceSelection.wrappedValue = key }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        separator
        found("Cache de shaders : \(byteText(shaderCache))", names: ["cache", "缓存", "着色器", "shader"]) {
            HStack {
                Text("Cache de shaders : \(byteText(shaderCache))").font(Theme.display(16, .medium)).foregroundStyle(Theme.text)
                Spacer()
                Button("Vider") { confirmClear = true }
                    .font(Theme.body(13, .semibold))
                    .buttonStyle(.glass)
                    .buttonBorderShape(.capsule)
                    .disabled(shaderCache == 0 || busy)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        separator
        if !searching {
            SettingsFoldButton(
                title: ConsoleStrings.shaderSettings,
                hint: ConsoleStrings.shaderSettingsHint,
                symbol: "sparkles.rectangle.stack",
                target: "set.shaders.fold",
                expanded: $shaderSettingsOpen
            )
        }
        if shaderSettingsOpen || searching {
            separator
            found("Shaders construits avant le premier lancement", "« Tous » prépare tout le jeu : le build est plus long et prend plus de place. « Essentiels » va plus vite : les autres shaders sont traduits pendant la partie, avec de courtes pauses, et le build d'après complète la bibliothèque. S'applique au prochain build.") {
                VStack(alignment: .leading, spacing: 6) {
                    Segmented(label: "Shaders construits avant le premier lancement",
                              caption: "« Tous » prépare tout le jeu : le build est plus long et prend plus de place. « Essentiels » va plus vite : les autres shaders sont traduits pendant la partie, avec de courtes pauses, et le build d'après complète la bibliothèque. S'applique au prochain build.",
                              options: [("off", "Tous"), ("seen", "Essentiels"), ("no_effects", "Sans effets")],
                              selection: Binding(get: { fastBootMode }, set: { fastBootMode = $0; AppSettings.set("fast_boot_shaders", string: $0) }), consoleID: "set.shaders")
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            separator
            switchRow("Compilateur AIR automatique", "Compile chaque shader compatible en binaire AIR (.metallib) et bascule automatiquement en .metal sur les autres. Plus rapide au lancement et sans compilation en jeu.", $airEmit) { AppSettings.set("shader_air_emit", bool: $0) }
            separator
            switchRow("Préparer les shaders .metal après le build", "Si le compilateur AIR n'a pas pu tout couvrir, prépare automatiquement le reliquat .metal en arrière-plan dès la fin du build.", $autoShaderPrep) { AppSettings.set("auto_shader_prep", bool: $0) }
            separator
            switchRow("Garder le cache de traduction", "Un rebuild réutilise les shaders déjà traduits au lieu de tout retraduire (Ocarina sur Mac : 1 042 s → 41 s). Occupe jusqu'à 4 Go, les plus anciens sont retirés d'abord. Désactivé, il est quand même gardé si « Shaders construits avant le premier lancement » n'est pas sur « Tous ».", $keepCache) { AppSettings.set("shader_cache_keep", bool: $0) }
            separator
            foundText([ConsoleStrings.shaderCacheCapTitle, ConsoleStrings.shaderCacheCapHint, "shadercache", "上限", "limit", "4 GB", "2 GB", "1 GB", "512 MB"]) {
                let limitBytes = Self.cacheLimitBytes(for: cacheLimitGiB)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Text(verbatim: ConsoleStrings.shaderCacheCapTitle)
                            .font(Theme.body(14, .medium))
                            .foregroundStyle(Theme.text)
                        Spacer(minLength: 4)
                        if shaderCache > Int64(limitBytes) {
                            Button(ConsoleStrings.shaderCachePruneNow) { pruneShaderCacheToLimit() }
                                .font(Theme.body(12, .semibold))
                                .buttonStyle(.glass)
                                .buttonBorderShape(.capsule)
                                .disabled(busy || pruningCache)
                        }
                    }
                    HStack(spacing: 8) {
                        ForEach([
                            ("0.5", "512 MB"),
                            ("1", "1 GB"),
                            ("2", "2 GB"),
                            ("4", "4 GB"),
                        ], id: \.0) { raw, label in
                            let on = cacheLimitGiB == raw
                            Button {
                                cacheLimitGiB = raw
                                AppSettings.set("shader_cache_gib", string: raw)
                            } label: {
                                Text(verbatim: label)
                                    .font(Theme.body(12, .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(on ? Theme.text : Theme.muted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(on ? Theme.accent.opacity(0.14) : Theme.ground)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                    .strokeBorder(on ? Theme.accent.opacity(0.7) : Theme.line, lineWidth: 1)
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .consoleTarget("set.cachecap.\(raw)", layer: .settings) {
                                cacheLimitGiB = raw
                                AppSettings.set("shader_cache_gib", string: raw)
                            }
                        }
                    }
                    Text(verbatim: ConsoleStrings.shaderCacheCapHint)
                        .font(Theme.body(11))
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
            separator
            switchRow("Pré-chauffe nocturne sur chargeur", "Après un build, prépare les shaders restants quand l'\(DeviceCompat.deviceWord) est branché et n'est pas chaud, le plus souvent la nuit.", $autoOvernightPrep) { AppSettings.set("auto_overnight_prep", bool: $0) }
            separator
            // the shared ranges of identical files are not part of this: every build makes them (`shaderpack::lib_dedup_wanted`), and unlike this they translate nothing again
            switchRow("Réduire la taille des shaders", "Allège le code des shaders : plus de shaders tiennent dans le cache de Metal. S'applique au prochain build, qui traduit de nouveau tous les shaders.", $minify) { AppSettings.set("shader_minify", bool: $0) }
            separator
            switchRow("Cache de traduction en deux fichiers", "Au lieu d'environ 42 000 petits fichiers : les scans d'iOS sont plus rapides. S'applique au prochain build.", $singleFileCas) { AppSettings.set("shader_single_file_cas", bool: $0) }
        }
        separator
        if !searching {
            SettingsFoldButton(
                title: ConsoleStrings.advancedBuild,
                hint: hasActiveExperiment ? ConsoleStrings.experimentsEnabled : ConsoleStrings.buildHint,
                symbol: "wrench.and.screwdriver",
                target: "set.advanced",
                warning: hasActiveExperiment,
                expanded: $buildAdvancedOpen
            )
            .accessibilityIdentifier("settings-build-advanced")
        }
        if buildAdvancedOpen || searching {
            separator
            found("Appliquer les réglages recommandés") {
                Button { applyRecommendedBuildSettings() } label: {
                    ListRow(title: "Appliquer les réglages recommandés", symbol: "wand.and.stars", chevron: false,
                            caption: "Cadence équilibrée, cache conservé et gouverneur thermique activés ; options expérimentales coupées.")
                }.buttonStyle(.plain)
                    .consoleTarget("set.recommended", layer: .settings) { applyRecommendedBuildSettings() }
            }
            separator
            switchRow("Gouverneur thermique", "Ralentit le build dès que l'\(DeviceCompat.deviceWord) chauffe (moins de tâches, petites pauses) au lieu de rester à pleine vitesse. Activé ou non, le build attend si l'\(DeviceCompat.deviceWord) devient critique. S'applique au prochain build.", $adaptiveThermal) { AppSettings.set("adaptive_thermal", bool: $0) }
            separator
            found("Dépôt de packs de shaders (.shaders.tar)") { mirrorRow }
            separator
            if !searching {
                Button { withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { buildExperimentalOpen.toggle() } } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Expérimental (build)").font(Theme.display(16, .medium)).foregroundStyle(Theme.warn)
                            Text("Turbo Apple Silicon, traducteur optimisé").font(Theme.body(12)).foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: buildExperimentalOpen ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("settings-build-experimental")
                .consoleTarget("set.experimental", layer: .settings) { buildExperimentalOpen.toggle() }
            }
            if buildExperimentalOpen || searching {
                separator
                if !searching { Label("Options expérimentales de compilation : peuvent allonger le build ou provoquer des erreurs graphiques.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.body(11, .medium))
                    .foregroundStyle(Theme.warn)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16).padding(.vertical, 10) }
                separator
                switchRow("Turbo Apple Silicon (expérimental)", "Réécrit les boucles atomiques et active aussi la réduction des shaders et la pré-compilation Metal en parallèle. Gain non mesuré. S'applique au prochain build.", $appleTurbo) { on in
                    AppSettings.set("apple_silicon_turbo", bool: on)
                    if on {
                        minify = true
                        pipelinedPrep = true
                        AppSettings.set("shader_minify", bool: true)
                        AppSettings.set("pipelined_metal_prep", bool: true)
                    }
                }
                separator
                switchRow("Traducteur optimisé (expérimental)", "Shaders plus petits et plus rapides, mais un jeu construit avec peut avoir des erreurs graphiques. S'applique au prochain build ; coupe-le et reconstruis si un jeu est abîmé.", $optimized) { AppSettings.set("xlate_optimized", bool: $0) }
                separator
                switchRow("Pré-compilation Metal en parallèle", "Prépare les shaders prioritaires sur le GPU pendant que le CPU traduit le reste. Gain non mesuré.", $pipelinedPrep) { AppSettings.set("pipelined_metal_prep", bool: $0) }
                separator
                switchRow("Recherche générique de shaders (expérimental)", "Automatique par défaut quand le format des shaders d'un jeu n'est pas reconnu. Activer cette option force la recherche octet par octet sur tous les fichiers non ouverts, même pour les formats connus (build plus long). S'applique au prochain build.", $shaderCarve) { AppSettings.set("shader_carve", bool: $0) }
                separator
                switchRow("FP16 des pixel shaders (expérimental)", "Passe en demi-précision (half) les variables de couleur sûres des pixel shaders en .metal : moins de travail GPU. Les shaders compilés en AIR ne changent pas. Peut causer du banding ; coupe-le et reconstruis si un jeu est abîmé. S'applique au prochain build.", $fp16Relax, names: ["FP16", "half"]) { AppSettings.set("shader_fp16_relax", bool: $0) }
                separator
                switchRow("Fusion des shaders identiques (expérimental)", "Un shader identique à un autre, au nommage près, reprend exactement le même texte : moins de compilations Metal en double. S'applique au prochain build.", $structDedup) { AppSettings.set("shader_struct_dedup", bool: $0) }
                separator
                switchRow("Shaders OpenGL gardés d'une session à l'autre (expérimental)", "Les shaders OpenGL qu'un jeu compile en jouant sont gardés, puis traduits au lancement suivant : ce qui manquait à l'écran apparaît dès la session d'après. S'applique au prochain lancement du jeu.", $glCapture) { AppSettings.set("shader_gl_capture", bool: $0) }
            }
        }
    }

    private var buildPaceSelection: Binding<String> {
        Binding(
            get: {
                MergedSettings.BuildPaceMode.read(
                    gentleBg: gentleBg,
                    lowPerf: lowPerf,
                    parallel: parallel,
                    fast: fast
                ).rawValue
            },
            set: { raw in
                guard let mode = MergedSettings.BuildPaceMode(rawValue: raw) else { return }
                let v = MergedSettings.BuildPaceMode.values(for: mode)
                gentleBg = v.gentleBg
                lowPerf = v.lowPerf
                parallel = v.parallel
                fast = v.fast
                AppSettings.set("build_gentle_bg", bool: v.gentleBg)
                AppSettings.set("low_performance", bool: v.lowPerf)
                AppSettings.set("parallel_shaders", bool: v.parallel)
                AppSettings.set("fast_build", bool: v.fast)
                ibuilder_set_gentle_build(v.gentleBg ? 1 : 0)
                ibuilder_set_fast_build(v.fast ? 1 : 0)
            }
        )
    }

    private var mirrorRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(get: { mirrorEnabled }, set: {
                mirrorEnabled = $0
                AppSettings.set("shader_pack_mirror_enabled", bool: $0)
            })) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dépôt de packs de shaders (.shaders.tar)").font(Theme.display(16, .medium)).foregroundStyle(Theme.text)
                    Text("Télécharge un pack déjà traduit depuis ton serveur HTTPS (avec son fichier .sha256, obligatoire) avant de lancer la traduction sur l'\(DeviceCompat.deviceWord).")
                        .font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(Theme.accent)
            if mirrorEnabled {
                TextField("https://exemple.local/shaders/", text: $mirrorURL)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(Theme.text)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ground))
                    .onSubmit { AppSettings.set("shader_pack_mirror_url", string: mirrorURL.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    .onChange(of: mirrorURL) { _, v in
                        guard v != (AppSettings.string("shader_pack_mirror_url") ?? "") else { return }
                        AppSettings.set("shader_pack_mirror_url", string: v.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
            }
        }
        .padding(16)
    }

    private func switchRow(_ title: LocalizedStringKey, _ caption: LocalizedStringKey, _ value: Binding<Bool>, names: [String] = [], line: Int = #line, _ onChange: @escaping (Bool) -> Void) -> some View {
        found(title, caption, names: names) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Text(title).font(Theme.body(15, .medium)).foregroundStyle(Theme.text).accessibilityHidden(true)
                    InfoHintButton(title: title, message: caption)
                }
                Spacer(minLength: 4)
                Toggle(title, isOn: Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0; onChange($0) }))
                    .labelsHidden()
                    .accessibilityLabel(title)
                    .accessibilityHint(caption)
                    .toggleStyle(SwitchToggleStyle(tint: Theme.accent))
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .consoleTarget("set.switch.\(line)", layer: .settings) {
                let next = !value.wrappedValue
                value.wrappedValue = next
                onChange(next)
            }
        }
    }

    // MARK: Search

    private var searching: Bool { !queryWords.isEmpty }

    /// Between two rows of a group; in the results each row brings its own.
    @ViewBuilder private var separator: some View { if !searching { Hairline() } }

    /// A setting of the screen: always there without a search, else only when one of its texts matches.
    /// `names`: proper names it is also looked up by and that are not on its row, the same in every language.
    /// Type-erased, so a list of rows stays a shallow type (see `body`).
    private func found<V: View>(_ title: LocalizedStringKey, _ caption: LocalizedStringKey? = nil, _ more: LocalizedStringKey? = nil,
                                names: [String] = [], @ViewBuilder _ content: () -> V) -> AnyView {
        if !searching {
            return AnyView(content())
        } else if SettingsSearchLogic.matches(words: queryWords, texts: title.searchTexts + (caption?.searchTexts ?? []) + (more?.searchTexts ?? []) + names) {
            return AnyView(VStack(spacing: 0) {
                content()
                Hairline()
            }
            .preference(key: SettingsMatchCount.self, value: 1))
        }
        return AnyView(EmptyView())
    }

    private func foundText<V: View>(_ texts: [String], @ViewBuilder _ content: () -> V) -> AnyView {
        if !searching {
            return AnyView(content())
        } else if SettingsSearchLogic.matches(words: queryWords, texts: texts) {
            return AnyView(VStack(spacing: 0) {
                content()
                Hairline()
            }
            .preference(key: SettingsMatchCount.self, value: 1))
        }
        return AnyView(EmptyView())
    }

    /// A page or a card found by the search: one row that opens it.
    private func place(_ title: LocalizedStringKey, _ value: LocalizedStringKey? = nil, _ symbol: String, names: [String] = [], _ open: @escaping () -> Void) -> some View {
        found(title, value, names: names) {
            Button(action: open) { ListRow(title: title, symbol: symbol, caption: value) }.buttonStyle(.plain)
        }
    }

    private func openAdvanced(_ section: String) { advancedSection = section; showAdvanced = true }

    private var searchResults: some View {
        VStack(alignment: .leading, spacing: 10) {
            GroupCard {
                found("Profil rapide", names: [ConsoleStrings.globalPreset, "CoolBoost", "FPS", "60", "高画质", "高帧"] + GlobalGamePreset.allCases.map { ConsoleStrings.globalTitle($0.rawValue) }) {
                    GlobalPresetCard()
                }
                found("Pré-compilation au lancement", names: ConsoleStrings.warmupSearch) {
                    StartupWarmupPicker().padding(16)
                }
                Group {
                    place("Clés", "Touche pour importer ton prod.keys", "key.fill") { page = "cles" }
                    place("Certificat", "pour jouer dans l'app", "checkmark.seal.fill", names: CertStore.allCases.map(\.name) + ["p12"]) { openAdvanced("certificat") }
                    place("Mémoire étendue", "Ce qu'iOS laisse au jeu", "memorychip.fill") { page = "cles" }
                    place("Adressage étendu", nil, "gauge.with.dots.needle.67percent") { page = "cles" }
                    place("Stockage", "Optimiser le stockage", "internaldrive") { page = "stockage" }
                }
                preferenceRows
                buildRows
                sourceRows
                diagnosticRows
                place("Jeux compatibles", "liste & fiches", "checkmark.seal") { showCompatible = true }
                Group {
                    place("Sauvegardes", "snapshots · Exports", "clock.arrow.circlepath", names: ["saves", "JKSV", "存档", "备份"]) { openAdvanced("sauvegardes") }
                    place("Export IPA", "signature par défaut", "shippingbox") { openAdvanced("export") }
                    place("Accessibilité", nil, "accessibility") { openAdvanced("accessibilite") }
                    place("Profils en ligne", nil, "arrow.down.circle", names: ["GitHub", "token", "令牌", "PAT", "profiles"]) { openAdvanced("profils") }
                    place("Packs de profils", "hors ligne · signés", "shippingbox") { openAdvanced("packs") }
                    place("Moteur", "mise à jour sans IPA", "cpu") { openAdvanced("moteur") }
                    place("Accélérateurs", "ce que le moteur lit", "bolt") { openAdvanced("accel") }
                    place("Signature", nil, "signature") { openAdvanced("signature") }
                    place("Dossier Games", "dépôt direct", "folder", names: ["Games", "游戏目录"]) { openAdvanced("games") }
                    place("Console, Miis & dossiers", "DM_SYSTEM_DIR · Album · SD", "folder.badge.gearshape", names: ["Mii", "sysdata", "SD", "Album"]) { openAdvanced("console") }
                    place("Sync iCloud Drive & Prewarm", "DMSYNC1 · prewarm-filtered-v2", "icloud", names: ["iCloud", "DMSYNC1", "prewarm", "云存档"]) { openAdvanced("icloud") }
                    place("Diagnostic", "Copier le diagnostic", "stethoscope") { openAdvanced("diagnostic") }
                }
            }
            .opacity(matchCount == 0 ? 0 : 1)
            .onPreferenceChange(SettingsMatchCount.self) { matchCount = $0 }
            if matchCount == 0 {
                Text("Aucun réglage trouvé.").font(Theme.body(14)).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("settings-search-none")
            }
            Text("Les réglages d'un jeu (langue, image, commandes…) se cherchent sur sa fiche, dans l'onglet Réglages.")
                .font(Theme.body(12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Sources

    private var sourcesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: Text(verbatim: ConsoleStrings.sourcesAndSync))
            GroupCard { sourceRows }
        }
    }

    @ViewBuilder private var sourceRows: some View {
        let sourceSummary: String = {
            guard !sources.sources.isEmpty else { return String(localized: "iCloud, NAS (SFTP), dossier") }
            let names = sources.sources.prefix(2).map(\.name).joined(separator: ", ")
            return sources.sources.count > 2 ? "\(sources.sources.count) · \(names)…" : "\(sources.sources.count) · \(names)"
        }()
        found("Ajouter une source", "iCloud, NAS (SFTP), dossier", names: [ConsoleStrings.sourceManager, "来源", "NAS", "SFTP", "iCloud"] + sources.sources.map(\.name)) {
            Button { page = "sources" } label: {
                ListRow(
                    title: Text(verbatim: ConsoleStrings.sourceManager),
                    value: Text(verbatim: sourceSummary),
                    symbol: sources.sources.isEmpty ? "plus" : "externaldrive.connected.to.line.below"
                )
            }.buttonStyle(.plain)
                .consoleTarget("set.sources", layer: .settings) { page = "sources" }
        }
        if !UIPrefs.hidden.isEmpty {
            separator
            found("Masqués de la bibliothèque") { Button { confirmShow = true } label: { ListRow(title: "Masqués de la bibliothèque", value: "\(UIPrefs.hidden.count) · les remontrer", symbol: "eye.slash") }.buttonStyle(.plain) }
        }
        // shown while a source is chosen even when none is usable now: its « (indisponible) » line is reachable and « Désactivé » can be picked
        if !UploadStore.shared.targets.isEmpty || !autoSaveSourceId.isEmpty {
            separator
            found("Sauvegarde auto des parties", "Envoie les nouvelles copies de sauvegarde vers ta NAS ou un dossier.") {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.triangle.2.circlepath.icloud")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sauvegarde auto des parties").font(Theme.body(15, .medium)).foregroundStyle(Theme.text)
                        Text("Envoie les nouvelles copies de sauvegarde vers ta NAS ou un dossier.")
                            .font(Theme.body(12)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: $autoSaveSourceId) {
                        Text("Désactivé").tag("")
                        ForEach(UploadStore.shared.targets) { t in
                            Text(verbatim: t.name).tag(t.id)
                        }
                        // a chosen source that is unusable for now (host key forgotten, password missing…) stays chosen: it is shown, not erased
                        if !autoSaveSourceId.isEmpty, !UploadStore.shared.targets.contains(where: { $0.id == autoSaveSourceId }),
                           let unusable = sources.sources.first(where: { $0.id == autoSaveSourceId }) {
                            Text("\(unusable.name) (indisponible)").tag(unusable.id)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .onChange(of: autoSaveSourceId) { _, value in
                        guard value != (AppSettings.string(AutoSaveSync.sourceKey) ?? "") else { return }
                        AppSettings.set(AutoSaveSync.sourceKey, string: value)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
            }
        }
        let nasTargets = UploadStore.shared.targets.filter { $0.kind == .sftp }
        if !nasTargets.isEmpty || !shaderSyncSourceId.isEmpty {
            separator
            found("Synchroniser les packs de shaders sur le NAS") {
                HStack(spacing: 10) {
                    Image(systemName: "cpu")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Synchroniser les packs de shaders sur le NAS").font(Theme.body(15, .medium)).foregroundStyle(Theme.text)
                        Text("Envoie le pack de shaders de chaque jeu construit vers ta NAS, et le récupère avant de traduire les shaders sur un autre appareil ou après une réinstallation.")
                            .font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: $shaderSyncSourceId) {
                        Text("Désactivé").tag("")
                        ForEach(nasTargets) { t in
                            Text(verbatim: t.name).tag(t.id)
                        }
                        if !shaderSyncSourceId.isEmpty, !nasTargets.contains(where: { $0.id == shaderSyncSourceId }),
                           let unusable = sources.sources.first(where: { $0.id == shaderSyncSourceId }) {
                            Text("\(unusable.name) (indisponible)").tag(unusable.id)
                        }
                    }
                    .labelsHidden()
                    .tint(Theme.accent)
                    .onChange(of: shaderSyncSourceId) { _, value in
                        guard value != (AppSettings.string(ShaderPackSyncLogic.settingKey) ?? "") else { return }
                        AppSettings.set(ShaderPackSyncLogic.settingKey, string: value)
                        if !value.isEmpty, AppSettings.string("shader_cache_keep") == nil {
                            keepCache = true
                            AppSettings.set("shader_cache_keep", bool: true)
                        }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 11)
            }
        }
    }

    // MARK: Diagnostics

    private var diagnostics: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: Text(verbatim: ConsoleStrings.moreTools))
            GroupCard { diagnosticRows }
        }
    }

    @ViewBuilder private var diagnosticRows: some View {
        found("Avancé", "stockage, signature, preuves", names: [ConsoleStrings.moreTools, ConsoleStrings.toolsHint, "高级", "工具"]) {
            Button { showAdvanced = true } label: {
                ListRow(
                    title: Text(verbatim: ConsoleStrings.moreTools),
                    symbol: "slider.horizontal.3",
                    caption: Text(verbatim: ConsoleStrings.toolsHint)
                )
            }.buttonStyle(.plain)
                .consoleTarget("set.tools", layer: .settings) { showAdvanced = true }
        }
        if !searching {
            separator
            SettingsFoldButton(
                title: ConsoleStrings.logTools,
                hint: ConsoleStrings.logToolsHint,
                symbol: "doc.text.magnifyingglass",
                target: "set.log",
                expanded: $logsOpen
            )
        }
        if logsOpen || searching {
            separator
            found("Logs", names: ["日志", "log"]) {
                Button { showLog = true } label: { ListRow(title: "Logs", value: chain.lines.isEmpty ? nil : (chain.lines.count == 1 ? String(localized: "1 ligne") : String(localized: "\(chain.lines.count) lignes")), symbol: "doc.text") }.buttonStyle(.plain)
                    .consoleTarget("set.log.view", layer: .settings) { showLog = true }
            }
            separator
            found("Partager les logs") {
                Button { shareLogs() } label: { ListRow(title: "Partager les logs", symbol: "square.and.arrow.up") }.buttonStyle(.plain)
                if let logsMessage {
                    Text(logsMessage).font(Theme.body(12)).foregroundStyle(Theme.warn)
                        .padding(.horizontal, 16).padding(.bottom, 10)
                }
            }
            separator
            found("Envoyer les logs") {
                Button { sendAirReport() } label: {
                    ListRow(title: "Envoyer les logs",
                            value: buildingAirReport ? "…" : nil,
                            symbol: "envelope",
                            caption: "Un problème ? Envoie tes logs pour aider à améliorer l'app (sans données privées).")
                }.buttonStyle(.plain).disabled(buildingAirReport).accessibilityIdentifier("settings-air-report")
            }
            separator
            found("Pourquoi ?", "moteur choisi, lancements, fins de partie") {
                Button { page = "pourquoi" } label: { ListRow(title: "Pourquoi ?", value: "moteur choisi, lancements, fins de partie", symbol: "questionmark.bubble") }.buttonStyle(.plain)
                    .consoleTarget("set.why", layer: .settings) { page = "pourquoi" }
            }
            separator
            found("Labo moteur", "fonctions exportées, réglages en jeu") {
                Button { page = "labo" } label: { ListRow(title: "Labo moteur", value: "fonctions exportées, réglages en jeu", symbol: "cpu") }.buttonStyle(.plain)
                    .consoleTarget("set.lab", layer: .settings) { page = "labo" }
            }
        }
    }

    // MARK: Actions

    private func applyRecommendedBuildSettings() {
        parallel = true
        lowPerf = false
        fast = false
        gentleBg = false
        keepCache = true
        fastBootMode = AppSettings.fastBootDefault
        adaptiveThermal = true
        airEmit = true
        autoShaderPrep = true
        singleFileCas = true
        minify = false
        pipelinedPrep = false
        appleTurbo = false
        optimized = false
        shaderCarve = false
        fp16Relax = false
        structDedup = false
        glCapture = false

        AppSettings.set("parallel_shaders", bool: true)
        AppSettings.set("low_performance", bool: false)
        AppSettings.set("fast_build", bool: false)
        ibuilder_set_fast_build(0)
        AppSettings.set("build_gentle_bg", bool: false)
        ibuilder_set_gentle_build(0)
        AppSettings.set("shader_cache_keep", bool: true)
        AppSettings.set("fast_boot_shaders", string: AppSettings.fastBootDefault)
        AppSettings.set("adaptive_thermal", bool: true)
        AppSettings.set("shader_air_emit", bool: true)
        AppSettings.set("auto_shader_prep", bool: true)
        AppSettings.set("shader_single_file_cas", bool: true)
        AppSettings.set("shader_minify", bool: false)
        AppSettings.set("pipelined_metal_prep", bool: false)
        AppSettings.set("apple_silicon_turbo", bool: false)
        AppSettings.set("xlate_optimized", bool: false)
        AppSettings.set("shader_carve", bool: false)
        AppSettings.set("shader_fp16_relax", bool: false)
        AppSettings.set("shader_struct_dedup", bool: false)
        AppSettings.set("shader_gl_capture", bool: false)
        note = String(localized: "Réglages recommandés appliqués.")
    }

    /// Forgets the auto-save destination only when its source was deleted.  A source that is merely unusable for now (its SFTP host key was
    /// forgotten, its password is missing) keeps the choice: `AutoSaveSync` skips it until it is usable again.
    /// The same rule for the shader-pack NAS sync (`ShaderPackSync` skips an unusable source the same way).
    private func validateAutoSaveTarget(_ settings: AppSettings.Snapshot = AppSettings.snapshot()) {
        autoSaveSourceId = validatedSourceChoice(AutoSaveSync.sourceKey, in: settings)
        shaderSyncSourceId = validatedSourceChoice(ShaderPackSyncLogic.settingKey, in: settings)
    }

    /// A source id saved under `key`, forgotten (and returned empty) only when that source was deleted.
    private func validatedSourceChoice(_ key: String, in settings: AppSettings.Snapshot) -> String {
        let saved = settings.string(key) ?? ""
        if !saved.isEmpty && !sources.sources.contains(where: { $0.id == saved }) {
            AppSettings.set(key, string: "")
            return ""
        }
        return saved
    }

    private func reload() {
        let settings = AppSettings.snapshot()
        parallel = settings.bool("parallel_shaders", default: true)
        lowPerf = settings.bool("low_performance", default: false)
        optimized = settings.bool("xlate_optimized", default: false)
        fast = settings.bool("fast_build", default: false)
        gentleBg = settings.bool("build_gentle_bg", default: false)
        keepCache = settings.bool("shader_cache_keep", default: false)
        let savedCap = settings.string("shader_cache_gib")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        cacheLimitGiB = ["0.5", "1", "2", "4"].contains(savedCap) ? savedCap : "4"
        adaptiveThermal = settings.bool("adaptive_thermal", default: false)
        fastBootMode = settings.string("fast_boot_shaders") ?? AppSettings.fastBootDefault
        minify = settings.bool("shader_minify", default: false)
        shaderCarve = settings.bool("shader_carve", default: false)
        fp16Relax = settings.bool("shader_fp16_relax", default: false)
        structDedup = settings.bool("shader_struct_dedup", default: false)
        glCapture = settings.bool("shader_gl_capture", default: false)
        gameHUD = settings.bool("game_hud", default: false)
        pipelinedPrep = settings.bool("pipelined_metal_prep", default: false)
        autoOvernightPrep = settings.bool("auto_overnight_prep", default: false)
        singleFileCas = settings.bool("shader_single_file_cas", default: true)
        airEmit = settings.bool("shader_air_emit", default: true)
        autoShaderPrep = settings.bool("auto_shader_prep", default: true)
        appleTurbo = settings.bool("apple_silicon_turbo", default: false)
        mirrorEnabled = settings.bool("shader_pack_mirror_enabled", default: false)
        mirrorURL = settings.string("shader_pack_mirror_url") ?? ""
        impactBadges = settings.bool("perf_impact_badges", default: true)
        notify = UIPrefs.notifyOnBuildEnd
        validateAutoSaveTarget(settings)
        var len = 0
        let st = gameapp_identity_status(&len)
        identity = Int(st)
    }

    private func refreshStorage() {
        guard canMeasureStorage else { return }
        storageTask?.cancel()
        let games = library.imports.reduce(Int64(0)) { $0 + $1.size }
        reloadGen &+= 1
        let gen = reloadGen
        storageTask = Task.detached(priority: .utility) {
            // Let a tab switch finish first; rapid switches should not queue multiple disk walks.
            do { try await Task.sleep(for: .milliseconds(280)) } catch { return }
            let docs = Engine.documents
            let builds = Storage.totalBuildsBytes(docs: docs)
            guard !Task.isCancelled else { return }
            let cache = Storage.sizeOffMain(docs.appendingPathComponent("shadercache"))
            guard !Task.isCancelled else { return }
            let sh = Storage.sizeOffMain(docs.appendingPathComponent("shaders")) + cache
            guard !Task.isCancelled else { return }
            let apps = Storage.exclusiveExportsBytes(docs: docs)
            let attrs = try? FileManager.default.attributesOfFileSystem(forPath: docs.path)
            let total = (attrs?[.systemSize] as? Int64) ?? 0
            let free = Engine.freeBytes
            await MainActor.run {
                guard !Task.isCancelled, reloadGen == gen else { return }
                storage = StorageBar(games: games, builds: builds, shaders: sh, apps: apps, free: max(0, free), total: total)
                shaderCache = cache
            }
        }
    }

    private static func cacheLimitBytes(for gib: String) -> UInt64 {
        let val = Double(gib) ?? 4.0
        return UInt64(max(0.25, val) * Double(1 << 30))
    }

    private func pruneShaderCacheToLimit() {
        guard !busy, !pruningCache else { return }
        let limit = Self.cacheLimitBytes(for: cacheLimitGiB)
        pruningCache = true
        Task.detached(priority: .userInitiated) {
            let result = Engine.pruneShaderCache(maxBytes: limit)
            await MainActor.run {
                pruningCache = false
                switch result {
                case .success(let outcome):
                    note = ConsoleStrings.shaderCachePruned(freed: byteText(outcome.freedBytes))
                    refreshStorage()
                case .failure(let err):
                    note = err
                }
            }
        }
    }

    private func shareLogs() {
        guard !sharingLogs else { return }
        sharingLogs = true
        Task {
            // every log is read, scrubbed (LogRedactor) and zipped: seconds, off the main thread.  nil when there is no log yet (same message as PlayerHome)
            let url = await Task.detached(priority: .userInitiated) { DiagnosticLogs.zip(name: "iBuilderNX") }.value
            sharingLogs = false
            if let url { shareURL = url; logsMessage = nil } else { logsMessage = String(localized: "Il n'y a pas encore de log.") }
        }
    }

    private func sendAirReport() {
        guard !buildingAirReport else { return }
        buildingAirReport = true
        Task.detached {
            let payload = AirReportStore.preparePayload()
            await MainActor.run {
                buildingAirReport = false
                guard let payload else {
                    note = String(localized: "Impossible de préparer les logs.")
                    return
                }
                if MFMailComposeViewController.canSendMail() {
                    airMailPayload = payload
                } else {
                    shareURL = payload.url
                }
            }
        }
    }
}

/// The closure defers the expensive row builders, not just the layout of already-built AnyViews.
private struct DeferredSettingsCard: View {
    let make: () -> AnyView
    var body: some View { make() }
}

private struct GlobalPresetCard: View {
    @State private var selection = GlobalGamePreset.auto
    @State private var expanded = false
    @State private var advanced = false
    @State private var failed = false
    @EnvironmentObject private var focus: ConsoleFocusCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title: Text(verbatim: ConsoleStrings.globalPreset))
            GroupCard {
                Button { if focus.allowsDirectPress() { expanded.toggle() } } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.accent)
                        labels(selection)
                        Spacer(minLength: 4)
                        Image(systemName: expanded ? "chevron.up" : "chevron.down").foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .consoleTarget("set.globalPreset", layer: .settings, radius: 14) { expanded.toggle() }
                if expanded {
                    Hairline()
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible())], spacing: 8) {
                        ForEach(GlobalGamePreset.tiers, id: \.rawValue) { option in
                            let active = selection == option
                            Button { if focus.allowsDirectPress() { choose(option) } } label: {
                                HStack(spacing: 6) {
                                    labels(option)
                                    Spacer(minLength: 0)
                                    if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityHidden(true) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 12).fill(active ? Theme.accent.opacity(0.14) : Theme.ground))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(active ? Theme.accent.opacity(0.7) : Theme.line))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                            .consoleTarget("set.globalPreset.\(option.rawValue)", layer: .settings, radius: 12) { choose(option) }
                        }
                    }
                    .padding(12)
                    Button { if focus.allowsDirectPress() { advanced.toggle() } } label: {
                        HStack {
                            Text("Avancé").font(Theme.body(13, .semibold))
                            Spacer()
                            Image(systemName: advanced ? "chevron.up" : "chevron.down")
                        }
                        .foregroundStyle(Theme.muted).padding(.horizontal, 16).frame(minHeight: 40).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .consoleTarget("set.globalPreset.advanced", layer: .settings) { advanced.toggle() }
                    if advanced {
                        Button { if focus.allowsDirectPress() { choose(.memory) } } label: {
                            HStack {
                                labels(.memory)
                                Spacer()
                                if selection == .memory { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent) }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .consoleTarget("set.globalPreset.memory", layer: .settings) { choose(.memory) }
                    }
                    Button { if focus.allowsDirectPress() { choose(.auto) } } label: {
                        Label(ConsoleStrings.resetPreset, systemImage: "arrow.counterclockwise")
                            .font(Theme.body(13, .semibold)).frame(maxWidth: .infinity, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .consoleTarget("set.globalPreset.auto", layer: .settings, radius: 12) { choose(.auto) }
                }
            }
            if selection == .framegen2x {
                Text(verbatim: ConsoleStrings.framegenNote)
                    .font(Theme.body(12)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: failed ? ConsoleStrings.globalWriteFailed : ConsoleStrings.globalPresetNote)
                .font(Theme.body(12)).foregroundStyle(failed ? Theme.warn : Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .onAppear { selection = GameSettingsFile.globalPreset }
    }

    private func labels(_ option: GlobalGamePreset) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: ConsoleStrings.globalTitle(option.rawValue)).font(Theme.body(15, .semibold)).foregroundStyle(Theme.text)
            Text(verbatim: ConsoleStrings.globalDetail(option.rawValue)).font(Theme.body(12)).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func choose(_ option: GlobalGamePreset) {
        AppSettings.set(GlobalGamePreset.key, string: option.rawValue)
        failed = AppSettings.string(GlobalGamePreset.key) != option.rawValue
        selection = GameSettingsFile.globalPreset
        if !failed {
            if focus.focusVisible { focus.focusedID = "set.globalPreset" }
            expanded = false
            advanced = false
        }
    }
}

/// Presents iOS Mail with the redacted AIR report attached (falls back to `ShareSheet` when Mail is unavailable).
struct MailComposerSheet: UIViewControllerRepresentable {   // also the exported player's Diagnostic (PlayerSheets.swift)
    let payload: AirReportStore.Payload
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(url: payload.url, dismiss: dismiss) }

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.mailComposeDelegate = context.coordinator
        if let recipient = payload.recipient, !recipient.isEmpty {
            vc.setToRecipients([recipient])
        }
        vc.setSubject(payload.subject)
        vc.setMessageBody(payload.body, isHTML: false)
        if let data = try? Data(contentsOf: payload.url) {
            vc.addAttachmentData(data, mimeType: payload.mimeType, fileName: payload.fileName)
        }
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMailComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let url: URL
        let dismiss: DismissAction
        init(url: URL, dismiss: DismissAction) {
            self.url = url
            self.dismiss = dismiss
        }

        func mailComposeController(_ controller: MFMailComposeViewController, didFinishWith result: MFMailComposeResult, error: Error?) {
            if TempSweepLogic.removeAfterShare(url, tmpRoot: FileManager.default.temporaryDirectory) {
                try? FileManager.default.removeItem(at: url)
            }
            dismiss()
        }
    }
}

/// The legend under the storage bar: a coloured dot, the name, the size.
struct FlowLegend: View {
    let items: [(String, String, Color)]
    var body: some View {
        let cols = [GridItem(.adaptive(minimum: 120), alignment: .leading)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 5) {
                    Circle().fill(it.2).frame(width: 7, height: 7)
                    Text(verbatim: "\(it.0) \(it.1)").font(Theme.body(12, .medium)).foregroundStyle(Theme.muted)
                }
            }
        }
    }
}

// MARK: - Clés et certificat

struct KeysPage: View {
    @EnvironmentObject private var library: LibraryStore
    @ObservedObject private var sideStoreCert = SideStoreCertImport.shared
    @State private var importing = false
    @State private var pickingP12 = false
    @State private var pendingP12: Data?
    @State private var p12Passphrase = ""
    @State private var askingP12Passphrase = false
    @State private var message = ""
    @State private var info = ibuilder_address_space()
    @State private var haveInfo = false
    @State private var identity = 0
    @State private var identityGeneration = 0

    var body: some View {
        let _ = identityGeneration
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Clés et certificat").font(Theme.display(28, .bold)).foregroundStyle(Theme.text)
                Theme.card(VStack(alignment: .leading, spacing: 10) {
                    check(library.keysPresent ? .good : .bad, Text(verbatim: "prod.keys"), library.keysPresent ? Self.keyCountText(Engine.keyCount) : String(localized: "manquant"))
                    let certEval = CertTeamCheck.evaluate(identityPresent: identity == 1, metadata: CertTeamCheck.loadMetadata())
                    let certDot: Mark = certEval.health.isHealthy ? .good : (certEval.health.isProblem ? .bad : .none)
                    check(certDot, Text("Certificat de signature"), certEval.label)
                    let play = CertTeamCheck.playInApp(health: identity < 0 ? .presentUnknown : certEval.health, relaxedEnv: String(cString: gameapp_relaxed_signing_env()))
                    check(play.can == true ? .good : (play.can == false ? .bad : .warn), Text("Jouer dans Switch Play"), play.label)
                    if let exp = SigningInspector.current.expirationSummary {
                        check((SigningInspector.current.isExpired || SigningInspector.current.isExpiringSoon) ? .bad : .good,
                              Text("Expiration du profil"), exp)
                    }
                    let signing = SigningInspector.current
                    let incMem = signing.increasedMemory(file: haveInfo ? info.increased_memory : -1)
                    let extVA = signing.extendedAddressing(file: haveInfo ? info.extended : -1)
                    check(incMem == true ? .good : .warn, Text("Mémoire augmentée"), SigningInspector.Status.entitlementSummary(incMem))
                    check(extVA == true ? .good : .warn, Text("Adressage étendu"), SigningInspector.Status.entitlementSummary(extVA))
                    let availBytes = ibuilder_available_bytes()
                    check(.none, Text("Plafond mémoire"), availBytes > 0 ? byteText(availBytes) : "—")
                    check(.none, Text("Plus grand espace d'adresses"), haveInfo ? byteText(Int64(info.largest)) : "—")
                    check(gameapp_gpu_bc_textures() == 1 ? .good : .warn, Text("Textures BC"), gameapp_gpu_bc_textures() == 1 ? String(localized: "matériel") : String(localized: "décodées sur le CPU (plus de mémoire)"))
                })
                HStack(spacing: 10) {
                    CapsuleButton(title: "Importer prod.keys", symbol: "key", height: 48, font: 15) { importing = true }
                    CapsuleButton(title: "Importer un .p12", symbol: "key.horizontal", kind: .secondary, height: 48, font: 15) { pickingP12 = true }
                }
                HStack(spacing: 10) {
                    ForEach(CertStore.offered) { store in
                        CapsuleButton(title: "\(store.name) (1 tap)", symbol: "arrow.down.app", kind: .secondary, height: 44, font: 14) { sideStoreCert.openStore(store) }
                    }
                    if SideStoreCertImport.runsInLiveContainer {
                        CapsuleButton(title: "LiveContainer (1 tap)", symbol: "shippingbox", kind: .secondary, height: 44, font: 14) { sideStoreCert.importFromLiveContainer(automatic: false) }
                    }
                }
                if !sideStoreCert.lastMessage.isEmpty {
                    Text(sideStoreCert.lastMessage).font(Theme.body(12))
                        .foregroundStyle(sideStoreCert.lastSuccess ? Theme.ok : Theme.warn)
                }
                if !message.isEmpty { Text(message).font(Theme.body(12)).foregroundStyle(Theme.muted) }
                Text("prod.keys ouvre les fichiers de jeu ; il reste sur cet \(DeviceCompat.deviceWord) (Documents/prod.keys), il n'est jamais envoyé. Le certificat est gardé dans le Keychain de l'app, avec sa phrase (importable en 1 tap depuis SideStore, AltStore ou Feather, ou en .p12 dans Réglages › Avancé).")
                    .font(Theme.body(12)).foregroundStyle(Theme.dim)
            }
            .padding(Theme.inset)
        }
        .background(Theme.ground.ignoresSafeArea())
        .onAppear {
            haveInfo = ibuilder_address_space_info(&info) == 0
            var len = 0
            identity = Int(gameapp_identity_status(&len))
        }
        .onReceive(NotificationCenter.default.publisher(for: .identityDidChange)) { _ in
            var len = 0
            identity = Int(gameapp_identity_status(&len))
            identityGeneration &+= 1
        }
        .safeFileImporter(isPresented: $importing, allowedContentTypes: [.data, .plainText]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
                if TempSweepLogic.isInTemp(url) { try? FileManager.default.removeItem(at: url) }
            }
            do {
                guard let data = Engine.readCappedData(at: url, maxBytes: 262_144),
                      String(decoding: data, as: UTF8.self).contains("master_key") else {
                    message = String(localized: "Ce fichier ne ressemble pas à un prod.keys (aucune ligne master_key).")
                    return
                }
                // validated by the engine before it replaces the current prod.keys: a refused file leaves the old one and its keys
                try Engine.installProdKeys(data, reason: "import")
                NotificationCenter.default.post(name: Engine.prodKeysDidChange, object: nil)   // RootView refreshes the library (and the covers) on it
                message = Engine.keyCount == 1 ? String(localized: "prod.keys importé : 1 clé.") : String(localized: "prod.keys importé : \(Engine.keyCount) clés.")
            } catch { message = String(localized: "Import impossible : \(error.localizedDescription)") }
        }
        .safeFileImporter(isPresented: $pickingP12, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            if case .failure(let error) = result, (error as? CocoaError)?.code != .userCancelled {
                message = String(localized: "Le fichier .p12 n'a pas pu être ouvert : \(error.localizedDescription)")
            }
            if case .success(let urls) = result, let url = urls.first {
                Task { @MainActor in
                    let (data, _) = await SideStoreCertImport.readPickedP12(at: url)
                    guard let data else {
                        message = String(localized: "Le fichier .p12 n'a pas pu être lu.")
                        return
                    }
                    pendingP12 = data
                    p12Passphrase = ""
                    if CertTeamCheck.opensWithEmptyPassphrase(data) {
                        let res = SideStoreCertImport.storeManualP12(data, passphrase: "")
                        message = res.message
                        pendingP12 = nil
                    } else {
                        askingP12Passphrase = true
                    }
                }
            }
        }
        .alert("Phrase du .p12", isPresented: $askingP12Passphrase) {
            SecureField("phrase", text: $p12Passphrase)
            Button("Annuler", role: .cancel) { pendingP12 = nil; p12Passphrase = "" }
            Button("Importer") {
                if let data = pendingP12 {
                    let res = SideStoreCertImport.storeManualP12(data, passphrase: p12Passphrase)
                    message = res.message
                }
                pendingP12 = nil
                p12Passphrase = ""
            }
        }
    }

    enum Mark { case good, warn, bad, none }

    private static func keyCountText(_ n: Int) -> String { n == 1 ? String(localized: "1 clé") : String(localized: "\(n) clés") }

    /// `title` is a `Text` (« prod.keys » is a file name); `value` is already localized, or data.
    private func check(_ mark: Mark, _ title: Text, _ value: String) -> some View {
        let (sym, tone): (String, Color) = switch mark {
        case .good: ("checkmark", Theme.ok)
        case .warn: ("exclamationmark", Theme.warn)
        case .bad: ("xmark", Theme.error)
        case .none: ("circle.fill", Theme.dim)
        }
        return HStack(spacing: 10) {
            Image(systemName: sym).font(.system(size: mark == .none ? 5 : 12, weight: .bold)).foregroundStyle(tone).frame(width: 18)
            title.font(Theme.body(14)).foregroundStyle(Theme.text)
            Spacer()
            Text(verbatim: value).font(Theme.body(13)).foregroundStyle(tone == Theme.dim ? Theme.muted : tone).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Sources

struct SourcesPage: View {
    @EnvironmentObject private var sources: SourceStore
    @State private var addFolder = false
    @State private var removing: GameSource?
    @State private var sftpSheet: SFTPTarget?
    /// « Envoyer… » : the source a file is being picked for, and the picker
    @State private var sendTo: GameSource?
    @State private var sendPicker = false
    @State private var sentFromHere = Set<String>()
    @ObservedObject private var uploads = UploadStore.shared

    /// the NAS sheet: a new one, or an existing one (an empty `source` is a new one)
    struct SFTPTarget: Identifiable { let id = UUID(); let source: GameSource? }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Sources").font(Theme.display(28, .bold)).foregroundStyle(Theme.text)
                    InfoHintButton(
                        title: "Sources",
                        message: "Les jeux (.nsp, .xci, .nsz, .nup) de ces sources s'affichent dans la bibliothèque, grisés tant que tu ne les as pas téléchargés. Rien n'est contacté tant que tu n'ajoutes rien."
                    )
                    Spacer()
                    if !sources.sources.isEmpty {
                        if sources.refreshing {
                            RoundIconButton(symbol: "xmark", size: 38, label: "Arrêter l'actualisation") { sources.cancelRefresh() }
                        } else {
                            RoundIconButton(symbol: "arrow.triangle.2.circlepath", size: 38, label: "Actualiser") { sources.refreshAll() }
                        }
                    }
                }

                UploadsCard()

                HStack(spacing: 6) {
                    SectionLabel(title: "Dossiers : iCloud, NAS, Fichiers")
                    InfoHintButton(
                        title: "Dossiers locaux & iCloud",
                        message: "Choisis un dossier dans l'app Fichiers (iCloud Drive, Drive, Dropbox ou partage SMB). Switch Play garde un signet, lit le dossier et deux niveaux de sous-dossiers, et copie un jeu à la demande."
                    )
                }
                GroupCard {
                    let folders = sources.sources.filter { $0.kind == .folder }
                    ForEach(folders) { s in sourceRow(s); Hairline() }
                    if ImportMode.copyOnly {
                        ListRow(title: "Ajouter un dossier", value: "indisponible", symbol: "folder.badge.plus")
                        Text("Avec cette signature (FlareStore), iOS refuse d'ouvrir un dossier sur place. Dépose les jeux dans Fichiers › Switch Play › games, ou utilise le NAS SFTP.")
                            .font(Theme.body(12)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Button { addFolder = true } label: { ListRow(title: "Ajouter un dossier", value: nil, symbol: "folder.badge.plus") }.buttonStyle(.plain)
                    }
                }

                HStack(spacing: 6) {
                    SectionLabel(title: "NAS (SFTP)")
                    InfoHintButton(
                        title: "NAS (SFTP)",
                        message: "Connexion chiffrée (SSH/SFTP) avec clé serveur épinglée. Le mot de passe ou la clé privée reste dans le Trousseau de cet \(DeviceCompat.deviceWord). « Envoyer… » permet aussi d'y déposer jeux, exports et sauvegardes."
                    )
                }
                GroupCard {
                    let nas = sources.sources.filter { $0.kind == .sftp }
                    ForEach(nas) { s in sourceRow(s); Hairline() }
                    Button { sftpSheet = SFTPTarget(source: nil) } label: { ListRow(title: "Ajouter une NAS…", symbol: "externaldrive.connected.to.line.below") }
                        .buttonStyle(.plain).accessibilityIdentifier("sftp-add")
                }
            }
            .padding(Theme.inset)
        }
        .background(Theme.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .sheet(item: $sftpSheet) { target in SFTPSetupSheet(editing: target.source).environmentObject(sources) }
        .fileImporter(isPresented: $addFolder, allowedContentTypes: [.folder]) { r in
            if case .success(let url) = r { sources.addFolder(url) }
        }
        .safeFileImporter(isPresented: $sendPicker, allowedContentTypes: [.item]) { r in
            guard case .success(let url) = r, let target = sendTo else { return }
            let name = url.lastPathComponent
            let kind: UploadKind = GameImport.isGameFile(name) ? .game : .export
            sentFromHere.insert(UploadStore.key(file: url, kind: kind))
            uploads.upload(file: url, kind: kind, to: target.id, scoped: true)
        }
        .alert(uploads.last?.ok == false ? "Envoi impossible" : "Envoi", isPresented: Binding(get: { uploads.last.map { sentFromHere.contains($0.key) } ?? false }, set: { if !$0 { uploads.last = nil } })) {
            Button("OK") { uploads.last = nil }
        } message: { Text(uploads.last?.text ?? "") }
        .alert("Retirer cette source ?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { s in
            Button("Retirer", role: .destructive) { sources.remove(s.id) }
            Button("Annuler", role: .cancel) {}
        } message: { s in Text(verbatim: s.kind == .sftp ? String(localized: "\(s.name) n'apparaît plus dans la bibliothèque. Rien n'est supprimé, ni là-bas ni ici. Le mot de passe ou la clé est effacé du Trousseau.") : String(localized: "\(s.name) n'apparaît plus dans la bibliothèque. Rien n'est supprimé, ni là-bas ni ici.")) }
    }

    private func sourceRow(_ s: GameSource) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: s.kind == .lan ? "network" : s.kind == .sftp ? "externaldrive.connected.to.line.below" : "icloud").foregroundStyle(Theme.muted).frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: s.kind == .folder ? "\(s.location) · \(s.name)" : "\(s.name) · \(s.location)").font(Theme.body(15, .medium)).foregroundStyle(Theme.text).lineLimit(2)
                    Text(verbatim: state(s)).font(Theme.body(12)).foregroundStyle(s.error == nil ? Theme.muted : Theme.error)
                    if let n = s.notice, !n.isEmpty {
                        Text(verbatim: n).font(Theme.body(11)).foregroundStyle(Theme.warn).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer()
            }
            HStack(spacing: 10) {
                if sources.refreshing {
                    Button("Arrêter") { sources.cancelRefresh() }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.warn)
                } else {
                    Button("Actualiser") { sources.refresh(s.id) }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.accent)
                }
                if uploads.targets.contains(where: { $0.id == s.id }) {
                    Button("Envoyer…") { sendTo = s; sendPicker = true }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("source-send")
                }
                if s.kind == .sftp {
                    Button("Modifier") { sftpSheet = SFTPTarget(source: s) }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.accent)
                    if s.sftp?.hostKey.isEmpty == false {
                        Button("Oublier la clé") { sources.forgetHostKey(s.id) }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.warn)
                    }
                }
                Button("Retirer") { removing = s }.font(Theme.body(13, .semibold)).foregroundStyle(Theme.error)
            }
            .padding(.leading, 34)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func state(_ s: GameSource) -> String {
        if let e = s.error { return String(localized: "Actualisation impossible : \(e)") }
        guard let t = s.refreshed else { return String(localized: "Pas encore lu") }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let time = f.string(from: t)
        return s.count == 1 ? String(localized: "1 fichier · actualisé \(time)") : String(localized: "\(s.count) fichiers · actualisé \(time)")
    }
}

/// The « Langue » row: « Système » (iOS's list, as Réglages › <app> › Langue sets it) or one of the shipped languages, written to the app's own
/// `AppleLanguages` (docs/LOCALIZATION.md); `Bundle.main` reads it at launch, so a change shows after a relaunch.  Shared by the app's Réglages
/// and the exported player's Réglages sheet.
struct AppLanguageRow: View {
    @State private var choice = AppLanguageLogic.choice(UserDefaults.standard.string(forKey: AppLanguageLogic.choiceKey))

    private var pending: Bool {
        let d = UserDefaults.standard
        let system = (d.array(forKey: AppLanguageLogic.defaultsKey) as? [String]) ?? Locale.preferredLanguages
        return AppLanguageLogic.needsRelaunch(choice: choice, running: Bundle.main.preferredLocalizations.first ?? "en", system: system)
    }

    var body: some View {
        Menu {
            Button { set(nil) } label: {
                if choice == nil { Label("Système", systemImage: "checkmark") } else { Text("Système") }
            }
            ForEach(AppLanguageLogic.codes, id: \.self) { code in
                Button { set(code) } label: {
                    if choice == code { Label(AppLanguageLogic.ownName(code), systemImage: "checkmark") } else { Text(verbatim: AppLanguageLogic.ownName(code)) }
                }
            }
            Divider()
            Button { Self.openLanguageSettings() } label: { Label("Réglages iOS de l'app", systemImage: "gear") }
        } label: {
            ListRow(title: "Langue", value: value, symbol: "globe", chevron: true,
                    caption: pending ? "Ferme puis rouvre l'app pour changer de langue." : "La langue de l'app ; « Système » suit celle de l'\(DeviceCompat.deviceWord).")
        }
        .buttonStyle(.plain).accessibilityIdentifier("settings-language")
    }

    /// The language the app runs in (the one `Bundle.main` resolved among the shipped ones), written in that language: « English », « Français ».
    static var currentLanguageName: String {
        AppLanguageLogic.ownName(Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// Display text for a language choice: the chosen language, or « Système (Français) ».
    static func displayValue(choice: String?) -> String {
        if let c = AppLanguageLogic.choice(choice) { return AppLanguageLogic.ownName(c) }
        return String(localized: "Système (\(currentLanguageName))")
    }

    /// The currently configured language label (read from UserDefaults).
    static var currentValue: String {
        displayValue(choice: UserDefaults.standard.string(forKey: AppLanguageLogic.choiceKey))
    }

    /// The row's value: the chosen language, or « Système (Français) ».
    private var value: String {
        Self.displayValue(choice: choice)
    }

    /// The choice is written: `AppleLanguages` of the app's own domain (removed for « Système »: iOS's list shows through again).
    private func set(_ code: String?) {
        let d = UserDefaults.standard
        if let list = AppLanguageLogic.appleLanguages(for: code) {
            d.set(list, forKey: AppLanguageLogic.defaultsKey)
            d.set(code, forKey: AppLanguageLogic.choiceKey)
        } else {
            d.removeObject(forKey: AppLanguageLogic.defaultsKey)
            d.removeObject(forKey: AppLanguageLogic.choiceKey)
        }
        choice = AppLanguageLogic.choice(code)
    }

    private static func openLanguageSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}
