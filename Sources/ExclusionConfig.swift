import Foundation

/// User-editable list of exclusion patterns. Patterns match file and folder
/// names at any depth and support `*` and `?` wildcards.
///
/// Persisted as JSON in `~/Library/Application Support/CleanCompress/exclusions.json`
/// so it can also be edited by hand. Only a missing file falls back to
/// the factory defaults.
struct ExclusionConfig: Codable, Equatable {
    var patterns: [Pattern] = []

    struct Pattern: Codable, Equatable, Identifiable {
        var id: UUID = UUID()
        var value: String = ""
        var enabled: Bool = true
        var isDefault: Bool = false
    }

    static let defaultPatternValues = [
        ".DS_Store",
        "._*",
        "__MACOSX",
        ".Spotlight-V100",
        ".Trashes",
        ".fseventsd",
        "Thumbs.db",
        ".localized",
    ]

    static func defaults() -> ExclusionConfig {
        ExclusionConfig(patterns: defaultPatternValues.map {
            Pattern(value: $0, isDefault: true)
        })
    }

    var enabledPatterns: [String] {
        patterns.filter { $0.enabled && !$0.value.isEmpty }.map { $0.value }
    }

    // MARK: - Persistence

    static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CleanCompress", isDirectory: true)
            .appendingPathComponent("exclusions.json")
    }

    static func load(from url: URL = fileURL) throws -> ExclusionConfig {
        do {
            let config = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
            guard Set(config.patterns.map(\.id)).count == config.patterns.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return config
        } catch CocoaError.fileReadNoSuchFile {
            return defaults()
        }
    }

    func save(to url: URL = Self.fileURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
