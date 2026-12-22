import Foundation
import PrepKit

/// How drives were formatted last time, offered again for the next ones.
struct Recipe: Codable, Equatable {
    var format = DiskFormat.exfat
    var stopsSpotlight = true
    var addsFolders = false
}

/// One folder in the tree that gets added to a drive.
struct Folder: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var children: [Folder] = []

    /// Reads the saved form: one folder per line, two spaces deeper for each level.
    static func parse(_ text: String) -> [Folder] {
        var lines = text.components(separatedBy: .newlines)
            .map { (depth: $0.prefix { $0 == " " }.count, name: $0.trimmingCharacters(in: .whitespaces)) }
            .filter { !$0.name.isEmpty }[...]

        func read(deeperThan limit: Int) -> [Folder] {
            var folders: [Folder] = []
            while let line = lines.first, line.depth > limit {
                lines.removeFirst()
                folders.append(Folder(name: line.name, children: read(deeperThan: line.depth)))
            }
            return folders
        }
        return read(deeperThan: -1)
    }

    /// Folders without a name yet are left out, along with anything inside them.
    static func text(_ folders: [Folder], depth: Int = 0) -> String {
        folders.compactMap { folder in
            let name = folder.name.trimmingCharacters(in: .whitespaces)
            if name.isEmpty { return nil }
            let line = String(repeating: "  ", count: depth) + name
            let inside = text(folder.children, depth: depth + 1)
            return inside.isEmpty ? line : line + "\n" + inside
        }.joined(separator: "\n")
    }
}
