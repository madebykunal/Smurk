// Build-time entry point for Slimmer (the same code the app uses on updates).
// Usage: slim-tools <folder>…
// On top of what the app does to updates, the build also removes debugging symbols from
// the libraries (strip -x, then re-sign), which needs the developer tools. Each folder gets
// an `originals` list first, so a later update can tell which of its files are unchanged.
import Foundation

func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/xcrun")
    process.arguments = [tool] + arguments
    process.standardError = FileHandle.nullDevice  // "will invalidate the code signature", "replacing existing signature"
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw CocoaError(.executableLoad) }
}

/// Libraries only (MH_DYLIB / MH_BUNDLE). Programs are left alone: yt-dlp's program has its
/// Python code appended after the Mach-O part, which strip would throw away.
func isLibrary(_ file: URL) -> Bool {
    guard let handle = try? FileHandle(forReadingFrom: file),
          let header = try? handle.read(upToCount: 16), header.count == 16 else { return false }
    try? handle.close()
    let magic = header.withUnsafeBytes { $0.load(fromByteOffset: 0, as: UInt32.self) }
    let fileType = header.withUnsafeBytes { $0.load(fromByteOffset: 12, as: UInt32.self) }
    return magic == 0xFEED_FACF && (fileType == 6 || fileType == 8)
}

for path in CommandLine.arguments.dropFirst() {
    let folder = URL(filePath: path, directoryHint: .isDirectory)
    try Slimmer.slim(folder)
    let originals = try Slimmer.originals(of: folder)
    for file in Slimmer.regularFiles(in: folder) where isLibrary(file) {
        try run("strip", ["-x", file.path])
        try run("codesign", ["--force", "--sign", "-", file.path])
    }
    try originals.write(to: folder.appending(path: Slimmer.originalsFile), atomically: true, encoding: .utf8)
}
