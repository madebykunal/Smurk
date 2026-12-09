// Runs yt-dlp's YouTube challenge solver with macOS's own JavaScript engine (JavaScriptCore,
// the one Safari uses), so Smurk doesn't have to ship one (Deno alone was 78 MB).
//
// yt-dlp talks to it the way it talks to QuickJS:
//   qjs --help                  → prints a QuickJS-ng version line (how yt-dlp detects the runtime)
//   qjs --script <file.js>      → runs the file; console.log goes to standard output
// Anything printed to standard error, or a non-zero exit, tells yt-dlp the solve failed.
import Foundation
import JavaScriptCore

let arguments = Array(CommandLine.arguments.dropFirst())

if arguments.isEmpty || arguments.contains("--help") || arguments.contains("-h") {
    // yt-dlp warns about QuickJS-ng versions below 0.12 (slow); JavaScriptCore isn't slow.
    print("QuickJS-ng version 1.0.0 (Smurk: macOS JavaScriptCore)")
    exit(0)
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

guard let path = arguments.last(where: { !$0.hasPrefix("-") }) else { fail("usage: qjs --script <file.js>") }
guard let source = try? String(contentsOfFile: path, encoding: .utf8) else { fail("can't read \(path)") }
guard let context = JSContext() else { fail("JavaScriptCore isn't available") }

context.exceptionHandler = { _, exception in
    fail(exception?.toString() ?? "JavaScript error")
}

let log: @convention(block) () -> Void = {
    let parts = (JSContext.currentArguments() as? [JSValue] ?? []).map { $0.toString() ?? "" }
    FileHandle.standardOutput.write(Data((parts.joined(separator: " ") + "\n").utf8))
}
let console = JSValue(newObjectIn: context)
console?.setObject(log, forKeyedSubscript: "log" as NSString)
context.setObject(console, forKeyedSubscript: "console" as NSString)

context.evaluateScript(source, withSourceURL: URL(filePath: path))
exit(0)
