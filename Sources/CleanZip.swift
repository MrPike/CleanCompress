import Foundation

enum CleanZipError: LocalizedError {
    case noItems
    case zipFailed(String)
    case outputMissing

    var errorDescription: String? {
        switch self {
        case .noItems:
            return "No files or folders were selected."
        case .zipFailed(let message):
            return "Compression failed: \(message)"
        case .outputMissing:
            return "The archive was not created."
        }
    }
}

enum CleanZip {
    /// Builds zip(1) `-x` exclusion arguments from user-facing patterns.
    /// Each pattern matches file/folder *names* at any depth (`*` crosses
    /// directory separators in zip patterns, `?` matches one character).
    static func exclusionArguments(for patterns: [String]) -> [String] {
        var args: [String] = []
        for pattern in patterns where !pattern.isEmpty {
            args.append(pattern)
            args.append("*/" + pattern)
            args.append(pattern + "/*")
            args.append("*/" + pattern + "/*")
        }
        return args
    }

    /// Decides the output archive URL, mirroring Finder's built-in Compress:
    /// a single item becomes "<name>.zip" next to it; multiple items become
    /// "Archive.zip" in their shared parent folder. Existing archives are never
    /// overwritten — "name 2.zip", "name 3.zip", … are used instead.
    static func archiveURL(for items: [URL]) -> URL {
        let fm = FileManager.default
        let parent = items[0].deletingLastPathComponent()
        let baseName = items.count == 1 ? items[0].lastPathComponent + ".zip" : "Archive.zip"

        var candidate = parent.appendingPathComponent(baseName)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = String(baseName.dropLast(4)) // strip ".zip"
        var n = 2
        while true {
            candidate = parent.appendingPathComponent("\(stem) \(n).zip")
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
            n += 1
        }
    }

    /// Creates a cleaned .zip of the given items and returns its URL.
    /// Runs synchronously — call from a background queue.
    ///
    /// Fast path: when all items share the output's parent directory, zip runs
    /// directly there (no copying). Otherwise items are staged into a temporary
    /// directory first so archive paths stay clean.
    static func createArchive(for items: [URL], excludedPatterns: [String]) throws -> URL {
        guard !items.isEmpty else { throw CleanZipError.noItems }
        let fm = FileManager.default

        let outputURL = archiveURL(for: items)
        let outputParent = outputURL.deletingLastPathComponent()

        let itemParents = Set(items.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        let sameParent = itemParents.count == 1
            && itemParents.first == outputParent.standardizedFileURL.path

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        var args = ["-r", "-q", "-y"]

        var stagingURL: URL?
        defer {
            if let stagingURL {
                try? fm.removeItem(at: stagingURL)
            }
        }

        if sameParent {
            process.currentDirectoryURL = outputParent
            args.append(outputURL.lastPathComponent)
            args.append(contentsOf: items.map { $0.lastPathComponent })
        } else {
            let staging = fm.temporaryDirectory
                .appendingPathComponent("CleanCompress-\(UUID().uuidString)")
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            stagingURL = staging
            for item in items {
                try fm.copyItem(at: item, to: staging.appendingPathComponent(item.lastPathComponent))
            }
            process.currentDirectoryURL = staging
            args.append(outputURL.path)
            args.append(contentsOf: items.map { $0.lastPathComponent })
        }

        let exclusions = exclusionArguments(for: excludedPatterns)
        if !exclusions.isEmpty {
            args.append("-x")
            args.append(contentsOf: exclusions)
        }
        process.arguments = args

        process.standardOutput = FileHandle.nullDevice
        let stderrPipe = Pipe()
        process.standardError = stderrPipe

        do {
            try process.run()
        } catch {
            throw CleanZipError.zipFailed(error.localizedDescription)
        }

        // Drain stderr concurrently so a full pipe buffer can't deadlock zip.
        let group = DispatchGroup()
        group.enter()
        var stderrData = Data()
        DispatchQueue.global().async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        process.waitUntilExit()
        group.wait()

        guard process.terminationStatus == 0 else {
            let message = String(data: stderrData, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            throw CleanZipError.zipFailed(
                message.isEmpty ? "zip exited with code \(process.terminationStatus)" : message
            )
        }
        guard fm.fileExists(atPath: outputURL.path) else {
            throw CleanZipError.outputMissing
        }
        return outputURL
    }
}
