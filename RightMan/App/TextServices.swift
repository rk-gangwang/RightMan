import AppKit
import os
import RightManKit

/// NSServices entry points. These are discovered through AppDelegate (the
/// application's `servicesProvider`); selectors and payload type names come
/// from RightMan/Info.plist.
extension AppDelegate {
    private var serviceLogger: Logger { Logger(subsystem: "com.rightman.app", category: "services") }

    @objc func doBaiduTranslate(_ pboard: NSPasteboard, userData: String,
                                error: AutoreleasingUnsafeMutablePointer<NSString>) {
        translate(pboard, provider: .baidu, error: error)
    }

    @objc func doGoogleTranslate(_ pboard: NSPasteboard, userData: String,
                                 error: AutoreleasingUnsafeMutablePointer<NSString>) {
        translate(pboard, provider: .google, error: error)
    }

    @objc func doMakeQRCode(_ pboard: NSPasteboard, userData: String,
                            error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let started = DispatchTime.now().uptimeNanoseconds
        guard let text = serviceText(from: pboard) else {
            failService(error, key: .serviceNoText,
                        log: "service qrcode rejected code=emptyText")
            return
        }
        switch QRCodeGenerator.pngData(for: text) {
        case .success(let png):
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let wrote = pasteboard.setData(png, forType: .png)
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            if wrote {
                serviceLogger.info("service qrcode wrote=1 bytes=\(png.count, privacy: .public) durationMs=\(elapsed)")
            } else {
                failService(error, key: .serviceQRClipboardFailed,
                            log: "service qrcode failed code=clipboardWrite durationMs=\(elapsed)")
            }
        case .failure(let failure):
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            let key: L10nKey = failure == .emptyText
                ? .serviceNoText : .serviceQRGenerationFailed
            failService(error, key: key,
                        log: "service qrcode failed code=generation durationMs=\(elapsed)")
        }
    }

    private func translate(_ pboard: NSPasteboard, provider: TranslationProvider,
                           error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let started = DispatchTime.now().uptimeNanoseconds
        guard let text = serviceText(from: pboard),
              let url = TranslationURLBuilder.url(for: text, provider: provider) else {
            failService(error, key: .serviceNoText,
                        log: "service translation \(provider.rawValue) rejected code=emptyText")
            return
        }
        let opened = NSWorkspace.shared.open(url)
        let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        if opened {
            serviceLogger.info("service translation \(provider.rawValue, privacy: .public) opened=1 durationMs=\(elapsed)")
        } else {
            failService(error, key: .serviceOpenBrowserFailed,
                        log: "service translation \(provider.rawValue) failed code=openBrowser durationMs=\(elapsed)")
        }
    }

    /// Only the text/plain payload is consumed; the caller's pasteboard is
    /// never logged. Whitespace-only selections are treated as empty, while a
    /// non-empty selection is passed on byte-for-byte (including newlines and
    /// leading/trailing whitespace).
    private func serviceText(from pasteboard: NSPasteboard) -> String? {
        guard let text = pasteboard.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    private func failService(_ error: AutoreleasingUnsafeMutablePointer<NSString>,
                             key: L10nKey, log message: String) {
        let detail = L10n.string(key)
        error.pointee = detail as NSString
        serviceLogger.error("\(message, privacy: .public)")
        // AppKit only logs the NSServices error pointer; it does not present
        // it in a window. Show our own localized alert so an empty-selection
        // or generation failure is actually visible to the user.
        DispatchQueue.main.async { [weak self] in
            self?.presentServiceFailure(detail)
        }
    }

    private func presentServiceFailure(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.addButton(withTitle: L10n.string(.okButton))
        NSApp.activate(ignoringOtherApps: true)
        _ = alert.runModal()
    }
}
