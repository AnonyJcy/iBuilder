import UIKit
import UniformTypeIdentifiers

/// Presents the document picker the UIKit way, on the top-most view controller.
///
/// Embedding a `UIDocumentPickerViewController` inside a SwiftUI `.sheet` is what the first version
/// did, and the picker then never reached `viewDidAppear` on a real device: the sheet hosts it as a
/// child, and its own remote view never comes up.  Presenting it directly from the window's root is
/// what the documentation assumes, and it is the only path that reliably reports back.
@MainActor
final class PickerPresenter: NSObject, UIDocumentPickerDelegate, UIAdaptivePresentationControllerDelegate {
    static let shared = PickerPresenter()

    private var onPick: (([URL], [String]) -> Void)?
    private var onCancel: (() -> Void)?
    private weak var presented: UIDocumentPickerViewController?
    private var copied = false

    /// The picker's mode follows the signature.  `asCopy: false` asks `fileproviderd` for a sandbox
    /// extension, and it refuses one when the process's `application-identifier` (checked on its
    /// `audit_token`, not on a client-supplied value) differs from the bundle id: an explicit profile
    /// such as FlareStore's.  In that case the picker is opened in copy mode instead of failing
    /// silently, and the copy is triaged at once by `IncomingFileRouter`.
    func present(onPick: @escaping ([URL], [String]) -> Void, onCancel: @escaping () -> Void) {
        if let p = presented, p.presentingViewController == nil {
            let prevCancel = self.onCancel
            finish()
            prevCancel?()
        }
        guard presented == nil else {
            onCancel()
            return
        }
        self.onPick = onPick
        self.onCancel = onCancel

        let signing = SigningInspector.current
        let copy = signing.hasMismatch || signing.isWildcard
        copied = copy
        PickerLog.shared.add("présentation demandée · signé=\(signing.infoPlistBundleID) · entitlement=\(signing.entitledBundleID ?? "illisible") · mode=\(copy ? "copie (profil décalé)" : "sur place")")

        let picker = LoggingDocumentPicker(
            forOpeningContentTypes: [.ibuilderSwitchArchive, .data, .folder],
            asCopy: copy)
        picker.delegate = self
        picker.presentationController?.delegate = self
        picker.allowsMultipleSelection = true
        presented = picker
        // A copy-mode confirmation dialog may still be animating out.
        if !TopPresenter.presentWhenReady({ _ in picker }) {
            PickerLog.shared.add("aucun contrôleur pour présenter le sélecteur")
            finish()
            onCancel()
        }
    }

    private func finish() {
        presented = nil
        onPick = nil
        onCancel = nil
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        PickerLog.shared.add("didPickDocumentsAt: \(urls.map(\.lastPathComponent).joined(separator: ", "))")
        let handler = onPick
        finish()
        guard !urls.isEmpty else { return }
        var ready: [URL] = []
        var failures: [String] = []
        // A copy: iOS hands it in a temporary directory that can be purged at any moment, and it is
        // the archive the chain reads while the game runs.  Adopt it, then rename it into games/.
        for url in urls {
            guard copied else { ready.append(url); continue }
            do {
                let adopted = try TemporaryImportCleanup.adopt(url)
                // C2-C-1.6: route shader packs to pack import (APFS move) before keepInGames(),
                // otherwise they sit invisible in games/ and never install.
                let lower = adopted.lastPathComponent.lowercased()
                if lower.hasSuffix(".shaders.tar") || ShaderPackNames.isUnfinishedPackName(adopted.lastPathComponent) {
                    PickerLog.shared.add("copie adoptée (pack de shaders) → \(adopted.lastPathComponent)")
                    ready.append(adopted)
                    continue
                }
                let kept = try TemporaryImportCleanup.keepInGames(adopted)
                PickerLog.shared.add("copie adoptée → \(kept.lastPathComponent)")
                ready.append(kept)
            } catch {
                failures.append("\(url.lastPathComponent) : \(error.localizedDescription)")
            }
        }
        // Adopt temporary URLs immediately, but don't present a result over the closing picker.
        let deliver: () -> Void = { [ready, failures] in handler?(ready, failures) }
        if let transition = controller.transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { _ in DispatchQueue.main.async(execute: deliver) }) { return }
        if controller.presentingViewController != nil && !controller.isBeingDismissed {
            controller.dismiss(animated: true, completion: deliver)
        } else { DispatchQueue.main.async(execute: deliver) }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        PickerLog.shared.add("annulé par l'utilisateur")
        let handler = onCancel
        finish()
        handler?()
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        guard presentationController.presentedViewController === presented else { return }
        let handler = onCancel
        finish()
        handler?()
    }
}
