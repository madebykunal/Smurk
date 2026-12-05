import Foundation

/// One line of output from a child process.
nonisolated struct OutputLine: Sendable {
    let text: String
    let isError: Bool
}

/// Splits raw bytes into lines (handles both \n and \r).
nonisolated private final class LineBuffer: @unchecked Sendable {
    private var data = Data()

    func append(_ chunk: Data) -> [String] {
        data.append(chunk)
        var lines: [String] = []
        var lineStart = 0
        data.withUnsafeBytes { bytes in
            for i in 0..<bytes.count where bytes[i] == 0x0A || bytes[i] == 0x0D {
                if i > lineStart { lines.append(String(decoding: bytes[lineStart..<i], as: UTF8.self)) }
                lineStart = i + 1
            }
        }
        // Keep only the unfinished last line (one copy per chunk, not per line).
        if lineStart > 0 { data = data.subdata(in: data.startIndex + lineStart..<data.endIndex) }
        return lines
    }

    func flush() -> String? {
        defer { data.removeAll() }
        return data.isEmpty ? nil : String(decoding: data, as: UTF8.self)
    }
}

/// A running child process whose output can be consumed as an ordered async stream.
nonisolated final class RunningProcess: @unchecked Sendable {
    private let process = Process()
    private let stdoutPipe = Pipe()
    private let stderrPipe = Pipe()
    let lines: AsyncStream<OutputLine>

    /// `qos` .utility lets macOS run long downloads on the efficiency cores, saving battery.
    init(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil,
         qos: QualityOfService = .userInitiated) throws {
        let (stream, continuation) = AsyncStream.makeStream(of: OutputLine.self)
        lines = stream

        process.executableURL = executable
        process.arguments = arguments
        if let environment { process.environment = environment }
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = FileHandle.nullDevice
        process.qualityOfService = qos

        let group = DispatchGroup()
        for (pipe, isError) in [(stdoutPipe, false), (stderrPipe, true)] {
            group.enter()
            let buffer = LineBuffer()
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    if let rest = buffer.flush() { continuation.yield(.init(text: rest, isError: isError)) }
                    group.leave()
                    return
                }
                for line in buffer.append(chunk) {
                    continuation.yield(.init(text: line, isError: isError))
                }
            }
        }
        process.terminationHandler = { _ in
            group.notify(queue: .global()) { continuation.finish() }
        }
        try process.run()
    }

    var exitCode: Int32 { process.isRunning ? -1 : process.terminationStatus }

    /// Asks the process to stop politely, then forcefully.
    func stop() {
        guard process.isRunning else { return }
        process.interrupt()
        let p = process
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            if p.isRunning { p.terminate() }
        }
    }
}

nonisolated enum Shell {
    struct Result: Sendable {
        let status: Int32
        let output: String
        let errors: String
    }

    /// Runs a process to completion and collects its output. Cancelling the task stops the process.
    static func run(_ executable: URL, _ arguments: [String], environment: [String: String]? = nil) async throws -> Result {
        let running = try RunningProcess(executable, arguments, environment: environment)
        return await withTaskCancellationHandler {
            var out: [String] = []
            var err: [String] = []
            for await line in running.lines {
                if line.isError { err.append(line.text) } else { out.append(line.text) }
            }
            return Result(status: running.exitCode, output: out.joined(separator: "\n"), errors: err.joined(separator: "\n"))
        } onCancel: {
            running.stop()
        }
    }
}
