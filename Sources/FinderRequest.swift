import AppKit

/// Only a one-use identifier travels through Launch Services. Never accept paths in a URL.
struct FinderRequest: Codable, Equatable {
    static let scheme = "im-pike-cleancompress"
    static let lifetime: TimeInterval = 60
    private static let type = NSPasteboard.PasteboardType("im.pike.cleancompress.selection")
    let id: UUID
    let created: Date
    let paths: [String]

    init?(urls: [URL], now: Date = Date()) {
        guard !urls.isEmpty, urls.allSatisfy({ $0.isFileURL }) else { return nil }
        id = UUID()
        created = now
        paths = urls.map(\.path)
        guard isValid(at: now) else { return nil }
    }

    private func isValid(at now: Date) -> Bool {
        let age = now.timeIntervalSince(created)
        return age >= 0 && age < Self.lifetime && !paths.isEmpty && paths.allSatisfy {
            $0.hasPrefix("/") && !$0.utf8.contains(0) && URL(fileURLWithPath: $0).standardizedFileURL.path != "/"
        }
    }

    var url: URL { URL(string: "\(Self.scheme)://compress/\(id.uuidString)")! }

    static func identifier(for url: URL) -> UUID? {
        guard let id = UUID(uuidString: url.lastPathComponent),
              url.absoluteString == "\(scheme)://compress/\(id.uuidString)" else { return nil }
        return id
    }

    static func decode(_ data: Data, id: UUID, now: Date = Date()) -> [URL]? {
        guard let request = try? PropertyListDecoder().decode(Self.self, from: data),
              request.id == id, request.isValid(at: now) else { return nil }
        return request.paths.map { URL(fileURLWithPath: $0) }
    }

    @MainActor private static func board(_ id: UUID) -> NSPasteboard {
        NSPasteboard(name: .init("im.pike.cleancompress.\(id.uuidString)"))
    }

    @MainActor func publish() -> Bool {
        guard let data = try? PropertyListEncoder().encode(self) else { return false }
        let board = Self.board(id)
        board.declareTypes([Self.type], owner: nil)
        return board.setData(data, forType: Self.type)
    }

    @MainActor static func discard(_ id: UUID) {
        board(id).releaseGlobally()
    }

    @MainActor static func consume(_ id: UUID) -> [URL]? {
        let board = board(id)
        defer { board.releaseGlobally() }
        guard let data = board.data(forType: type) else { return nil }
        return decode(data, id: id)
    }
}
