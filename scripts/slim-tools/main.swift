// Build-time entry point for Slimmer (the same code the app uses on updates).
// Usage: slim-tools <folder>…
import Foundation

for path in CommandLine.arguments.dropFirst() {
    try Slimmer.slim(URL(filePath: path, directoryHint: .isDirectory))
}
