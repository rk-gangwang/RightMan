import AppKit
import os
import RightManKit

/// Dispatches a clicked menu item: new files, directory transfers, favourites,
/// and (Step 4) the remaining file operations.
final class ActionRouter {
    static let shared = ActionRouter()
    private let logger = Logger(subsystem: "com.rightman.app", category: "actions")
    private let operationQueue = DispatchQueue(label: "com.rightman.app.file-actions",
                                               qos: .userInitiated)

    func perform(payload: MenuPayload) {
        if payload.actionID.hasPrefix("newFile.") {
            performNewFile(payload)
        } else if payload.actionID == TransferMenuActions.sendToCustomDestination {
            performCustomDestinationTransfer(payload, mode: .move, tool: .sendTo)
        } else if payload.actionID == TransferMenuActions.copyToCustomDestination {
            performCustomDestinationTransfer(payload, mode: .copy, tool: .copyTo)
        } else if payload.actionID.hasPrefix("sendTo.") {
            performTransfer(payload, mode: .move, idPrefix: "sendTo.", tool: .sendTo)
        } else if payload.actionID.hasPrefix("copyTo.") {
            performTransfer(payload, mode: .copy, idPrefix: "copyTo.", tool: .copyTo)
        } else if payload.actionID.hasPrefix("favorites.") {
            performFavorite(payload)
        } else if payload.actionID == "copyPath" {
            performCopyPath(payload)
        } else if payload.actionID == "cut" {
            performCut(payload)
        } else if payload.actionID == "paste" {
            performPaste(payload)
        } else if payload.actionID == "hideSelected" {
            performVisibility(payload, action: .hide, allDirectChildren: false)
        } else if payload.actionID == "showSelected" {
            performVisibility(payload, action: .show, allDirectChildren: false)
        } else if payload.actionID == "hideAll" {
            performVisibility(payload, action: .hide, allDirectChildren: true)
        } else if payload.actionID == "showAll" {
            performVisibility(payload, action: .show, allDirectChildren: true)
        } else if payload.actionID == "delete" {
            performDelete(payload)
        } else if payload.actionID.hasPrefix("openIn.") {
            performOpenIn(payload)
        } else {
            logger.info("action \(payload.actionID, privacy: .public) is not implemented yet")
        }
    }

    private func performNewFile(_ payload: MenuPayload) {
        guard let directory = payload.urls.first else {
            logger.error("new-file action had no target directory")
            return
        }
        guard let store = SharedConfigStore.defaultStore() else {
            showFailure(NewFileError.targetUnavailable, directory: directory)
            return
        }

        let id = String(payload.actionID.dropFirst("newFile.".count))
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let config = store.loadConfig()
            guard config.isToolEnabled(.newFile) else {
                self?.logger.error("newFile skipped=toolDisabled id=\(id, privacy: .public)")
                return
            }
            guard let item = config.newFileItems.first(where: { $0.id == id }), item.enabled else {
                DispatchQueue.main.async {
                    self?.showMissingTemplate()
                }
                return
            }
            let result = Result { try NewFileService.create(item: item, in: directory, store: store) }
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            switch result {
            case .success(let createdURL):
                self?.logger.info("newFile id=\(id, privacy: .public) created count=1 durationMs=\(elapsed)")
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if NewFileSelectionService.reveal(createdURL) {
                        self.logger.info("newFile id=\(id, privacy: .public) selectedInFinder=true")
                    } else {
                        self.logger.info("newFile id=\(id, privacy: .public) selectedInFinder=false reason=fileMissing")
                    }
                }
            case .failure(let error):
                self?.logger.error("newFile id=\(id, privacy: .public) failed code=\(Self.logCode(for: error), privacy: .public) durationMs=\(elapsed)")
                DispatchQueue.main.async {
                    self?.showFailure(error, directory: directory)
                }
            }
        }
    }

    private func performTransfer(_ payload: MenuPayload, mode: DirectoryTransferMode,
                                 idPrefix: String, tool: ToolKind) {
        let sources = payload.urls
        guard !sources.isEmpty else {
            logger.error("directory transfer had no selected items")
            return
        }
        guard let store = SharedConfigStore.defaultStore() else {
            showDirectoryUnavailable(kind: .sendTo)
            return
        }

        let id = String(payload.actionID.dropFirst(idPrefix.count))
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let config = store.loadConfig()
            guard config.isToolEnabled(tool),
                  let destination = config.sendDestinations.first(where: { $0.id == id }) else {
                self?.logger.error("transfer tool=\(tool.rawValue, privacy: .public) skipped=destinationMissing")
                DispatchQueue.main.async { self?.showDirectoryUnavailable(kind: .sendTo) }
                return
            }

            let target = URL(fileURLWithPath: destination.path, isDirectory: true)
            self?.finishTransfer(sources: sources, target: target, mode: mode,
                                 logID: id, started: started)
        }
    }

    /// The last item in both transfer submenus. It asks for a folder with an
    /// open panel, then applies the same move/copy service as a configured
    /// destination. The chosen folder is deliberately one-off and never saved
    /// to sendDestinations.
    private func performCustomDestinationTransfer(_ payload: MenuPayload,
                                                 mode: DirectoryTransferMode,
                                                 tool: ToolKind) {
        let sources = payload.urls
        guard !sources.isEmpty else {
            logger.error("custom destination transfer had no selected items")
            return
        }
        guard let store = SharedConfigStore.defaultStore() else {
            showDirectoryUnavailable(kind: tool)
            return
        }

        // NSAlert/NSOpenPanel must be created and run on the main thread.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard store.loadConfig().isToolEnabled(tool) else {
                self.logger.error("transfer custom skipped=toolDisabled")
                self.showDirectoryUnavailable(kind: tool)
                return
            }

            let panel = NSOpenPanel()
            panel.title = L10n.string(mode == .move
                                      ? .customDestinationTitleMove
                                      : .customDestinationTitleCopy)
            panel.message = L10n.string(mode == .move
                                        ? .customDestinationMessageMove
                                        : .customDestinationMessageCopy)
            panel.prompt = L10n.string(mode == .move
                                       ? .transferVerbMove : .transferVerbCopy)
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = true
            panel.directoryURL = payload.originDirectory
                ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first

            guard let target = self.runOpenPanel(panel) else {
                self.logger.info("transfer custom cancelled count=\(sources.count)")
                return
            }

            let started = DispatchTime.now().uptimeNanoseconds
            self.operationQueue.async { [weak self] in
                guard store.loadConfig().isToolEnabled(tool) else {
                    self?.logger.error("transfer custom skipped=toolDisabled")
                    DispatchQueue.main.async {
                        self?.showDirectoryUnavailable(kind: tool)
                    }
                    return
                }
                self?.finishTransfer(sources: sources, target: target, mode: mode,
                                     logID: "custom", started: started)
            }
        }
    }

    /// Runs on `operationQueue`. Reports only failures through a floating
    /// alert, matching the existing configured-destination transfer behavior.
    private func finishTransfer(sources: [URL], target: URL,
                                mode: DirectoryTransferMode,
                                logID: String, started: UInt64) {
        let report = DirectoryTransferService.transfer(sources, to: target, mode: mode)
        let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
        let operation = mode == .move ? "move" : "copy"
        if report.failures.isEmpty {
            logger.info("\(operation, privacy: .public) id=\(logID, privacy: .public) succeeded=\(report.succeededCount) failed=0 durationMs=\(elapsed)")
        } else {
            let codes = report.failures.map { $0.error.logCode }.joined(separator: ",")
            logger.error("\(operation, privacy: .public) id=\(logID, privacy: .public) succeeded=\(report.succeededCount) failed=\(report.failedCount) codes=\(codes, privacy: .public) durationMs=\(elapsed)")
            DispatchQueue.main.async { [weak self] in
                self?.showTransferReport(report, mode: mode, target: target)
            }
        }
    }

    private func performFavorite(_ payload: MenuPayload) {
        let originDirectory = payload.originDirectory
        guard let store = SharedConfigStore.defaultStore() else {
            showDirectoryUnavailable(kind: .favorites)
            return
        }
        let id = String(payload.actionID.dropFirst("favorites.".count))
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let config = store.loadConfig()
            guard config.isToolEnabled(.favorites),
                  let item = config.favoriteDirectories.first(where: { $0.id == id }) else {
                self?.logger.error("favorites skipped=destinationMissing")
                DispatchQueue.main.async { self?.showDirectoryUnavailable(kind: .favorites) }
                return
            }

            let url = URL(fileURLWithPath: item.path, isDirectory: true)
            var isDirectory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory)
            guard exists, isDirectory.boolValue else {
                let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                self?.logger.error("favorites id=\(id, privacy: .public) failed code=pathUnavailable durationMs=\(elapsed)")
                DispatchQueue.main.async {
                    self?.showFavoriteUnavailable(title: item.title, path: item.path)
                }
                return
            }

            // If the window that opened the menu already shows this folder,
            // reuse it instead of spawning another Finder window.
            if let originDirectory,
               originDirectory.resolvingSymlinksInPath().standardizedFileURL.path
                    == url.resolvingSymlinksInPath().standardizedFileURL.path {
                let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                self?.logger.info("favorites id=\(id, privacy: .public) alreadyOpen durationMs=\(elapsed)")
                return
            }

            DispatchQueue.main.async {
                let opened = NSWorkspace.shared.open(url)
                let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
                if opened {
                    self?.logger.info("favorites id=\(id, privacy: .public) opened durationMs=\(elapsed)")
                } else {
                    self?.logger.error("favorites id=\(id, privacy: .public) failed code=openFailed durationMs=\(elapsed)")
                    self?.showFavoriteOpenFailed(title: item.title, path: item.path)
                }
            }
        }
    }

    // MARK: Step 4 file operations

    private func performCopyPath(_ payload: MenuPayload) {
        guard !payload.urls.isEmpty else {
            logger.error("copyPath had no target")
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let copied = pasteboard.setString(PathClipboard.text(for: payload.urls), forType: .string)
        if copied {
            logger.info("copyPath count=\(payload.urls.count)")
        } else {
            logger.error("copyPath failed code=pasteboardWriteFailed count=\(payload.urls.count)")
        }
    }

    private func performCut(_ payload: MenuPayload) {
        guard !payload.isContainer else {
            logger.error("cut arrived in a container context")
            return
        }
        let urls = payload.urls
        guard !urls.isEmpty else {
            logger.error("cut had no selected item")
            return
        }
        guard let store = SharedConfigStore.defaultStore() else {
            showCutStorageUnavailable()
            return
        }
        let changeCount = NSPasteboard.general.changeCount
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let config = store.loadConfig()
            guard config.isToolEnabled(.cut) else {
                self?.logger.error("cut skipped=toolDisabled")
                DispatchQueue.main.async { self?.showCutToolDisabled() }
                return
            }
            let result = CutPasteService.saveCut(urls: urls, changeCount: changeCount,
                                                  store: store)
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            switch result {
            case .success(let state):
                self?.logger.info("cut saved count=\(state.paths.count) durationMs=\(elapsed)")
            case .failure(let error):
                self?.logger.error("cut failed code=\(error.logCode, privacy: .public) durationMs=\(elapsed)")
                DispatchQueue.main.async { self?.showCutFailure(error) }
            }
        }
    }

    private func performPaste(_ payload: MenuPayload) {
        guard payload.isContainer, let target = payload.urls.first else {
            logger.error("paste arrived without a container target")
            return
        }
        guard let store = SharedConfigStore.defaultStore() else {
            showCutStorageUnavailable()
            return
        }
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let config = store.loadConfig()
            guard config.isToolEnabled(.cut) else {
                self?.logger.error("paste skipped=toolDisabled")
                DispatchQueue.main.async { self?.showCutToolDisabled() }
                return
            }
            guard config.isToolEnabled(.paste) else {
                self?.logger.error("paste skipped=functionDisabled")
                return
            }

            // Re-read the changeCount at execution time, not when the menu was
            // built: another paste or an unrelated copy in between invalidates
            // this state.
            let changeCount = NSPasteboard.general.changeCount
            let result = CutPasteService.paste(to: target, changeCount: changeCount, store: store)
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            switch result {
            case .noState:
                self?.logger.info("paste skipped=noState durationMs=\(elapsed)")
                DispatchQueue.main.async { self?.showCutStateGone() }
            case .invalid(let reason, let stateClearFailed):
                self?.logger.error("paste invalid reason=\(reason.logCode, privacy: .public) stateClearFailed=\(stateClearFailed) durationMs=\(elapsed)")
                DispatchQueue.main.async {
                    self?.showCutStateInvalid(reason, stateClearFailed: stateClearFailed)
                }
            case .moved(let report, let remainingCount, let stateUpdateFailed):
                let codes = report.failures.map(\.error.logCode).joined(separator: ",")
                if report.failures.isEmpty && !stateUpdateFailed {
                    self?.logger.info("paste succeeded count=\(report.succeededCount) durationMs=\(elapsed)")
                } else {
                    self?.logger.error("paste succeeded=\(report.succeededCount) failed=\(report.failedCount) codes=\(codes, privacy: .public) remaining=\(remainingCount) stateUpdateFailed=\(stateUpdateFailed) durationMs=\(elapsed)")
                    DispatchQueue.main.async {
                        self?.showPasteReport(report, target: target,
                                              remainingCount: remainingCount,
                                              stateUpdateFailed: stateUpdateFailed)
                    }
                }
            }
        }
    }

    private func performVisibility(_ payload: MenuPayload,
                                   action: FileVisibilityAction,
                                   allDirectChildren: Bool) {
        guard !payload.urls.isEmpty else {
            logger.error("visibility action had no target")
            return
        }
        let actionID = payload.actionID
        let urls = payload.urls
        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let report: FileVisibilityReport
            if allDirectChildren {
                guard let directory = urls.first else { return }
                report = FileVisibilityService.setDirectChildren(of: directory, action: action)
            } else {
                report = FileVisibilityService.set(action, for: urls)
            }
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            if report.failedCount == 0 {
                self?.logger.info("visibility action=\(actionID, privacy: .public) succeeded=\(report.succeededCount) failed=0 durationMs=\(elapsed)")
            } else {
                let codes = report.failures.map(\.error.logCode).joined(separator: ",")
                self?.logger.error("visibility action=\(actionID, privacy: .public) succeeded=\(report.succeededCount) failed=\(report.failedCount) codes=\(codes, privacy: .public) durationMs=\(elapsed)")
                DispatchQueue.main.async {
                    self?.showVisibilityReport(report, action: action,
                                               allDirectChildren: allDirectChildren)
                }
            }
        }
    }

    private func performDelete(_ payload: MenuPayload) {
        guard !payload.isContainer else {
            logger.error("delete arrived in a container context")
            return
        }
        let urls = payload.urls
        guard !urls.isEmpty else {
            logger.error("delete had no selected item")
            return
        }
        // Return from the menu action before opening a modal sheet. This keeps
        // Finder's menu invocation responsive while the confirmation is shown.
        DispatchQueue.main.async { [weak self] in
            self?.confirmAndPerformDelete(urls)
        }
    }

    private func confirmAndPerformDelete(_ urls: [URL]) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = PermanentDeletePrompt.message(itemCount: urls.count)
        alert.informativeText = PermanentDeletePrompt.informativeText
        alert.addButton(withTitle: L10n.string(.cancelButton))
        alert.addButton(withTitle: L10n.string(.deleteConfirmButton))
        // The first button is the default. Keep cancelling as the Return
        // action; the destructive button must only respond to an explicit click.
        alert.buttons.first?.keyEquivalent = "\r"
        alert.buttons.last?.keyEquivalent = ""
        let response = runModalAlert(alert)
        guard response == .alertSecondButtonReturn else {
            logger.info("delete cancelled count=\(urls.count)")
            return
        }

        let started = DispatchTime.now().uptimeNanoseconds
        operationQueue.async { [weak self] in
            let report = PermanentDeleteService.delete(urls)
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            if report.failedCount == 0 {
                self?.logger.info("delete succeeded=\(report.succeededCount) failed=0 durationMs=\(elapsed)")
            } else {
                let codes = report.failures.map(\.error.logCode).joined(separator: ",")
                self?.logger.error("delete succeeded=\(report.succeededCount) failed=\(report.failedCount) codes=\(codes, privacy: .public) durationMs=\(elapsed)")
                DispatchQueue.main.async { self?.showDeleteReport(report) }
            }
        }
    }

    private func performOpenIn(_ payload: MenuPayload) {
        let appID = String(payload.actionID.dropFirst("openIn.".count))
        guard let app = OpenInApps.app(id: appID) else {
            logger.error("openIn unknownApp id=\(appID, privacy: .public)")
            return
        }
        let context: MenuContext
        if payload.isContainer {
            guard let target = payload.urls.first else {
                logger.error("openIn had no target directory")
                return
            }
            context = .container(url: target)
        } else {
            context = .items(urls: payload.urls)
        }
        guard let directory = OpenInPathResolver.targetDirectory(for: context) else {
            logger.error("openIn skipped=ambiguousDirectory")
            DispatchQueue.main.async { self.showOpenInAmbiguousSelection() }
            return
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            logger.error("openIn failed=directoryUnavailable")
            DispatchQueue.main.async { [weak self] in
                self?.showOpenInDirectoryUnavailable(directory)
            }
            return
        }
        guard let appURL = app.bundleIdentifiers.lazy.compactMap({
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)
        }).first else {
            logger.error("openIn failed=appUnavailable id=\(app.id, privacy: .public)")
            DispatchQueue.main.async { [weak self] in
                self?.showOpenInAppUnavailable(title: app.title)
            }
            return
        }

        let started = DispatchTime.now().uptimeNanoseconds
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.open([directory], withApplicationAt: appURL,
                                configuration: configuration) { [weak self] _, error in
            let elapsed = (DispatchTime.now().uptimeNanoseconds - started) / 1_000_000
            if let error {
                self?.logger.error("openIn failed id=\(app.id, privacy: .public) code=openURLFailed durationMs=\(elapsed)")
                DispatchQueue.main.async {
                    self?.showOpenInFailure(appTitle: app.title, directory: directory,
                                            reason: error.localizedDescription)
                }
            } else {
                self?.logger.info("openIn opened id=\(app.id, privacy: .public) method=url durationMs=\(elapsed)")
            }
        }
    }

    // MARK: Step 4 alerts

    private func showCutStorageUnavailable() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.alertCutStorageTitle)
        alert.informativeText = L10n.string(.alertCutStorageMessage)
        present(alert)
    }

    private func showCutToolDisabled() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.alertCutDisabledTitle)
        alert.informativeText = L10n.string(.alertCutDisabledMessage)
        present(alert)
    }

    private func showCutFailure(_ error: CutOperationError) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.alertCutFailureTitle)
        let guidance: String
        if case .stateSaveFailed = error {
            guidance = L10n.string(.cutGuidanceStorage)
        } else {
            guidance = L10n.string(.cutGuidanceMissing)
        }
        alert.informativeText = "\(error.errorDescription ?? L10n.string(.cutFailureFallback))\n\n\(guidance)"
        present(alert)
    }

    private func showCutStateGone() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.cutStateInvalidTitle)
        alert.informativeText = L10n.string(.cutStateGoneMessage)
        present(alert)
    }

    func showCutStateInvalid(_ reason: CutStateInvalidReason,
                             stateClearFailed: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.cutStateInvalidTitle)
        var detail = L10n.format(.cutStateInvalidMessage, reason.message)
        if stateClearFailed {
            detail += "\n\n" + L10n.string(.cutStateClearFailedSuffix)
        }
        alert.informativeText = detail
        present(alert)
    }

    private func showPasteReport(_ report: DirectoryTransferReport, target: URL,
                                 remainingCount: Int, stateUpdateFailed: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        if report.failures.isEmpty {
            alert.messageText = L10n.string(.cutStateUpdateFailedTitle)
            alert.informativeText = L10n.format(.cutStateUpdateFailedMessage,
                                                String(report.succeededCount))
            present(alert)
            return
        }

        alert.messageText = report.succeededCount == 0
            ? L10n.string(.pasteFailedTitle)
            : L10n.string(.pastePartialTitle)
        let lines = report.failures.prefix(8).map {
            L10n.format(.failureLine, $0.source.lastPathComponent, $0.error.localizedDescription)
        }.joined(separator: "\n")
        let remainder = report.failedCount > 8
            ? L10n.format(.moreFailures, String(report.failedCount - 8)) : ""
        var detail = L10n.format(.movedReportCounts,
                                 String(report.succeededCount), String(report.failedCount))
        detail += "\n" + L10n.format(.targetLine, target.path)
        detail += "\n\n\(lines)\(remainder)"
        if stateUpdateFailed {
            detail += "\n\n" + L10n.string(.cutStateUpdateFailedSuffix)
        } else if remainingCount > 0 {
            detail += "\n\n" + L10n.format(.pasteRemainingSuffix, String(remainingCount))
        } else {
            detail += "\n\n" + L10n.string(.pasteInvalidSuffix)
        }
        alert.informativeText = detail
        present(alert)
    }

    private func showVisibilityReport(_ report: FileVisibilityReport,
                                      action: FileVisibilityAction,
                                      allDirectChildren: Bool) {
        let verb = action.verb
        let scope = L10n.string(allDirectChildren ? .scopeAllInFolder : .scopeSelected)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = report.succeededCount == 0
            ? L10n.format(.visibilityFailedAll, verb, scope)
            : L10n.format(.visibilityFailedPartial, verb)
        let lines = report.failures.prefix(8).map {
            L10n.format(.failureLine, $0.url.lastPathComponent,
                        $0.error.errorDescription ?? L10n.string(.unknownError))
        }.joined(separator: "\n")
        let remainder = report.failedCount > 8
            ? L10n.format(.moreFailures, String(report.failedCount - 8)) : ""
        let summaryKey: L10nKey = action == .hide ? .visibilitySummaryHide : .visibilitySummaryShow
        alert.informativeText = L10n.format(summaryKey, String(report.succeededCount),
                                            String(report.failedCount))
            + "\n\n\(lines)\(remainder)"
        present(alert)
    }

    private func showDeleteReport(_ report: PermanentDeleteReport) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = report.succeededCount == 0
            ? L10n.string(.deleteFailedAll)
            : L10n.string(.deleteFailedPartial)
        let lines = report.failures.prefix(8).map {
            L10n.format(.failureLine, $0.url.lastPathComponent,
                        $0.error.errorDescription ?? L10n.string(.unknownError))
        }.joined(separator: "\n")
        let remainder = report.failedCount > 8
            ? L10n.format(.moreFailures, String(report.failedCount - 8)) : ""
        alert.informativeText = L10n.format(.deleteSummary, String(report.succeededCount),
                                            String(report.failedCount))
            + "\n\n\(lines)\(remainder)"
        present(alert)
    }

    private func showOpenInAmbiguousSelection() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.openInAmbiguousTitle)
        alert.informativeText = L10n.string(.openInAmbiguousMessage)
        present(alert)
    }

    private func showOpenInDirectoryUnavailable(_ directory: URL) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.pathUnavailable)
        alert.informativeText = L10n.format(.openInDirectoryUnavailableMessage, directory.path)
        present(alert)
    }

    private func showOpenInAppUnavailable(title: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.format(.openInAppMissingTitle, title)
        alert.informativeText = L10n.string(.openInAppMissingMessage)
        present(alert)
    }

    private func showOpenInFailure(appTitle: String, directory: URL, reason: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.format(.openInAppFailureTitle, appTitle)
        alert.informativeText = L10n.format(.openInAppFailureMessage, directory.path, reason)
        present(alert)
    }

    /// The menu is rebuilt on every right-click, but guard against a stale
    /// item being disabled or removed between opening the menu and clicking.
    private func showMissingTemplate() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.newFileFailedTitle)
        alert.informativeText = L10n.string(.missingTemplateMessage)
        present(alert)
    }

    private func showDirectoryUnavailable(kind: ToolKind) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.pathUnavailable)
        switch kind {
        case .sendTo, .copyTo:
            alert.informativeText = L10n.string(.directoryUnavailableTransferMessage)
        case .favorites:
            alert.informativeText = L10n.string(.directoryUnavailableFavoritesMessage)
        default:
            break
        }
        present(alert)
    }

    private func showTransferReport(_ report: DirectoryTransferReport,
                                    mode: DirectoryTransferMode, target: URL) {
        let verb = mode == .move
            ? L10n.string(.transferVerbMove) : L10n.string(.transferVerbCopy)
        let alert = NSAlert()
        alert.alertStyle = .warning
        let allErrors = report.failures.map(\.error)
        let commonError = report.succeededCount == 0 ? allErrors.first : nil
        let allHaveSameError = commonError != nil && allErrors.allSatisfy { $0 == commonError }

        if allHaveSameError, let error = commonError {
            switch error {
            case .targetUnavailable, .targetNotDirectory:
                alert.messageText = L10n.string(.pathUnavailable)
                alert.informativeText = L10n.format(.transferTargetUnavailableMessage, target.path)
                return present(alert)
            case .targetNotWritable:
                alert.messageText = L10n.format(.transferFailedTitle, verb)
                alert.informativeText = L10n.format(.transferNotWritableMessage, target.path)
                return present(alert)
            case .sameDirectory:
                alert.messageText = L10n.format(.transferFailedTitle, verb)
                alert.informativeText = L10n.format(.transferSameDirectoryMessage, target.path)
                return present(alert)
            case .destinationInsideSource:
                alert.messageText = L10n.format(.transferFailedTitle, verb)
                alert.informativeText = L10n.format(.transferInsideSourceMessage, target.path)
                return present(alert)
            default:
                break
            }
        }

        switch (mode, report.succeededCount == 0) {
        case (.move, true): alert.messageText = L10n.string(.transferFailedAllMove)
        case (.move, false): alert.messageText = L10n.string(.transferFailedPartialMove)
        case (.copy, true): alert.messageText = L10n.string(.transferFailedAllCopy)
        case (.copy, false): alert.messageText = L10n.string(.transferFailedPartialCopy)
        }
        let lines = report.failures.prefix(8).map {
            L10n.format(.failureLine, $0.source.lastPathComponent, $0.error.localizedDescription)
        }.joined(separator: "\n")
        let remainder = report.failedCount > 8
            ? L10n.format(.moreFailures, String(report.failedCount - 8)) : ""
        let summaryKey: L10nKey = mode == .move ? .transferSummaryMove : .transferSummaryCopy
        var detail = L10n.format(summaryKey, String(report.succeededCount),
                                 String(report.failedCount))
        detail += "\n" + L10n.format(.targetLine, target.path)
        alert.informativeText = detail + "\n\n\(lines)\(remainder)"
        present(alert)
    }

    private func showFavoriteUnavailable(title: String, path: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.pathUnavailable)
        alert.informativeText = L10n.format(.favoriteUnavailableMessage, title, path)
        present(alert)
    }

    private func showFavoriteOpenFailed(title: String, path: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.favoriteOpenFailedTitle)
        alert.informativeText = L10n.format(.favoriteOpenFailedMessage, title, path)
        present(alert)
    }

    private func present(_ alert: NSAlert) {
        alert.addButton(withTitle: L10n.string(.okButton))
        _ = runModalAlert(alert)
    }

    /// Opens a one-off folder chooser from the background extension using the
    /// same temporary-accessory/floating-window approach as runModalAlert.
    private func runOpenPanel(_ panel: NSOpenPanel) -> URL? {
        let previousPolicy = NSApp.activationPolicy()
        let changedPolicy = previousPolicy == .prohibited
            && NSApp.setActivationPolicy(.accessory)
        panel.level = .floating
        panel.collectionBehavior.insert(.fullScreenAuxiliary)
        NSApp.activate(ignoringOtherApps: true)
        panel.orderFrontRegardless()
        let response = panel.runModal()
        if changedPolicy {
            _ = NSApp.setActivationPolicy(previousPolicy)
        }
        return response == .OK ? panel.url : nil
    }

    /// Shows an alert above Finder. A Finder Sync extension runs as a
    /// background process; activating it does not reliably raise its modal
    /// alert above Finder's window, so use a floating window ordered front.
    private func runModalAlert(_ alert: NSAlert) -> NSApplication.ModalResponse {
        // A background-only extension cannot become the active app. Temporarily
        // allowing an accessory activation policy lets the floating alert
        // receive keyboard input as a key window, then restores the extension's
        // headless policy when the modal ends.
        let previousPolicy = NSApp.activationPolicy()
        let changedPolicy = previousPolicy == .prohibited
            && NSApp.setActivationPolicy(.accessory)
        let window = alert.window
        window.level = .floating
        window.collectionBehavior.insert(.fullScreenAuxiliary)
        NSApp.activate(ignoringOtherApps: true)
        window.orderFrontRegardless()
        let response = alert.runModal()
        if changedPolicy {
            _ = NSApp.setActivationPolicy(previousPolicy)
        }
        return response
    }

    private func showFailure(_ error: Error, directory: URL) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L10n.string(.newFileFailedTitle)
        let detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        var guidance = L10n.string(.newFileGuidanceDefault)
        if let newFileError = error as? NewFileError {
            switch newFileError {
            case .targetNotWritable:
                guidance = L10n.string(.newFileGuidanceNotWritable)
            case .targetUnavailable, .notDirectory:
                guidance = L10n.string(.newFileGuidanceMissing)
            case .templateMissing, .templateUnavailable, .templateReadFailed:
                guidance = L10n.string(.newFileGuidanceTemplate)
            case .creationFailed, .writeFailed:
                guidance = L10n.string(.newFileGuidanceDisk)
            default:
                break
            }
        }
        alert.informativeText = L10n.format(.newFileFailureDetail, detail,
                                            directory.path, guidance)
        present(alert)
    }

    private static func logCode(for error: Error) -> String {
        guard let error = error as? NewFileError else {
            return String(describing: type(of: error))
        }
        switch error {
        case .invalidExtension: return "invalidExtension"
        case .targetUnavailable: return "targetUnavailable"
        case .notDirectory: return "notDirectory"
        case .targetNotWritable: return "targetNotWritable"
        case .creationFailed: return "creationFailed"
        case .writeFailed: return "writeFailed"
        case .templateUnavailable: return "templateUnavailable"
        case .templateMissing: return "templateMissing"
        case .templateTooLarge: return "templateTooLarge"
        case .noExtension: return "noExtension"
        case .invalidSourceFile: return "invalidSourceFile"
        case .templateReadFailed: return "templateReadFailed"
        case .customDeleteNotAllowed: return "customDeleteNotAllowed"
        }
    }
}
