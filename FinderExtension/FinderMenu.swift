import AppKit
import FinderSync

final class FinderMenu: FIFinderSync {
    private nonisolated let selection: @Sendable () -> [URL]?
    private nonisolated let open: @MainActor @Sendable ([URL]) -> Void

    override init() {
        selection = { FIFinderSyncController.default().selectedItemURLs() }
        open = { Self.openInApp($0) }
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    #if TESTING
    init(selection: @escaping @Sendable () -> [URL]?,
         open: @escaping @MainActor @Sendable ([URL]) -> Void) {
        self.selection = selection
        self.open = open
        super.init()
    }
    #endif

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems else { return nil }
        return Self.makeMenu(for: menuKind, selection: selection())
    }

    static func makeMenu(for kind: FIMenuKind, selection: [URL]?) -> NSMenu? {
        guard kind == .contextualMenuForItems, let selection, !selection.isEmpty,
              selection.allSatisfy({ $0.isFileURL && $0.path != "/" }) else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: "Clean Compress", action: #selector(compress(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)
        return menu
    }

    static func hostURL(for bundle: URL) -> URL {
        // App.app/Contents/PlugIns/FinderExtension.appex
        bundle.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    // Finder invokes actions on its XPC queue. Read the selection before returning.
    @objc nonisolated func compress(_ sender: Any?) {
        guard let urls = selection(), !urls.isEmpty else { return }
        Task { @MainActor [open] in open(urls) }
    }

    @MainActor private static func openInApp(_ urls: [URL]) {
        let app = Self.hostURL(for: Bundle.main.bundleURL)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.promptsUserIfNeeded = false
        configuration.allowsRunningApplicationSubstitution = false
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async {
                    let alert = NSAlert(error: error)
                    alert.messageText = "Could not open Clean Compress"
                    let failure = error as NSError
                    alert.informativeText = "\(failure.localizedDescription) (\(failure.domain) \(failure.code))\n\nTry Services → Clean Compress."
                    alert.runModal()
                }
            }
        }
    }
}
