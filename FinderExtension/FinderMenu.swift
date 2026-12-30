import AppKit
import FinderSync

final class FinderMenu: FIFinderSync {
    override init() {
        super.init()
        FIFinderSyncController.default().directoryURLs = [URL(fileURLWithPath: "/", isDirectory: true)]
    }

    override func menu(for menuKind: FIMenuKind) -> NSMenu? {
        guard menuKind == .contextualMenuForItems else { return nil }
        return Self.makeMenu(for: menuKind, selection: FIFinderSyncController.default().selectedItemURLs())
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

    @IBAction func compress(_ sender: NSMenuItem) {
        guard let urls = FIFinderSyncController.default().selectedItemURLs(), !urls.isEmpty else { return }
        let app = Self.hostURL(for: Bundle.main.bundleURL)
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        NSWorkspace.shared.open(urls, withApplicationAt: app, configuration: configuration) { _, error in
            if let error {
                DispatchQueue.main.async {
                    let alert = NSAlert(error: error)
                    alert.messageText = "Could not open Clean Compress"
                    alert.runModal()
                }
            }
        }
    }
}
