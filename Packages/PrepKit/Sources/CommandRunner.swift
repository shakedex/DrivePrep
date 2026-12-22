import Foundation

public struct CommandOutput: Sendable {
    public var status: Int32
    public var stdout: Data
    public var stderr: String
    public init(status: Int32, stdout: Data, stderr: String = "") {
        self.status = status; self.stdout = stdout; self.stderr = stderr
    }
    public var text: String { String(decoding: stdout, as: UTF8.self) }
}

/// Runs a command-line tool. Tests replace it, so no test reaches a device.
public protocol CommandRunner: Sendable {
    func run(_ tool: String, _ arguments: [String]) async throws -> CommandOutput
}

public struct LiveCommandRunner: CommandRunner {
    public init() {}

    public func run(_ tool: String, _ arguments: [String]) async throws -> CommandOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: tool)
                process.arguments = arguments
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do { try process.run() } catch {
                    continuation.resume(throwing: PrepError.commandFailed("Could not run \(tool)"))
                    return
                }
                // Drain both pipes at once so neither can fill up and stall the tool.
                var errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    errData = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                process.waitUntilExit()
                continuation.resume(returning: CommandOutput(
                    status: process.terminationStatus, stdout: outData,
                    stderr: String(decoding: errData, as: UTF8.self)))
            }
        }
    }
}
