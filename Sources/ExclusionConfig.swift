import Foundation

/// User-editable list of exclusion patterns. Patterns match file and folder
/// names at any depth and support `*` and `?` wildcards.
///
/// Persisted as JSON in `~/Library/Application Support/CleanCompress/exclusions.json`
/// so it can also be edited by hand. A missing or corrupt file falls back to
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

    static func load() -> ExclusionConfig {
        guard let data = try? Data(contentsOf: fileURL),
              let config = try? JSONDecoder().decode(ExclusionConfig.self, from: data)
        else {
            return defaults()
        }
        return config
    }

    func save() throws {
        let url = Self.fileURL
        let directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)

        // Atomic replace so a reader never sees a half-written file.
        let tempURL = directory.appendingPathComponent("exclusions.tmp")
        try data.write(to: tempURL, options: .atomic)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.moveItem(at: tempURL, to: url)
    }
}
