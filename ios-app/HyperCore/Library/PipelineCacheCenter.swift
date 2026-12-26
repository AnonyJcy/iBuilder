import SwiftUI

/// The game sheet and the preparation queue share the same archive and one-shot controls.
/// Do not scan the game directory just because a shader preparation row became visible.
struct PipelineCacheCenter: View {
    let gameID: String
    let flags: UInt32
    let inGameSheet: Bool
    @EnvironmentObject private var chain: ChainRunner
    @ObservedObject private var prep = ShaderPrep.shared
    @Environment(\.gameAccent) private var accent
    @State private var expanded = false

    private var busy: Bool { chain.running || prep.busyElsewhere || prep.current != nil || prep.clearing }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if inGameSheet {
                header.consoleTarget("gsh.pipeline-cache", layer: .gameSheet) { expanded.toggle() }
            } else {
                header
            }
            if expanded {
                if busy {
                    Text(verbatim: ConsoleStrings.pipelineBusy)
                        .font(Theme.body(12)).foregroundStyle(Theme.muted)
                } else {
                    PipelineCacheDetails(gameID: gameID, flags: flags, inGameSheet: inGameSheet, canEdit: { !busy && !RunJournal.running })
                        .id("\(flags):\(chain.runEndCount)")
                }
            }
        }
    }

    private var header: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 9) {
                Image(systemName: "externaldrive.fill").foregroundStyle(accent)
                Text(verbatim: ConsoleStrings.pipelineCenter).font(Theme.display(15, .bold)).foregroundStyle(Theme.text)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.muted).rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("pipeline-cache-center")
    }
}

private struct PipelineCacheDetails: View {
    let gameID: String
    let flags: UInt32
    let inGameSheet: Bool
    let canEdit: () -> Bool
    @State private var archive: GpuArchiveStatus?
    @State private var lastLaunch: BootArchiveSample?
    @State private var revision = 0
    @State private var confirmPrecompile = false
    @State private var confirmClear = false
    @State private var editFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let archive {
                summary(archive)
                actions(archive)
                if editFailed {
                    Text(verbatim: ConsoleStrings.pipelineEditError).font(Theme.body(12)).foregroundStyle(Theme.warn)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .task(id: revision) { await load() }
    }

    private func load() async {
        let tid = gameID, word = flags
        let worker = Task.detached(priority: .utility) {
            let docs = Engine.documents
            // A seed may live beside the installed shader map, not just in the source profile.
            let profile = ShaderPackTransfer.cacheProfileDir(flags: word)
            var dirs = [
                docs.appendingPathComponent("shaders/\(profile)/\(tid)"),
                docs.appendingPathComponent("shaders/\(tid)"),
                docs.appendingPathComponent("profile-derived/\(tid)"),
                docs.appendingPathComponent("profiles-cache/\(tid)"),
                docs.appendingPathComponent("profile-packs/\(tid)"),
            ]
            if let bundle = Bundle.main.resourceURL {
                dirs.append(bundle.appendingPathComponent("dm/games/\(tid)"))
            }
            return GpuArchivePrepLogic.inspect(gameDir: Engine.gameDir(tid), manifestDirs: dirs)
        }
        let result = await withTaskCancellationHandler(operation: { await worker.value }, onCancel: { worker.cancel() })
        guard !Task.isCancelled else { return }
        lastLaunch = BootArchiveSample.last(for: tid)
        archive = result
    }

    private func reload() {
        archive = nil
        revision &+= 1
    }

    private func summary(_ data: GpuArchiveStatus) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                SectionLabel(title: "Archive GPU (temporaire)")
                Spacer()
                Button(action: reload) {
                    Image(systemName: "arrow.clockwise").frame(width: 40, height: 36)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: ConsoleStrings.pipelineRefresh))
                .consoleTarget("gsh.pipeline-refresh", layer: .gameSheet, enabled: inGameSheet, action: reload)
            }
            VStack(spacing: 9) {
                metric(ConsoleStrings.pipelineArchives, data.archiveReadFailed ? "—" : "\(data.archiveFiles.formatted()) · \(fileByteText(data.archiveBytes))")
                metric(ConsoleStrings.pipelineEntries, entryCount(data))
                if let lastLaunch {
                    metric(ConsoleStrings.pipelineLastBoot, "\(lastLaunch.indexed.formatted()) / \(lastLaunch.compiled.formatted())")
                }
                Divider().overlay(Theme.line)
                metric(ConsoleStrings.pipelineLearned, data.userListReadFailed ? "—" : "\(data.userPipelines.formatted()) · \(fileByteText(data.userListBytes))")
                metric(ConsoleStrings.pipelineSeed, data.hasSeedManifest ? ConsoleStrings.pipelineFound : ConsoleStrings.pipelineNotFound)
            }
            .padding(12)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if data.archiveReadFailed || data.userListReadFailed {
                Text(verbatim: ConsoleStrings.pipelineReadError).foregroundStyle(Theme.warn)
            }
            if data.uncountedFiles > 0 {
                Text(verbatim: ConsoleStrings.pipelinePartial).foregroundStyle(Theme.warn)
            }
            if data.staleOS {
                Text("Archive GPU obsolète (mise à jour iOS détectée) · à pré-compiler.").foregroundStyle(Theme.warn)
            }
            if data.armed {
                Text("Pré-compilation de l'archive GPU programmée pour le prochain lancement.").foregroundStyle(Theme.ok)
            } else if data.archiveFiles == 0 && !data.archiveReadFailed && !data.userListReadFailed {
                if data.userPipelines > 0 {
                    Text("Archive GPU vide · \(grouped(data.userPipelines)) pipelines connus prêts à pré-compiler.")
                } else if data.hasSeedManifest {
                    Text("Archive GPU vide · liste du jeu prête à pré-compiler.")
                } else {
                    Text("Aucune liste de pipelines encore connue : lance le jeu une fois pour enregistrer ses pipelines.")
                }
            }
            Text(verbatim: ConsoleStrings.pipelineReuseNote).foregroundStyle(Theme.muted)
        }
        .font(Theme.body(12)).foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func entryCount(_ data: GpuArchiveStatus) -> String {
        guard data.archivedPipelines > 0 else {
            return data.archiveFiles == 0 && !data.archiveReadFailed ? "0" : "—"
        }
        let partial = data.uncountedFiles > 0 || data.archiveReadFailed
        return (partial ? "≥ " : "") + data.archivedPipelines.formatted()
    }

    private func metric(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: label).foregroundStyle(Theme.muted)
            Spacer(minLength: 0)
            Text(verbatim: value).font(Theme.body(13, .semibold)).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }

    private func cancelPrecompile() {
        guard canEdit() else { editFailed = true; return }
        let dir = Engine.gameDir(gameID)
        GpuArchivePrepLogic.cancelPrecompile(gameDir: dir)
        editFailed = !GpuArchivePrepLogic.armedPrecompile(gameDir: dir).isEmpty
        reload()
    }

    private func actions(_ data: GpuArchiveStatus) -> some View {
        HStack(spacing: 8) {
            if data.armed {
                CapsuleButton(title: "Annuler la pré-compilation", kind: .secondary, height: 40, font: 14) {
                    cancelPrecompile()
                }
                .consoleTarget("gsh.pipeline-cancel", layer: .gameSheet, enabled: inGameSheet, action: cancelPrecompile)
            } else {
                CapsuleButton(title: "Pré-compiler l'archive GPU", symbol: "cpu", kind: .secondary, height: 40, font: 14, enabled: data.canPrecompile) {
                    confirmPrecompile = true
                }
                .consoleTarget("gsh.pipeline-arm", layer: .gameSheet, enabled: inGameSheet && data.canPrecompile) { confirmPrecompile = true }
                .alert("Pré-compiler l'archive GPU ?", isPresented: $confirmPrecompile) {
                    Button("Pré-compiler au prochain lancement") {
                        guard canEdit(), data.canPrecompile else { editFailed = true; return }
                        editFailed = !GpuArchivePrepLogic.armPrecompile(gameDir: Engine.gameDir(gameID), clearExisting: data.staleOS)
                        reload()
                    }
                    Button("Annuler", role: .cancel) {}
                } message: {
                    Text(verbatim: ConsoleStrings.pipelinePrepareNote)
                }
            }
            if data.archiveFiles > 0 {
                CapsuleButton(title: "Vider", kind: .secondary, height: 40, font: 14, expand: false) {
                    confirmClear = true
                }
                .consoleTarget("gsh.pipeline-clear", layer: .gameSheet, enabled: inGameSheet) { confirmClear = true }
                .alert(Text(verbatim: ConsoleStrings.pipelineClearQuestion), isPresented: $confirmClear) {
                    Button("Vider", role: .destructive) {
                        guard canEdit() else { editFailed = true; return }
                        editFailed = GpuArchivePrepLogic.clearArchives(gameDir: Engine.gameDir(gameID)) == 0
                        reload()
                    }
                    Button("Annuler", role: .cancel) {}
                } message: {
                    Text(verbatim: ConsoleStrings.pipelineClearNote)
                }
            }
        }
    }
}

private extension ConsoleStrings {
    static var pipelineEditError: String { pick(zh: "操作未完成，请稍后重试。", hant: "操作未完成，請稍後再試。", fr: "Opération inachevée. Réessaie plus tard.", en: "Operation not completed. Try again later.") }
    static var pipelineLastBoot: String { pick(zh: "上次启动预热 · 已索引 / 新编译", hant: "上次啟動預熱 · 已索引 / 新編譯", fr: "Dernier préchauffage · indexées / compilées", en: "Last warm-up · indexed / compiled") }
    static var pipelineCenter: String { pick(zh: "管线缓存管理", hant: "管線快取管理", fr: "Cache des pipelines", en: "Pipeline cache") }
    static var pipelineBusy: String { pick(zh: "当前任务结束后可查看和管理管线缓存。", hant: "目前工作結束後可查看和管理管線快取。", fr: "Le cache sera accessible à la fin de la tâche en cours.", en: "The cache will be available when the current task finishes.") }
    static var pipelineRefresh: String { pick(zh: "刷新管线统计", hant: "重新整理管線統計", fr: "Actualiser les statistiques des pipelines", en: "Refresh pipeline statistics") }
    static var pipelineArchives: String { pick(zh: "归档文件", hant: "封存檔案", fr: "Fichiers d’archive", en: "Archive files") }
    static var pipelineEntries: String { pick(zh: "归档记录数", hant: "封存記錄數", fr: "Entrées d’archive", en: "Archive entries") }
    static var pipelineLearned: String { pick(zh: "学习列表 · R/C/M 行", hant: "學習清單 · R/C/M 列", fr: "Lignes R/C/M apprises", en: "Learned R/C/M rows") }
    static var pipelineSeed: String { pick(zh: "预热种子清单", hant: "預熱種子清單", fr: "Liste initiale", en: "Seed manifest") }
    static var pipelineFound: String { pick(zh: "已找到", hant: "已找到", fr: "Trouvée", en: "Found") }
    static var pipelineNotFound: String { pick(zh: "未找到", hant: "未找到", fr: "Non trouvée", en: "Not found") }
    static var pipelineReadError: String { pick(zh: "部分文件无法读取，请稍后刷新。", hant: "部分檔案無法讀取，請稍後重新整理。", fr: "Certains fichiers sont illisibles. Réessaie plus tard.", en: "Some files could not be read. Try refreshing later.") }
    static var pipelinePartial: String { pick(zh: "部分归档缺少可用的记录数，仅显示已知数量。", hant: "部分封存缺少可用的記錄數，僅顯示已知數量。", fr: "Certaines archives ne précisent pas le nombre d’entrées. Seuls les nombres connus sont inclus.", en: "Some archives have no readable count. Only known entries are shown.") }
    static var pipelineReuseNote: String { pick(zh: "兼容的归档可在启动时复用。记录数不是命中数，学习列表也可能包含同步的管线。", hant: "相容的封存可在啟動時重用。記錄數不是命中數，學習清單也可能包含同步的管線。", fr: "Le jeu peut réutiliser les archives compatibles. Les entrées ne mesurent pas les réutilisations. La liste peut inclure des pipelines synchronisés.", en: "Compatible archives can be reused at launch. Entries are not cache hits. The learned list may include synced pipelines.") }
    static var pipelineClearQuestion: String { pick(zh: "清除此游戏的 GPU 归档？", hant: "清除此遊戲的 GPU 封存？", fr: "Vider les archives GPU de ce jeu ?", en: "Clear this game’s GPU archives?") }
    static var pipelinePrepareNote: String { pick(zh: "仅下次启动时尝试预编译所有已知管线，启动可能更久。与当前系统不匹配的旧版归档将被清除。", hant: "僅下次啟動時嘗試預先編譯所有已知管線，啟動可能較久。與目前系統不符的舊版封存將被清除。", fr: "Au prochain lancement uniquement, le jeu tentera de précompiler les pipelines connus. Cela peut prendre plus de temps. Les anciennes archives incompatibles avec le système seront effacées.", en: "Try precompiling all known pipelines on the next launch only. Startup may take longer. Legacy archives marked as incompatible with this OS will be cleared.") }
    static var pipelineClearNote: String { pick(zh: "保留学习列表和存档。下次启动可能需要重新编译管线。", hant: "保留學習清單與存檔。下次啟動可能需要重新編譯管線。", fr: "La liste apprise et les sauvegardes sont conservées. Le jeu pourra devoir recompiler des pipelines au prochain lancement.", en: "Learned rows and game saves are kept. Pipelines may need recompiling next launch.") }
}
