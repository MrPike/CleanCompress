import AppKit
import FinderSync

final class FinderMenu: FIFinderSync {
    private nonisolated let selection: @Sendable () -> [URL]?
    private nonisolated let open: @MainActor @Sendable ([URL]) -> Void

    override init() {
        selection = { FIFinderSyncController.default().selectedItemURLs() }
        open = { Self.sendSelection($0) }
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
        guard kind == .contextualMenuForItems, let selection, paths(for: selection) != nil else { return nil }
        let menu = NSMenu()
        let item = menu.addItem(withTitle: serviceName, action: #selector(compress(_:)), keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "doc.zipper", accessibilityDescription: nil)
        return menu
    }

    static let serviceName = "Clean Compress"
    static let filenames = NSPasteboard.PasteboardType("NSFilenamesPboardType")

    static func paths(for urls: [URL]) -> [String]? {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL && $0.path.hasPrefix("/") && $0.path != "/" }) else { return nil }
        return urls.map(\.path)
    }

    // Finder invokes actions on its XPC queue. Read the selection before returning.
    @objc nonisolated func compress(_ sender: Any?) {
        guard let urls = selection(), !urls.isEmpty else { return }
        Task { @MainActor [open] in open(urls) }
    }

    static func containingApp(for plugin: URL) -> URL? {
        let plugins = plugin.deletingLastPathComponent()
        let contents = plugins.deletingLastPathComponent()
        let app = contents.deletingLastPathComponent()
        guard plugin.pathExtension == "appex", plugins.lastPathComponent == "PlugIns",
              contents.lastPathComponent == "Contents", app.pathExtension == "app" else { return nil }
        return app
    }

    @MainActor private static func sendSelection(_ urls: [URL]) {
        guard let app = containingApp(for: Bundle.main.bundleURL),
              let request = FinderRequest(urls: urls), request.publish() else {
            invokeService(urls)
            return
        }
        // Keep the selection alive across a cold launch. The receiver normally releases it.
        let id = request.id
        DispatchQueue.main.asyncAfter(deadline: .now() + FinderRequest.lifetime) {
            FinderRequest.discard(id)
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.allowsRunningApplicationSubstitution = false
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.promptsUserIfNeeded = false
        NSWorkspace.shared.open([request.url], withApplicationAt: app, configuration: configuration) { _, error in
            guard error != nil else { return }
            Task { @MainActor in
                if let pending = FinderRequest.consume(id) { invokeService(pending) }
            }
        }
    }

    @MainActor static func invokeService(
        _ urls: [URL],
        perform: (String, NSPasteboard?) -> Bool = NSPerformService
    ) {
        guard let paths = paths(for: urls) else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        // A single property list preserves order, multiple files and embedded newlines.
        board.declareTypes([filenames], owner: nil)
        guard board.setPropertyList(paths, forType: filenames) else {
            report("Could not prepare the Finder selection.")
            return
        }
        if !perform(serviceName, board) {
            report("macOS could not run the Clean Compress service. Check that it is enabled in Keyboard Shortcuts → Services.")
        }
    }

    @MainActor private static func report(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "Clean Compress"
        alert.informativeText = message
        alert.runModal()
    }
}
