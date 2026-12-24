import Foundation
import os

public struct CommandOutput: Sendable {
    public var status: Int32
    public var stdout: Data
    public var stderr: String
    public init(status: Int32, stdout: Data, stderr: String = "") {
        self.status = status; self.stdout = stdout; self.stderr = stderr
    }
    public var text: String { String(decoding: stdout, as: UTF8.self) }

    /// The command, its exit status and everything it said.
    func log(_ tool: String, _ arguments: [String]) -> String {
        let said = [stderr, text].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return (["\(tool.split(separator: "/").last ?? "") \(arguments.joined(separator: " "))", "Exit \(status)"] + said)
            .joined(separator: "\n")
    }
}

/// Runs a command-line tool. Tests replace it, so no test reaches a device.
public protocol CommandRunner: Sendable {
    func run(_ tool: String, _ arguments: [String]) async throws -> CommandOutput
}

public struct LiveCommandRunner: CommandRunner {
    private static let logger = Logger(subsystem: "com.shakedex.DrivePrep", category: "disk")

    public init() {}

    /// Failures go to the Mac's log in full, everything else without its output.
    public func run(_ tool: String, _ arguments: [String]) async throws -> CommandOutput {
        let output = try await launch(tool, arguments)
        if output.status == 0 {
            Self.logger.info("\(tool, privacy: .public) \(arguments.joined(separator: " "), privacy: .public)")
        } else {
            Self.logger.error("\(output.log(tool, arguments), privacy: .public)")
        }
        return output
    }

    private func launch(_ tool: String, _ arguments: [String]) async throws -> CommandOutput {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: tool)
                process.arguments = arguments
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do { try process.run() } catch {
                    continuation.resume(throwing: PrepError.commandFailed("macOS didn’t start the job"))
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
