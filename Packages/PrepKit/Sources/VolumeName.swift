import Foundation

public enum VolumeName {
    /// Why this name cannot be used, or nil when it can.
    public static func problem(_ name: String, format: DiskFormat?) -> String? {
        if name.isEmpty { return "Name is empty" }
        if name.hasPrefix(".") { return "Name cannot start with a dot" }
        if name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            return "Name has invalid characters"
        }
        if name.contains("/") || name.contains(":") { return "Name cannot contain / or :" }
        if format == .exfat {
            if name.utf16.count > 11 { return "11 characters max" }   // an emoji takes two
            if name.contains(where: { "\"*<>?\\|".contains($0) }) { return "Name has characters exFAT does not allow" }
        } else if format == .ntfs {
            if name.utf16.count > 32 { return "32 characters max" }
            if name.contains(where: { "\"*<>?\\|".contains($0) }) { return "Name has characters NTFS does not allow" }
        } else if name.utf8.count > 127 {
            return "Name is too long"
        }
        return nil
    }

    /// The name for drive `index` of `count`: one drive keeps the name, several get _01, _02, ...
    public static func numbered(_ base: String, index: Int, count: Int) -> String {
        count > 1 ? base + "_" + String(format: "%02d", index + 1) : base
    }
}
