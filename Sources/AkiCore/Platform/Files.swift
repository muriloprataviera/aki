import Foundation

/// A file's identity (its inode), to tell a log replaced under the same name.
enum FileIdentity {
    #if os(macOS)
    static let key = URLResourceKey.fileIdentifierKey
    static func of(_ values: URLResourceValues, at url: URL) -> Int? { values.fileIdentifier.map { Int($0) } }
    #else
    static let key = URLResourceKey.fileSizeKey
    static func of(_ values: URLResourceValues, at url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.systemFileNumber] as? Int
    }
    #endif
}

/// The system's trash, so what Aki clears can come back.
public enum Trash {
    public static func move(_ url: URL) -> Bool {
        #if os(macOS)
        return (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil
        #else
        // The freedesktop.org trash (GNOME, KDE…): the file plus a note of where it was.
        let home = ProcessInfo.processInfo.environment["XDG_DATA_HOME"].map { URL(filePath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share")
        let trash = home.appending(path: "Trash")
        let files = trash.appending(path: "files"), info = trash.appending(path: "info")
        // The user's alone, like the folders the files came from.
        let own: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for folder in [trash, files, info] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: own)
        }
        var name = url.lastPathComponent
        var n = 1
        while FileManager.default.fileExists(atPath: files.appending(path: name).path)
                || FileManager.default.fileExists(atPath: info.appending(path: name + ".trashinfo").path) {
            n += 1
            name = "\(url.deletingPathExtension().lastPathComponent) \(n)" + (url.pathExtension.isEmpty ? "" : ".\(url.pathExtension)")
        }
        let date = Date().formatted(.iso8601.year().month().day().dateSeparator(.dash).time(includingFractionalSeconds: false).timeSeparator(.colon))
        let path = url.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? url.path
        let note = "[Trash Info]\nPath=\(path)\nDeletionDate=\(date)\n"
        guard (try? note.write(to: info.appending(path: name + ".trashinfo"), atomically: true, encoding: .utf8)) != nil
        else { return false }
        guard (try? FileManager.default.moveItem(at: url, to: files.appending(path: name))) != nil else {
            try? FileManager.default.removeItem(at: info.appending(path: name + ".trashinfo"))
            return false
        }
        return true
        #endif
    }
}
