import SwiftUI

/// On-device `.nsp` / `.xci` → 256 KiB-aligned block `.nsz` compression card for Game Detail › Mods & Files.
/// Compresses off the main thread under `LongJob`, verifies and rebinds `DMSRC002` sidecars atomically,
/// and never deletes the source file unless verification succeeds.
struct GameCompressCard: View {
    let item: ShelfItem
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var chain: ChainRunner
    @ObservedObject private var prep = ShaderPrep.shared
    @Environment(\.gameAccent) private var accent

    @State private var confirmCompress = false
    @State private var running = false
    @State private var fraction: Double = 0
    @State private var cancelBox: CancelFlag?
    @State private var activeJob: LongJob?
    @State private var statusText: String?
    @State private var statusOk = true

    private final class CancelFlag: @unchecked Sendable {
        let ptr: UnsafeMutablePointer<Int32>
        init() {
            ptr = .allocate(capacity: 1)
            ptr.initialize(to: 0)
        }
        func cancel() { ptr.pointee = 1 }
        deinit {
            ptr.deinitialize(count: 1)
            ptr.deallocate()
        }
    }

    private var sourcePath: String? {
        guard let imp = item.importEntry else { return nil }
        let ext = URL(fileURLWithPath: imp.id).pathExtension.lowercased()
        guard ext == "nsp" || ext == "xci" else { return nil }
        return imp.id
    }

    private var busy: Bool {
        chain.running || RunJournal.running || prep.current != nil || prep.busyElsewhere || prep.clearing
    }

    var body: some View {
        if let path = sourcePath {
            let ext = URL(fileURLWithPath: path).pathExtension.uppercased()
            let size = item.importEntry?.size ?? item.size
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "archivebox.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(verbatim: ConsoleStrings.nszCompressTitle)
                        .font(Theme.display(15, .bold))
                        .foregroundStyle(Theme.text)
                    Spacer(minLength: 4)
                    Text(verbatim: ".\(ext) · \(byteText(size))")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Theme.muted)
                }
                Text(verbatim: ConsoleStrings.nszCompressDesc)
                    .font(Theme.body(12))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                if running {
                    VStack(alignment: .leading, spacing: 8) {
                        ProgressView(value: fraction)
                            .progressViewStyle(.linear)
                            .tint(accent)
                        HStack {
                            Text(verbatim: "\(ConsoleStrings.nszCompressing) \(Int((fraction * 100).rounded()))%")
                                .font(Theme.body(12, .semibold))
                                .monospacedDigit()
                                .foregroundStyle(Theme.text)
                            Spacer()
                            Button(ConsoleStrings.nszCompressCancel) {
                                cancelBox?.cancel()
                            }
                            .font(Theme.body(12, .semibold))
                            .foregroundStyle(Theme.warn)
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    if !library.keysPresent {
                        Text(verbatim: ConsoleStrings.nszCompressNeedKeys)
                            .font(Theme.body(12))
                            .foregroundStyle(Theme.warn)
                    } else if busy {
                        Text(verbatim: ConsoleStrings.nszCompressBusy)
                            .font(Theme.body(12))
                            .foregroundStyle(Theme.muted)
                    }
                    CapsuleButton(
                        title: ConsoleStrings.nszCompressButton,
                        symbol: "arrow.down.right.and.arrow.up.left",
                        kind: .secondary,
                        height: 42,
                        font: 14,
                        enabled: library.keysPresent && !busy
                    ) {
                        confirmCompress = true
                    }
                    .consoleTarget("gsh.compress-nsz", layer: .gameSheet, enabled: library.keysPresent && !busy, radius: 14) {
                        confirmCompress = true
                    }
                }

                if let statusText {
                    Text(verbatim: statusText)
                        .font(Theme.body(12, .medium))
                        .foregroundStyle(statusOk ? Theme.ok : Theme.warn)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .fill(Theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.line))
            )
            .alert(ConsoleStrings.nszCompressConfirm, isPresented: $confirmCompress) {
                Button(ConsoleStrings.nszCompressButton) { startCompression(path: path) }
                Button(ConsoleStrings.nszCompressCancel, role: .cancel) {}
            } message: {
                Text(verbatim: ConsoleStrings.nszCompressConfirmMsg)
            }
        }
    }

    private func startCompression(path: String) {
        guard !running, library.keysPresent, !busy else { return }
        let flag = CancelFlag()
        activeJob = LongJob("nsz-compress")
        cancelBox = flag
        running = true
        fraction = 0
        statusText = nil

        Task.detached(priority: .userInitiated) {
            let result = Engine.compressGame(path: path, cancel: flag.ptr) { f in
                Task { @MainActor in fraction = f }
            }
            await MainActor.run {
                activeJob?.end()
                activeJob = nil
                running = false
                cancelBox = nil
                switch result {
                case .success(let outcome):
                    if outcome.skipped {
                        statusOk = false
                        statusText = outcome.reason == "nothing_compressible"
                            ? ConsoleStrings.nszCompressNothing
                            : ConsoleStrings.nszCompressSkipped
                    } else {
                        let saved = max(0, outcome.originalBytes - outcome.compressedBytes)
                        statusOk = true
                        statusText = ConsoleStrings.nszCompressDone(
                            saved: byteText(saved),
                            before: byteText(outcome.originalBytes),
                            after: byteText(outcome.compressedBytes),
                            rebound: outcome.rebound
                        )
                        library.refresh()
                    }
                case .failure(.cancelled):
                    statusOk = false
                    statusText = ConsoleStrings.nszCompressCancelled
                case .failure(.failed(let msg)):
                    statusOk = false
                    statusText = msg
                }
            }
        }
    }
}
