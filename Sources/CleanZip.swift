import Foundation
import Darwin

enum CleanZipError: LocalizedError {
    case noItems, allExcluded
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noItems: return "No files or folders were selected."
        case .allExcluded: return "All selected items match exclusion rules."
        case .failed(let message): return "Compression failed: \(message)"
        }
    }
}

enum CleanZip {
    private static var fm: FileManager { .default }

    // Match one name at a time. Only * and ? have special meanings.
    static func matches(_ name: String, pattern: String) -> Bool {
        var i = name.startIndex, j = pattern.startIndex
        var star: String.Index?
        var retry = i
        while i < name.endIndex {
            if j < pattern.endIndex, pattern[j] == "*" {
                pattern.formIndex(after: &j)
                star = j
                retry = i
            } else if j < pattern.endIndex, pattern[j] == "?" || pattern[j] == name[i] {
                name.formIndex(after: &i)
                pattern.formIndex(after: &j)
            } else if let star {
                name.formIndex(after: &retry)
                i = retry
                j = star
            } else {
                return false
            }
        }
        return pattern[j...].allSatisfy { $0 == "*" }
    }

    static func createArchive(for items: [URL], excludedPatterns: [String]) throws -> URL {
        guard let first = items.first else { throw CleanZipError.noItems }
        let parent = first.deletingLastPathComponent()
        let stem = items.count == 1 ? first.lastPathComponent : "Archive"
        func excluded(_ name: String) -> Bool {
            excludedPatterns.contains { matches(name, pattern: $0) }
        }
        let selected = items.filter { !excluded($0.lastPathComponent) }
        guard !selected.isEmpty else { throw CleanZipError.allExcluded }

        let work = parent.appendingPathComponent(".CleanCompress-\(UUID())")
        try fm.createDirectory(at: work, withIntermediateDirectories: false,
                               attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let archive = work.appendingPathComponent("result.zip")
        var base = parent
        var names = selected.map(\.lastPathComponent)
        if selected.contains(where: { $0.deletingLastPathComponent().path != parent.path }) {
            base = fm.temporaryDirectory.appendingPathComponent("CleanCompress-\(UUID())")
            try fm.createDirectory(at: base, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        }
        let staging = base == parent ? nil : base
        defer { if let staging { try? fm.removeItem(at: staging) } }
        if let staging {
            for (index, item) in selected.enumerated() {
                let original = item.lastPathComponent as NSString
                var number = 1
                while true {
                    do {
                        try fm.copyItem(at: item, to: staging.appendingPathComponent(names[index]))
                        break
                    } catch CocoaError.fileWriteFileExists {
                        number += 1
                        let suffix = original.pathExtension.isEmpty ? "" : "." + original.pathExtension
                        names[index] = "\(original.deletingPathExtension) \(number)\(suffix)"
                    }
                }
            }
        }

        // Bound argv size and pass literal paths, including embedded newlines.
        var paths: [String] = []
        var bytes = 0
        func flush() throws {
            guard !paths.isEmpty else { return }
            try zip(paths, in: base, to: archive)
            paths.removeAll(keepingCapacity: true)
            bytes = 0
        }
        func visit(_ path: String) throws {
            let url = base.appendingPathComponent(path)
            let type = try fm.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
            guard type == .typeDirectory || type == .typeRegular || type == .typeSymbolicLink else {
                throw CleanZipError.failed("Unsupported item: \(path)")
            }
            paths.append("./" + path)
            bytes += path.utf8.count + 16
            if bytes >= 128 * 1024 { try flush() }
            if type == .typeDirectory {
                for child in try fm.contentsOfDirectory(atPath: url.path) where !excluded(child) {
                    try visit(path + "/" + child)
                }
            }
        }
        for name in names { try visit(name) }
        try flush()
        return try publish(archive, in: parent, stem: stem)
    }

    // Reserve the destination and move the completed archive in one operation.
    static func publish(_ archive: URL, in parent: URL, stem: String) throws -> URL {
        var number = 1
        while true {
            let suffix = number == 1 ? "" : " \(number)"
            let destination = parent.appendingPathComponent(stem + suffix + ".zip")
            if renamex_np(archive.path, destination.path, UInt32(RENAME_EXCL)) == 0 {
                return destination
            }
            let code = errno
            guard code == EEXIST else { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
            number += 1
        }
    }

    private static func zip(_ paths: [String], in base: URL, to archive: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = base
        process.environment = ProcessInfo.processInfo.environment.filter {
            !["ZIPOPT", "ZIP"].contains($0.key)
        }
        process.arguments = ["-q", "-MM", "-nw", "-y", archive.path] + paths
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw CleanZipError.failed(detail.isEmpty ? "zip exited with code \(process.terminationStatus)" : detail)
        }
    }
}
