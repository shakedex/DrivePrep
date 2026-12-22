import Foundation

/// A folder tree written as indented lines:
///
///     Footage
///       A_Cam
///       B_Cam
///     Audio
public enum FolderTree {
    /// Relative paths for every folder, parents first.
    public static func paths(from text: String) -> [String] {
        var stack: [(indent: Int, name: String)] = []
        var result: [String] = []
        for line in text.components(separatedBy: .newlines) {
            let expanded = line.replacingOccurrences(of: "\t", with: "  ")
            var name = expanded.trimmingCharacters(in: .whitespaces)
            name = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            if name.isEmpty || name == "." || name == ".." { continue }
            let indent = expanded.prefix { $0 == " " }.count
            while let last = stack.last, last.indent >= indent { stack.removeLast() }
            stack.append((indent, name))
            let path = stack.map(\.name).joined(separator: "/")
            if !result.contains(path) { result.append(path) }
        }
        return result
    }

    /// Creates the folders inside `root`. Existing folders are left as they are.
    public static func create(_ paths: [String], in root: URL) throws {
        let base = root.standardizedFileURL.path
        for path in paths {
            let url = root.appendingPathComponent(path, isDirectory: true).standardizedFileURL
            guard url.path.hasPrefix(base.hasSuffix("/") ? base : base + "/") else {
                throw PrepError.refused("folder outside the drive")
            }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}

public struct FolderTemplate: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var text: String
    public init(id: UUID = UUID(), name: String, text: String) { self.id = id; self.name = name; self.text = text }
}

/// The saved folder templates. A file that exists but cannot be read is never overwritten.
public final class TemplateStore {
    public let file: URL
    public private(set) var unreadable = false

    public init(file: URL) { self.file = file }

    public static var standardFile: URL {
        URL.applicationSupportDirectory.appendingPathComponent("DrivePrep/folder-templates.json")
    }

    public static let starter = [FolderTemplate(name: "Shoot", text: "Footage\nAudio\nReports")]

    public func load() -> [FolderTemplate] {
        guard FileManager.default.fileExists(atPath: file.path) else { unreadable = false; return Self.starter }
        guard let data = try? Data(contentsOf: file),
              let templates = try? JSONDecoder().decode([FolderTemplate].self, from: data) else {
            unreadable = true
            return []
        }
        unreadable = false
        return templates
    }

    public func save(_ templates: [FolderTemplate]) throws {
        if unreadable { throw PrepError.refused("the templates file could not be read, so it is left untouched") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(templates).write(to: file, options: .atomic)
    }
}
