import Foundation
import Testing

/// Only PrepKit may erase, unmount or partition, and inside PrepKit only Prepper.swift.
/// Never weaken this test.
@Suite struct EraseCapabilitySweepTests {
    static let repo = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func swiftFiles(in folder: String) throws -> [URL] {
        let root = repo.appendingPathComponent(folder)
        let enumerator = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    }

    @Test func theAppCannotTouchADisk() throws {
        let forbidden = ["diskutil", "eraseDisk", "eraseVolume", "partitionDisk", "unmount", "newfs", "hdiutil",
                         "DADiskUnmount", "DADiskEject", "DADiskMount", "Process(", "NSTask", "posix_spawn", "/dev/"]
        let files = try Self.swiftFiles(in: "DrivePrep/Sources")
        #expect(!files.isEmpty)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for word in forbidden {
                #expect(!source.contains(word), "\(file.lastPathComponent) contains \(word)")
            }
        }
    }

    @Test func onlyPrepperErases() throws {
        let destructive = ["eraseDisk", "eraseVolume", "partitionDisk", "unmount", "newfs", "secureErase",
                           "zeroDisk", "randomDisk", "DADiskUnmount", "DADiskEject"]
        var eraseCalls = 0
        for file in try Self.swiftFiles(in: "Packages/PrepKit/Sources") {
            let source = try String(contentsOf: file, encoding: .utf8)
            if file.lastPathComponent == "Prepper.swift" {
                eraseCalls = source.components(separatedBy: "\"eraseDisk\"").count - 1
                continue
            }
            for word in destructive {
                #expect(!source.contains(word), "\(file.lastPathComponent) contains \(word)")
            }
        }
        #expect(eraseCalls == 1)
    }
}
