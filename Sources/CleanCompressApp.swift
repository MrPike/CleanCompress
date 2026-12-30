import AppKit
import SwiftUI
import Foundation
import UserNotifications

@MainActor
final class IdleQuit {
    private var pending: Task<Void, Never>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func schedule(after delay: Duration, action: @escaping @MainActor () -> Void) {
        cancel()
        pending = Task {
            do {
                try await Task.sleep(for: delay)
            } catch { return }
            guard !Task.isCancelled else { return }
            action()
        }
    }
}

#if !TESTING
@main
#endif
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: SettingsStore?
    private var settingsWindow: NSWindow?
    private var progressPanel: NSPanel?
    private var receivedSelection = false
    private var isCompressing = false
    private let pendingQuit = IdleQuit()
    private var notifications = 0

    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Register this delegate as the provider for the "Clean Compress"
        // service: the modern servicesProvider property, the legacy port
        // registration (name must match NSPortName in Info.plist), then
        // refresh the system services menu.
        NSApp.servicesProvider = self
        NSRegisterServicesProvider(self, "CleanCompress")
        NSUpdateDynamicServices()

        // A Finder service invocation delivers its request immediately after
        // launch. Only show the settings window for regular (user) launches.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self = self, !self.receivedSelection else { return }
            self.showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        do {
            try settings?.flush()
            return .terminateNow
        } catch {
            let alert = NSAlert(error: error)
            alert.messageText = "Could not save exclusions"
            alert.addButton(withTitle: "Keep Editing")
            alert.addButton(withTitle: "Quit Without Saving")
            return alert.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
        }
    }

    // Finder opens the selection in this app without changing file associations.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && $0.path != "/" }) else { return }
        receivedSelection = true
        compress(urls)
    }

    // MARK: - Finder service entry point

    @objc func cleanCompress(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>?) {
        pendingQuit.cancel()
        receivedSelection = true
        let urls = Self.fileURLs(from: pboard)
        guard !urls.isEmpty else {
            showAlert(title: "Clean Compress", message: "No files or folders were found in the selection.")
            quitIfHeadless(delay: 0.5)
            return
        }
        compress(urls)
    }

    private static func fileURLs(from pboard: NSPasteboard) -> [URL] {
        let filenamesType = NSPasteboard.PasteboardType("NSFilenamesPboardType")
        if let paths = pboard.propertyList(forType: filenamesType) as? [String], !paths.isEmpty {
            return paths.map { URL(fileURLWithPath: $0) }
        }
        if let objects = pboard.readObjects(forClasses: [NSURL.self], options: nil) {
            let urls = objects.compactMap { ($0 as? NSURL) as URL? }
            if !urls.isEmpty { return urls.allSatisfy(\.isFileURL) ? urls : [] }
        }
        // Modern file services may deliver the selection as plain-text paths
        // (Terminal's "New Terminal at Folder" reads public.plain-text).
        let textType = NSPasteboard.PasteboardType("public.plain-text")
        if let text = pboard.string(forType: textType) {
            let paths = text.split(whereSeparator: \.isNewline)
            guard paths.allSatisfy({ $0.hasPrefix("/") }) else { return [] }
            return paths.map { URL(fileURLWithPath: String($0)) }
        }
        return []
    }

    // MARK: - Compression

    func compress(_ urls: [URL]) {
        guard !isCompressing else {
            showAlert(title: "Clean Compress", message: "A compression is already in progress.")
            return
        }
        pendingQuit.cancel()
        let patterns: [String]
        do {
            try settings?.flush()
            patterns = try ExclusionConfig.load().enabledPatterns
        } catch {
            showAlert(title: "Check exclusion settings", message: error.localizedDescription)
            quitIfHeadless(delay: 0.5)
            return
        }
        isCompressing = true
        showProgress()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try CleanZip.createArchive(for: urls, excludedPatterns: patterns) }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isCompressing = false
                self.hideProgress()
                switch result {
                case .success(let zipURL):
                    NSWorkspace.shared.activateFileViewerSelecting([zipURL])
                    self.notify(body: "Created \(zipURL.lastPathComponent)")
                case .failure(let error):
                    self.showAlert(title: "Clean Compress failed", message: error.localizedDescription)
                    self.quitIfHeadless(delay: 0.5)
                }
            }
        }
    }

    // MARK: - Settings window

    func showSettings() {
        pendingQuit.cancel()
        if settingsWindow == nil {
            let store = SettingsStore()
            settings = store
            let hosting = NSHostingController(rootView: SettingsView(store: store))
            let window = NSWindow(contentViewController: hosting)
            window.title = "Clean Compress"
            // Modern frameless look: traffic lights float over the content,
            // and the window can be dragged by its background.
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = .clear
            window.contentMinSize = NSSize(width: 540, height: 450)
            window.setContentSize(NSSize(width: 580, height: 570))
            window.center()
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    // MARK: - Progress panel

    private func showProgress() {
        if progressPanel == nil {
            let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 90),
                                styleMask: [.titled], backing: .buffered, defer: false)
            panel.title = "Clean Compress"
            panel.level = .floating

            let label = NSTextField(labelWithString: "Compressing, excluding Mac junk…")
            label.frame = NSRect(x: 20, y: 52, width: 240, height: 18)
            panel.contentView?.addSubview(label)

            let indicator = NSProgressIndicator(frame: NSRect(x: 20, y: 24, width: 240, height: 16))
            indicator.style = .bar
            indicator.isIndeterminate = true
            indicator.controlSize = .small
            indicator.startAnimation(nil)
            panel.contentView?.addSubview(indicator)

            panel.center()
            progressPanel = panel
        }
        progressPanel?.orderFrontRegardless()
    }

    private func hideProgress() {
        progressPanel?.orderOut(nil)
    }

    // MARK: - Feedback

    private func showAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func notify(body: String) {
        notifications += 1
        Task {
            await Self.postNotification(body)
            notifications -= 1
            quitIfHeadless(delay: 1.5)
        }
    }

    private nonisolated static func postNotification(_ body: String) async {
        let centre = UNUserNotificationCenter.current()
        do {
            switch await centre.notificationSettings().authorizationStatus {
            case .notDetermined:
                guard try await centre.requestAuthorization(options: [.alert, .sound]) else { return }
            case .authorized, .provisional, .ephemeral:
                break
            default:
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "Clean Compress"
            content.body = body
            content.sound = .default
            try await centre.add(UNNotificationRequest(identifier: UUID().uuidString,
                                                      content: content, trigger: nil))
        } catch {
            NSLog("Could not post notification: %@", error.localizedDescription)
        }
    }

    private func quitIfHeadless(delay: TimeInterval) {
        pendingQuit.schedule(after: .seconds(delay)) { [weak self] in
            guard let self, !isCompressing, notifications == 0,
                  settingsWindow?.isVisible != true else { return }
            NSApp.terminate(nil)
        }
    }
}
