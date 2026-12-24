import Foundation

public enum VolumeName {
    /// Why this name cannot be used, or nil when it can.
    public static func problem(_ name: String, format: DiskFormat?) -> String? {
        if name.isEmpty { return "Needs a name" }
        if name.hasPrefix(".") { return "Can’t start with a dot" }
        if name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "Has a character that can’t be used"
        }
        if name.contains("/") || name.contains(":") { return "Can’t use / or :" }
        if format == .exfat {
            if name.utf16.count > 11 { return "11 characters max" }   // an emoji takes two
            if name.contains(where: { "\"*<>?\\|".contains($0) }) { return "Can’t use \" * < > ? \\ |" }
        } else if format == .ntfs {
            if name.utf16.count > 32 { return "32 characters max" }
            if name.contains(where: { "\"*<>?\\|".contains($0) }) { return "Can’t use \" * < > ? \\ |" }
        } else if name.utf8.count > 127 {
            return "Too long"
        }
        return nil
    }

    /// The name for drive `index` of `count`: one drive keeps the name, several get _01, _02, ...
    public static func numbered(_ base: String, index: Int, count: Int) -> String {
        count > 1 ? base + "_" + String(format: "%02d", index + 1) : base
    }
}
