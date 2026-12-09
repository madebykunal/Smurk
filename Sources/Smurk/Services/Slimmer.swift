import CryptoKit
import Foundation

/// Makes a downloaded tool folder smaller without changing how it works:
/// - universal programs keep only their Apple Silicon part (each part carries its own signature);
/// - identical large files (yt-dlp ships Python four times) become links to one copy.
/// Also used by scripts/slim-tools at build time, so shipped and updated tools match.
nonisolated enum Slimmer {
    static func slim(_ folder: URL) throws {
        let files = regularFiles(in: folder)
        for file in files { try thinToARM64(file) }
        try linkDuplicates(files)
    }

    static func regularFiles(in folder: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return [] }
        return walker.compactMap { $0 as? URL }.filter {
            let values = try? $0.resourceValues(forKeys: Set(keys))
            return values?.isRegularFile == true && values?.isSymbolicLink != true
        }
    }

    // MARK: Universal → Apple Silicon

    private static let cpuARM64: UInt32 = 0x0100_000C

    private static func thinToARM64(_ file: URL) throws {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return }
        let header = (try? handle.read(upToCount: 4096)) ?? Data()
        try? handle.close()
        guard header.count >= 8 else { return }

        let magic = header.bigEndian(UInt32.self, at: 0)
        guard magic == 0xCAFE_BABE || magic == 0xCAFE_BABF else { return }  // fat / fat64
        let is64 = magic == 0xCAFE_BABF
        let count = Int(header.bigEndian(UInt32.self, at: 4))
        let entrySize = is64 ? 32 : 20
        // 0xCAFEBABE is also a Java class file; real universal binaries list only a few parts.
        guard count > 0, count < 8, 8 + count * entrySize <= header.count else { return }

        for i in 0..<count {
            let entry = 8 + i * entrySize
            guard header.bigEndian(UInt32.self, at: entry) == cpuARM64 else { continue }
            let offset = is64 ? Int(header.bigEndian(UInt64.self, at: entry + 8)) : Int(header.bigEndian(UInt32.self, at: entry + 8))
            let size = is64 ? Int(header.bigEndian(UInt64.self, at: entry + 16)) : Int(header.bigEndian(UInt32.self, at: entry + 12))
            let whole = try Data(contentsOf: file, options: .alwaysMapped)
            guard offset + size <= whole.count else { return }
            let permissions = try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions]
            try whole.subdata(in: offset..<offset + size).write(to: file, options: .atomic)
            if let permissions { try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path) }
            return
        }
    }

    // MARK: Duplicates → links

    private static func linkDuplicates(_ files: [URL]) throws {
        let fm = FileManager.default
        var bySize: [Int: [URL]] = [:]
        for file in files {
            if let size = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize, size >= 1 << 20 {
                bySize[size, default: []].append(file)
            }
        }
        for group in bySize.values where group.count > 1 {
            // Keep the copy with the longest path (the real one inside a framework), link the rest to it.
            let sorted = group.sorted { $0.path.count > $1.path.count }
            let original = sorted[0]
            let originalData = try Data(contentsOf: original, options: .alwaysMapped)
            for copy in sorted.dropFirst() where (try? Data(contentsOf: copy, options: .alwaysMapped)) == originalData {
                try fm.removeItem(at: copy)
                try fm.createSymbolicLink(atPath: copy.path, withDestinationPath: relativePath(from: copy, to: original))
            }
        }
    }

    // MARK: Sharing files with the built-in copy

    /// Lists every file of a slimmed tool folder with the SHA-256 it had before the build
    /// stripped it ("<hash>  <path>" lines). Saved next to the built-in tool as `originals`.
    static let originalsFile = "originals"

    static func originals(of folder: URL) throws -> String {
        try regularFiles(in: folder).map { (path: relative($0, in: folder), hash: try sha256($0)) }
            .sorted { $0.path < $1.path }
            .map { "\($0.hash)  \($0.path)" }
            .joined(separator: "\n") + "\n"
    }

    /// An update usually changes only a few of yt-dlp's files (the program itself, rarely Python).
    /// Files the built-in copy already has become hard links to it, so they take no extra space.
    /// Anything that can't be linked (e.g. Smurk is on another disk) simply stays a normal file.
    static func shareUnchanged(_ folder: URL, with builtIn: URL) {
        guard let list = try? String(contentsOf: builtIn.appending(path: originalsFile), encoding: .utf8) else { return }
        var known: [String: String] = [:]
        for line in list.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            if parts.count == 2 { known[parts[1].trimmingCharacters(in: .whitespaces)] = String(parts[0]) }
        }
        let fm = FileManager.default
        for file in regularFiles(in: folder) {
            let path = relative(file, in: folder)
            guard let hash = known[path], (try? sha256(file)) == hash else { continue }
            let original = builtIn.appending(path: path)
            let temp = file.deletingLastPathComponent().appending(path: ".\(UUID().uuidString)")
            do {
                try fm.linkItem(at: original, to: temp)
                guard rename(temp.path, file.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
            } catch {
                try? fm.removeItem(at: temp)
            }
        }
    }

    private static func relative(_ file: URL, in folder: URL) -> String {
        String(file.standardizedFileURL.path.dropFirst(folder.standardizedFileURL.path.count).trimmingPrefix("/"))
    }

    private static func sha256(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func relativePath(from link: URL, to target: URL) -> String {
        let from = link.deletingLastPathComponent().standardizedFileURL.pathComponents
        let to = target.standardizedFileURL.pathComponents
        var shared = 0
        while shared < min(from.count, to.count), from[shared] == to[shared] { shared += 1 }
        return (Array(repeating: "..", count: from.count - shared) + to[shared...]).joined(separator: "/")
    }
}

private extension Data {
    nonisolated func bigEndian<T: FixedWidthInteger>(_: T.Type, at offset: Int) -> T {
        var value: T = 0
        for byte in self[startIndex + offset..<startIndex + offset + MemoryLayout<T>.size] { value = value << 8 | T(byte) }
        return value
    }
}
