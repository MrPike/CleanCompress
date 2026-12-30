import Foundation
import Darwin
import FinderSync
import AppKit

// Standalone test harness for the CleanZip compression engine.
// Run with: bash Tests/run_tests.sh

let fm = FileManager.default
var failures = 0
var checks = 0

@MainActor
func check(_ condition: Bool, _ label: String) {
    checks += 1
    if condition {
        print("PASS  \(label)")
    } else {
        print("FAIL  \(label)")
        failures += 1
    }
}

func isJunkEntry(_ entry: String) -> Bool {
    let components = entry.split(separator: "/").map(String.init)
    guard let last = components.last else { return false }
    if [".DS_Store", "Thumbs.db", ".localized"].contains(last) { return true }
    if last.hasPrefix("._") { return true }
    let junkDirs = ["__MACOSX", ".Spotlight-V100", ".Trashes", ".fseventsd"]
    return components.contains { junkDirs.contains($0) }
}

func zipEntries(_ zipURL: URL) -> [String] {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/zipinfo")
    process.arguments = ["-1", zipURL.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    try? process.run()
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(data: data, encoding: .utf8)?
        .split(separator: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty } ?? []
}

/// Creates a folder tree full of Mac junk plus legit files (some with
/// tricky names that must NOT be excluded).
@MainActor
func makeFixture(named name: String = "TestFolder") throws -> (root: URL, folder: URL) {
    let root = fm.temporaryDirectory.appendingPathComponent("CleanCompressTests-\(UUID().uuidString)")
    let folder = root.appendingPathComponent(name)
    let sub = folder.appendingPathComponent("sub")
    let deep = sub.appendingPathComponent("deep")
    try fm.createDirectory(at: deep, withIntermediateDirectories: true)

    let junkFiles = [
        folder.appendingPathComponent(".DS_Store"),
        folder.appendingPathComponent(".localized"),
        folder.appendingPathComponent("Thumbs.db"),
        folder.appendingPathComponent("._keep1.txt"),
        sub.appendingPathComponent(".DS_Store"),
        sub.appendingPathComponent("._keep2.txt"),
        deep.appendingPathComponent(".DS_Store"),
    ]
    for file in junkFiles {
        try Data("junk".utf8).write(to: file)
    }
    for dirName in ["__MACOSX", ".Spotlight-V100", ".Trashes", ".fseventsd"] {
        let dir = folder.appendingPathComponent(dirName)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("junk".utf8).write(to: dir.appendingPathComponent("junk.txt"))
    }
    let nested = sub.appendingPathComponent("__MACOSX")
    try fm.createDirectory(at: nested, withIntermediateDirectories: true)
    try Data("junk".utf8).write(to: nested.appendingPathComponent("junk.txt"))

    let keepFiles = [
        folder.appendingPathComponent("keep1.txt"),
        folder.appendingPathComponent(".hidden_keep"),
        folder.appendingPathComponent("normal._file.txt"),
        folder.appendingPathComponent("foo.DS_Store"),
        sub.appendingPathComponent("keep2.txt"),
        deep.appendingPathComponent("keep3.txt"),
    ]
    for file in keepFiles {
        try Data("keep".utf8).write(to: file)
    }
    return (root, folder)
}

@MainActor
func expectCleanArchive(_ zipURL: URL, topLevel: String, label: String) {
    let entries = zipEntries(zipURL)
    let expected = [
        "\(topLevel)/",
        "\(topLevel)/keep1.txt",
        "\(topLevel)/.hidden_keep",
        "\(topLevel)/normal._file.txt",
        "\(topLevel)/foo.DS_Store",
        "\(topLevel)/sub/",
        "\(topLevel)/sub/keep2.txt",
        "\(topLevel)/sub/deep/",
        "\(topLevel)/sub/deep/keep3.txt",
    ]
    for item in expected {
        check(entries.contains(item), "\(label): contains \(item)")
    }
    for entry in entries {
        check(!isJunkEntry(entry), "\(label): no junk entry (\(entry))")
    }
}

do {
    _ = NSApplication.shared
    let plist = URL(fileURLWithPath: "Resources/Info.plist")
    let metadata = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as? [String: Any]
    let services = metadata?["NSServices"] as? [[String: Any]]
    let service = services?.first
    let title = (service?["NSMenuItem"] as? [String: String])?["default"]
    check(title == FinderMenu.serviceName, "invoke the registered Service by name")
    check((service?["NSSendTypes"] as? [String])?.contains(FinderMenu.filenames.rawValue) == true,
          "register the Finder selection type")
    check(metadata?["CFBundleDocumentTypes"] == nil, "do not register document associations")
    check(service?["NSMessage"] as? String == "cleanCompress", "use the compression handler")

    let example = URL(fileURLWithPath: "/Users/Shared/example")
    for selection in [[example], [example, example.appendingPathExtension("txt")]] {
        let menu = FinderMenu.makeMenu(for: .contextualMenuForItems, selection: selection)
        check(menu?.items.map(\.title) == ["Clean Compress"], "one command for \(selection.count) selected items")
        check(menu?.items.first?.action == #selector(FinderMenu.compress(_:)), "connect the compression action")
    }
    for kind in [FIMenuKind.contextualMenuForContainer, .contextualMenuForSidebar, .toolbarItemMenu] {
        check(FinderMenu.makeMenu(for: kind, selection: [example]) == nil, "ignore Finder menu \(kind.rawValue)")
    }
    for invalid in [nil, [], [URL(fileURLWithPath: "/")], [example, URL(string: "https://example.org")!]] as [[URL]?] {
        check(FinderMenu.makeMenu(for: .contextualMenuForItems, selection: invalid) == nil, "reject invalid selection")
    }
    let files = [example, URL(fileURLWithPath: "/Users/Shared/中文 name\nsecond line.txt")]
    check(FinderMenu.paths(for: files) == files.map(\.path), "preserve multiple paths and line breaks")
    check(FinderMenu.paths(for: [example, URL(string: "https://example.org")!]) == nil, "reject mixed input")
    let host = URL(fileURLWithPath: "/Applications/Clean Compress.app", isDirectory: true)
    let plugin = host.appendingPathComponent("Contents/PlugIns/FinderExtension.appex", isDirectory: true)
    check(FinderMenu.containingApp(for: plugin)?.path == host.path, "target the containing app by path")
    check(FinderMenu.containingApp(for: example) == nil, "reject unexpected extension layouts")
    let registrations = metadata?["CFBundleURLTypes"] as? [[String: Any]]
    check((registrations?.first?["CFBundleURLSchemes"] as? [String]) == [FinderRequest.scheme], "register Finder launches")
    let now = Date()
    let request = FinderRequest(urls: files, now: now)!
    let data = try PropertyListEncoder().encode(request)
    check(FinderRequest.identifier(for: request.url) == request.id, "route a Finder launch without opening Settings")
    check(!request.url.absoluteString.contains("example"), "keep file paths out of the launch URL")
    check(FinderRequest.decode(data, id: request.id, now: now.addingTimeInterval(5))?.map(\.path) == files.map(\.path),
          "preserve a selection during a slow launch")
    check(FinderRequest.decode(data, id: request.id, now: now.addingTimeInterval(61)) == nil, "reject expired selections")
    check(FinderRequest.decode(data, id: UUID()) == nil, "reject mismatched requests")
    check(FinderRequest.identifier(for: request.url.appendingPathComponent("extra")) == nil, "reject additional URL components")
    check(FinderRequest(urls: [URL(fileURLWithPath: "/")]) == nil, "reject the filesystem root")
    check(FinderRequest(urls: []) == nil, "reject an empty launch request")
    check(FinderRequest(urls: [request.url]) == nil, "reject non-file selections")
    let probe = NSPasteboard.withUniqueName()
    probe.declareTypes([.string], owner: nil)
    if probe.setString("test", forType: .string) {
        check(request.publish(), "publish the launch selection")
        check(FinderRequest.consume(request.id)?.map(\.path) == files.map(\.path), "consume a selection")
        check(FinderRequest.consume(request.id) == nil, "consume each request only once")
        var delivered = false
        FinderMenu.invokeService(files) { name, board in
            guard let board else { return false }
            check(board.name != NSPasteboard.Name.general, "leave the clipboard alone")
            check(name == title, "invoke the registered service")
            check(AppDelegate.fileURLs(from: board).map(\.path) == files.map(\.path), "read the full Finder selection")
            delivered = true
            return true
        }
        check(delivered, "deliver the Finder selection")
    } else {
        print("SKIP  Pasteboard server unavailable")
    }
    probe.releaseGlobally()

    // Exercise the Objective-C entry point on a worker, as Finder does.
    let received = await withCheckedContinuation { (result: CheckedContinuation<[URL], Never>) in
        DispatchQueue.global().async {
            let menu = FinderMenu(selection: { [example] }, open: { urls in
                MainActor.assertIsolated()
                result.resume(returning: urls)
            })
            _ = menu.perform(#selector(FinderMenu.compress(_:)), with: nil)
        }
    }
    check(received == [example], "hand Finder selections from the XPC queue to the main actor")

    let defaults = ExclusionConfig.defaults().enabledPatterns
    var untitledFirst = LaunchState()
    untitledFirst.requestSettings()
    check(untitledFirst.automaticSettings, "normal launch requests settings")
    check(untitledFirst.receiveSelection() && !untitledFirst.automaticSettings,
          "a Finder launch withdraws pending or visible automatic settings")
    var finderFirst = LaunchState()
    check(!finderFirst.receiveSelection(), "a Finder launch starts without settings")
    finderFirst.requestSettings()
    check(!finderFirst.automaticSettings, "ignore an untitled open after a selection")
    var intentional = LaunchState()
    intentional.requestSettings()
    intentional.keepSettings()
    check(!intentional.receiveSelection(), "preserve a deliberately open settings window")
    let timer = IdleQuit()
    var quits = 0
    timer.schedule(after: .milliseconds(20)) { quits += 1 }
    timer.cancel()
    try await Task.sleep(for: .milliseconds(50))
    check(quits == 0, "a new request cancels the previous quit")
    timer.schedule(after: .milliseconds(10)) { quits += 1 }
    timer.schedule(after: .milliseconds(10)) { quits += 1 }
    try await Task.sleep(for: .milliseconds(100))
    check(quits == 1, "only the latest quit fires")

    do {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("patterns.json")
        let initial = try ExclusionConfig.load(from: file)
        check(initial.enabledPatterns == defaults, "missing settings use defaults")
        var edited = initial
        try initial.save(to: file)
        edited.patterns[0].enabled = false
        try edited.save(to: file)
        check((try? ExclusionConfig.load(from: file)) == edited, "replace settings atomically")
        try Data("{".utf8).write(to: file)
        check((try? ExclusionConfig.load(from: file)) == nil, "reject corrupt settings")
        let store = SettingsStore(file: file)
        check(store.needsRepair && store.config.enabledPatterns == defaults, "preview defaults on corrupt settings")
        try store.flush()
        check((try? Data(contentsOf: file)) == Data("{".utf8), "preserve corrupt file until repair")
        try edited.save(to: file)
        store.repair(restoreDefaults: false)
        check(!store.needsRepair && store.config == edited, "reload manually repaired settings")
        try Data("{".utf8).write(to: file)
        let reset = SettingsStore(file: file)
        reset.repair(restoreDefaults: true)
        check(!reset.needsRepair && (try? ExclusionConfig.load(from: file).enabledPatterns) == defaults,
              "explicitly restore and save defaults")
        do {
            try edited.save(to: file.appendingPathComponent("invalid"))
            check(false, "report unwritable destination")
        } catch { check(true, "report unwritable destination") }
    }

    check(!CleanZip.matches(".ds_store", pattern: ".DS_Store"), "case-sensitive default exclusions")
    do {
        let root = URL(fileURLWithPath: "/tmp/CC-\(UUID())")
        let folder = root.appendingPathComponent("Folder")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let file = folder.appendingPathComponent(".ds_store")
        try Data("keep".utf8).write(to: file)
        let pipe = folder.appendingPathComponent("pipe")
        guard mkfifo(pipe.path, 0o600) == 0 else { throw POSIXError(.EIO) }
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(descriptor) }
        var socketInfo = stat()
        check(fstat(descriptor, &socketInfo) == 0 && CleanZip.shouldSkip(mode: socketInfo.st_mode),
              "recognise Unix sockets before staging")
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let socketPath = folder.appendingPathComponent("socket").path.utf8
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: socketPath) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        if bound != 0 { print("SKIP  Socket binding unavailable: \(errno)") }
        let single = try CleanZip.createArchive(for: [folder], excludedPatterns: defaults)
        check(Set(zipEntries(single)) == ["Folder/", "Folder/.ds_store"], "skip special files and keep different case")
        let mixed = try CleanZip.createArchive(for: [folder, file], excludedPatterns: defaults)
        check(Set(zipEntries(mixed)) == ["Folder/", "Folder/.ds_store", ".ds_store"], "skip special files before staging")
        do {
            _ = try CleanZip.createArchive(for: [pipe], excludedPatterns: [])
            check(false, "reject a FIFO-only selection")
        } catch CleanZipError.noArchivableItems {
            check(true, "reject a FIFO-only selection")
        }
    }

    // 1. Single folder -> <name>.zip beside the original, junk stripped.
    do {
        let (root, folder) = try makeFixture()
        defer { try? fm.removeItem(at: root) }
        let zipURL = try CleanZip.createArchive(for: [folder], excludedPatterns: defaults)
        check(zipURL.lastPathComponent == "TestFolder.zip", "single folder: named TestFolder.zip")
        check(zipURL.deletingLastPathComponent().path == root.path, "single folder: created beside the original")
        check(fm.fileExists(atPath: folder.path), "single folder: original left untouched")
        expectCleanArchive(zipURL, topLevel: "TestFolder", label: "single folder")
    }

    // 2. Existing archive is never overwritten -> "TestFolder 2.zip".
    do {
        let (root, folder) = try makeFixture()
        defer { try? fm.removeItem(at: root) }
        _ = try CleanZip.createArchive(for: [folder], excludedPatterns: defaults)
        let second = try CleanZip.createArchive(for: [folder], excludedPatterns: defaults)
        check(second.lastPathComponent == "TestFolder 2.zip", "naming: second run produces 'TestFolder 2.zip'")
    }

    // 3. Multiple items -> single combined Archive.zip with both top-level folders.
    do {
        let (root, folderA) = try makeFixture(named: "FolderA")
        defer { try? fm.removeItem(at: root) }
        let folderB = root.appendingPathComponent("FolderB")
        try fm.createDirectory(at: folderB, withIntermediateDirectories: true)
        try Data("b".utf8).write(to: folderB.appendingPathComponent("b.txt"))
        try Data("junk".utf8).write(to: folderB.appendingPathComponent(".DS_Store"))

        let zipURL = try CleanZip.createArchive(for: [folderA, folderB], excludedPatterns: defaults)
        check(zipURL.lastPathComponent == "Archive.zip", "multi-select: named Archive.zip")
        check(zipURL.deletingLastPathComponent().path == root.path, "multi-select: created in shared parent")
        let entries = zipEntries(zipURL)
        check(entries.contains("FolderA/") && entries.contains("FolderB/"), "multi-select: both top-level folders present")
        check(entries.contains("FolderA/keep1.txt"), "multi-select: contains FolderA contents")
        check(entries.contains("FolderB/b.txt"), "multi-select: contains FolderB contents")
        for entry in entries {
            check(!isJunkEntry(entry), "multi-select: no junk entry (\(entry))")
        }
    }

    // 4. Custom patterns: a removed default (.DS_Store) is kept; an added
    //    pattern (*.log) is excluded; other defaults still apply.
    do {
        let (root, folder) = try makeFixture()
        defer { try? fm.removeItem(at: root) }
        try Data("log".utf8).write(to: folder.appendingPathComponent("debug.log"))
        try Data("log".utf8).write(to: folder.appendingPathComponent("sub").appendingPathComponent("trace.log"))

        var custom = ExclusionConfig.defaults()
        custom.patterns.removeAll { $0.value == ".DS_Store" }
        custom.patterns.append(ExclusionConfig.Pattern(value: "*.log"))

        let zipURL = try CleanZip.createArchive(for: [folder], excludedPatterns: custom.enabledPatterns)
        let entries = zipEntries(zipURL)
        check(entries.contains("TestFolder/.DS_Store"), "custom: removed default .DS_Store is now included")
        check(entries.contains("TestFolder/sub/.DS_Store"), "custom: nested .DS_Store included too")
        check(!entries.contains("TestFolder/debug.log"), "custom: added *.log excludes debug.log")
        check(!entries.contains("TestFolder/sub/trace.log"), "custom: added *.log excludes nested trace.log")
        check(entries.contains("TestFolder/keep1.txt"), "custom: legit files still included")
        check(!entries.contains { $0.contains("__MACOSX") }, "custom: __MACOSX still excluded")
        check(!entries.contains { $0.split(separator: "/").last?.hasPrefix("._") == true }, "custom: AppleDouble files still excluded")
    }

    // 5. Single file -> <file>.zip containing just that file.
    do {
        let (root, folder) = try makeFixture()
        defer { try? fm.removeItem(at: root) }
        let file = folder.appendingPathComponent("keep1.txt")
        let zipURL = try CleanZip.createArchive(for: [file], excludedPatterns: defaults)
        check(zipURL.lastPathComponent == "keep1.txt.zip", "single file: named keep1.txt.zip")
        let entries = zipEntries(zipURL)
        check(entries == ["keep1.txt"], "single file: archive contains only the file")
    }

    // 6. Items with different parents -> staged, clean top-level names.
    do {
        let rootA = fm.temporaryDirectory.appendingPathComponent("CleanCompressTestsA-\(UUID().uuidString)")
        let rootB = fm.temporaryDirectory.appendingPathComponent("CleanCompressTestsB-\(UUID().uuidString)")
        defer {
            try? fm.removeItem(at: rootA)
            try? fm.removeItem(at: rootB)
        }
        let folderA = rootA.appendingPathComponent("FolderA")
        let folderB = rootB.appendingPathComponent("FolderB")
        try fm.createDirectory(at: folderA, withIntermediateDirectories: true)
        try fm.createDirectory(at: folderB, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folderA.appendingPathComponent("a.txt"))
        try Data("junk".utf8).write(to: folderA.appendingPathComponent(".DS_Store"))
        try Data("b".utf8).write(to: folderB.appendingPathComponent("b.txt"))

        let zipURL = try CleanZip.createArchive(for: [folderA, folderB], excludedPatterns: defaults)
        check(zipURL.deletingLastPathComponent().path == rootA.path, "mixed parents: archive in first item's folder")
        let entries = zipEntries(zipURL)
        check(entries.contains("FolderA/a.txt"), "mixed parents: FolderA at top level")
        check(entries.contains("FolderB/b.txt"), "mixed parents: FolderB at top level")
        check(!entries.contains { $0.contains("CleanCompressTests") || $0.hasPrefix("tmp/") }, "mixed parents: no staging paths leak into archive")
        check(!entries.contains { isJunkEntry($0) }, "mixed parents: no junk entries")
    }

    // 7. Empty selection throws.
    do {
        var threw = false
        do {
            _ = try CleanZip.createArchive(for: [], excludedPatterns: defaults)
        } catch {
            threw = true
        }
        check(threw, "empty selection: throws an error")
    }
    do {
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let names = ["-m", "-j", "中文 'file' \".txt", "line\nbreak", "*.txt", "empty", "other.txt"]
        let inputs = names.map { root.appendingPathComponent($0) }
        for (index, file) in inputs.enumerated() {
            try Data(repeating: UInt8(index), count: index == 5 ? 0 : 512).write(to: file)
        }
        let empty = root.appendingPathComponent("empty dir")
        try fm.createDirectory(at: empty, withIntermediateDirectories: false)
        let link = root.appendingPathComponent("link")
        let broken = root.appendingPathComponent("broken")
        try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "-m")
        try fm.createSymbolicLink(atPath: broken.path, withDestinationPath: "absent")
        let archive = try CleanZip.createArchive(for: inputs + [empty, link, broken], excludedPatterns: defaults)
        let output = root.appendingPathComponent("extracted")
        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-qq", "-^", archive.path, "-d", output.path]
        try unzip.run()
        unzip.waitUntilExit()
        check(unzip.terminationStatus == 0, "extract archive")
        for (index, file) in inputs.enumerated() {
            let expected = Data(repeating: UInt8(index), count: index == 5 ? 0 : 512)
            check((try? Data(contentsOf: file)) == expected, "original intact \(index)")
            check((try? Data(contentsOf: output.appendingPathComponent(names[index]))) == expected,
                  "round trip \(index)")
        }
        check(fm.fileExists(atPath: output.appendingPathComponent("empty dir").path), "empty directory")
        for file in [link, broken] {
            let target = try fm.destinationOfSymbolicLink(atPath: file.path)
            check((try? fm.destinationOfSymbolicLink(atPath: output.appendingPathComponent(file.lastPathComponent).path)) == target, "preserve link")
        }
        let absent = root.appendingPathComponent("missing")
        let before = try Data(contentsOf: archive)
        for selection in [[inputs[0], absent], [inputs[0]]] {
            do {
                _ = try CleanZip.createArchive(for: selection, excludedPatterns: selection.count == 1 ? ["*"] : [])
                check(false, "reject incomplete or empty selection")
            } catch { check(true, "reject incomplete or empty selection") }
        }
        check((try? Data(contentsOf: archive)) == before, "previous archive unchanged")
        check(!fm.fileExists(atPath: root.appendingPathComponent("Archive 2.zip").path), "no partial archive")
        let duplicate = output.appendingPathComponent("other.txt")
        try Data("second".utf8).write(to: duplicate)
        let combined = try CleanZip.createArchive(for: [inputs.last!, duplicate], excludedPatterns: [])
        check(Set(zipEntries(combined)) == ["other.txt", "other 2.txt"], "disambiguate duplicate names")
        let folder = root.appendingPathComponent("cache")
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data().write(to: folder.appendingPathComponent("output.tmp"))
        let wildcard = try CleanZip.createArchive(for: [folder], excludedPatterns: ["ca*.tmp"])
        check(zipEntries(wildcard).contains("cache/output.tmp"), "wildcards stay within names")
        check(CleanZip.matches("中.txt", pattern: "?.txt"), "single Unicode character")
        check(CleanZip.matches("a[b]", pattern: "a[b]"), "literal brackets")
        check(!CleanZip.matches("ab", pattern: "a[b]"), "no bracket expansion")
        let unreadable = root.appendingPathComponent("unreadable")
        try Data("private".utf8).write(to: unreadable)
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: unreadable.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: unreadable.path) }
        do {
            _ = try CleanZip.createArchive(for: [unreadable, inputs[0]], excludedPatterns: [])
            check(false, "reject unreadable inputs")
        } catch { check(true, "reject unreadable inputs") }

        let many = root.appendingPathComponent("many")
        try fm.createDirectory(at: many, withIntermediateDirectories: false)
        for i in 0..<650 {
            try Data().write(to: many.appendingPathComponent(String(repeating: "a", count: 210) + String(i)))
        }
        let batched = try CleanZip.createArchive(for: [many], excludedPatterns: [])
        check(Set(zipEntries(batched)).count == 651, "retain all entries across argument batches")
        let reserved = root.appendingPathComponent("reserved.zip")
        try fm.createSymbolicLink(atPath: reserved.path, withDestinationPath: "missing")
        let published = try CleanZip.publish(wildcard, in: root, stem: "reserved")
        check(published.lastPathComponent == "reserved 2.zip", "preserve dangling destination link")
    }
} catch {
    print("HARNESS ERROR: \(error)")
    failures += 1
}

print("")
print("\(checks - failures)/\(checks) checks passed")
if failures > 0 {
    print("RESULT: FAILED (\(failures) failures)")
    exit(1)
} else {
    print("RESULT: ALL PASSED")
}
