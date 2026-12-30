import Foundation
import Darwin

enum CleanZipError: LocalizedError {
    case noItems, allExcluded, noArchivableItems
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .noItems: return "No files or folders were selected."
        case .allExcluded: return "All selected items match exclusion rules."
        case .noArchivableItems: return "The selection contains only sockets or named pipes."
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

    static func shouldSkip(mode: mode_t) -> Bool {
        let type = mode & S_IFMT
        return type == S_IFIFO || type == S_IFSOCK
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

        // Keep unfinished archives in system-managed storage on the destination volume.
        let work = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                              appropriateFor: parent, create: true)
        defer { try? fm.removeItem(at: work) }
        var workInfo = stat()
        guard lstat(work.path, &workInfo) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let archive = work.appendingPathComponent("result.zip")
        let mixed = selected.contains { $0.deletingLastPathComponent().path != parent.path }
        let base = mixed ? work.appendingPathComponent("inputs") : parent
        if mixed {
            try fm.createDirectory(at: base, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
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
        func visit(_ url: URL, as path: String) throws {
            // Inspect each source before staging so a FIFO can never block a copy.
            var info = stat()
            guard lstat(url.path, &info) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            // The selection may itself contain the system temporary directory.
            if info.st_dev == workInfo.st_dev && info.st_ino == workInfo.st_ino { return }
            let type = info.st_mode & S_IFMT
            if shouldSkip(mode: info.st_mode) { return }
            guard type == S_IFDIR || type == S_IFREG || type == S_IFLNK else {
                throw CleanZipError.failed("Unsupported item: \(path)")
            }
            if mixed {
                let destination = base.appendingPathComponent(path)
                if type == S_IFDIR {
                    try fm.createDirectory(at: destination, withIntermediateDirectories: false)
                } else {
                    try fm.copyItem(at: url, to: destination)
                }
            }
            paths.append("./" + path)
            bytes += path.utf8.count + 16
            if bytes >= 128 * 1024 { try flush() }
            if type == S_IFDIR {
                for child in try fm.contentsOfDirectory(atPath: url.path) where !excluded(child) {
                    try visit(url.appendingPathComponent(child), as: path + "/" + child)
                }
            }
        }
        for item in selected {
            let original = item.lastPathComponent as NSString
            var name = item.lastPathComponent
            if mixed {
                var number = 1
                var info = stat()
                while lstat(base.appendingPathComponent(name).path, &info) == 0 {
                    number += 1
                    let suffix = original.pathExtension.isEmpty ? "" : "." + original.pathExtension
                    name = "\(original.deletingPathExtension) \(number)\(suffix)"
                }
            }
            try visit(item, as: name)
        }
        try flush()
        guard fm.fileExists(atPath: archive.path) else { throw CleanZipError.noArchivableItems }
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
