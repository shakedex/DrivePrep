import Foundation

/// Writes one large file and reads it back, bypassing the Mac's cache: the same kind of load
/// as offloading camera files. The file is always removed.
public enum SpeedTest {
    public enum Phase: Sendable { case write, read }
    static let fileName = ".driveprep-speedtest"

    public static func run(in directory: URL, bytes: Int64, blockSize: Int = 8 << 20,
                           progress: @escaping @Sendable (Phase, Double) -> Void) async throws -> SpeedResult {
        let cancelled = Flag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try runBlocking(in: directory, bytes: bytes, blockSize: blockSize,
                                        cancelled: cancelled, progress: progress)
                    })
                }
            }
        } onCancel: { cancelled.set() }
    }

    private static func leftoverPath(in mount: String) -> String {
        URL(fileURLWithPath: mount, isDirectory: true).appendingPathComponent(fileName).path
    }

    /// The size of a test file left behind, or nil. Only a plain file with exactly our name counts.
    static func leftover(in mount: String) -> Int64? {
        var info = stat()
        guard lstat(leftoverPath(in: mount), &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return Int64(info.st_size)
    }

    /// Deletes that one file and nothing else.
    static func removeLeftover(in mount: String) throws {
        guard leftover(in: mount) != nil else { return }
        guard unlink(leftoverPath(in: mount)) == 0 else { throw failure("Couldn’t remove the test file") }
    }

    static func runBlocking(in directory: URL, bytes: Int64, blockSize: Int, cancelled: Flag,
                            progress: (Phase, Double) -> Void) throws -> SpeedResult {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityKey])
        if let free = values?.volumeAvailableCapacity, Int64(free) < bytes + (64 << 20) {
            throw PrepError.notEnoughSpace
        }
        let path = directory.appendingPathComponent(fileName).path
        defer { unlink(path) }

        var raw: UnsafeMutableRawPointer?
        guard posix_memalign(&raw, 16384, blockSize) == 0, let buffer = raw else {
            throw PrepError.commandFailed("Out of memory")
        }
        defer { free(buffer) }
        arc4random_buf(buffer, blockSize)   // random data, so the drive cannot compress it away

        // Report whole percents only, so a fast drive does not flood the window with updates.
        var lastPercent = -1
        func report(_ phase: Phase, _ done: Int64) {
            let percent = Int(Double(done) / Double(bytes) * 100)
            if percent != lastPercent { lastPercent = percent; progress(phase, Double(percent) / 100) }
        }

        // Write.
        let writeFD = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        guard writeFD >= 0 else { throw failure("Couldn’t write to the drive") }
        _ = fcntl(writeFD, F_NOCACHE, 1)
        let writeStart = DispatchTime.now()
        var done: Int64 = 0
        // One speed reading per hundredth of the file, to show where a drive slows down.
        let sliceSize = max(bytes / 100, Int64(blockSize))
        var samples: [Double] = []
        var sliceBytes: Int64 = 0
        var sliceStart = DispatchTime.now()
        while done < bytes {
            if cancelled.isSet { close(writeFD); throw CancellationError() }
            let count = Int(min(Int64(blockSize), bytes - done))
            var offset = 0
            while offset < count {
                let n = write(writeFD, buffer + offset, count - offset)
                if n <= 0 { close(writeFD); throw failure("Couldn’t write to the drive") }
                offset += n
            }
            done += Int64(count)
            sliceBytes += Int64(count)
            if sliceBytes >= sliceSize {
                samples.append(Double(sliceBytes) / 1_000_000 / max(seconds(since: sliceStart), 0.000_001))
                sliceBytes = 0
                sliceStart = DispatchTime.now()
            }
            report(.write, done)
        }
        if sliceBytes > 0 {   // what is left after the last full slice
            samples.append(Double(sliceBytes) / 1_000_000 / max(seconds(since: sliceStart), 0.000_001))
        }
        if fcntl(writeFD, F_FULLFSYNC) != 0 { fsync(writeFD) }   // count the time until it is really on the drive
        let writeSeconds = seconds(since: writeStart)
        close(writeFD)

        // Read back.
        let readFD = open(path, O_RDONLY)
        guard readFD >= 0 else { throw failure("Couldn’t read from the drive") }
        defer { close(readFD) }
        _ = fcntl(readFD, F_NOCACHE, 1)
        let readStart = DispatchTime.now()
        done = 0
        while done < bytes {
            if cancelled.isSet { throw CancellationError() }
            let n = read(readFD, buffer, blockSize)
            if n < 0 { throw failure("Couldn’t read from the drive") }
            if n == 0 { break }
            done += Int64(n)
            report(.read, done)
        }
        let readSeconds = seconds(since: readStart)

        let megabytes = Double(bytes) / 1_000_000
        return SpeedResult(writeMBps: megabytes / max(writeSeconds, 0.000_001),
                           readMBps: megabytes / max(readSeconds, 0.000_001),
                           writeSamples: samples, sampleBytes: sliceSize)
    }

    private static func seconds(since start: DispatchTime) -> Double {
        Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
    }

    private static func failure(_ what: String) -> PrepError {
        .commandFailed("\(what): \(String(cString: strerror(errno)))")
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.withLock { value = true } }
    var isSet: Bool { lock.withLock { value } }
}
