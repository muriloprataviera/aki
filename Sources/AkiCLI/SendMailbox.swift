import AkiCore
import AkiSidebar
import Foundation

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// How History (its own process) sends through the bar's courier, so a session gets one
/// send at a time and the buttons in both say how it went (the Mac has one process for
/// both). History leaves a request in `outbox/`; the bar takes it, sends, and writes how
/// each session's send went to `delivery.json`. With no bar running, History sends itself.
enum SendMailbox {
    struct Request: Codable {
        init(now: [String] = [], later: [String] = [], all: Bool = false, quit: Bool = false, open: String? = nil) {
            self.open = open
            self.now = now
            self.later = later
            self.all = all
            self.quit = quit
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            now = try c.decodeIfPresent([String].self, forKey: .now) ?? []
            later = try c.decodeIfPresent([String].self, forKey: .later) ?? []
            all = try c.decodeIfPresent(Bool.self, forKey: .all) ?? false
            quit = try c.decodeIfPresent(Bool.self, forKey: .quit) ?? false
            open = try c.decodeIfPresent(String.self, forKey: .open)
        }

        /// Sessions to send to: now (every open mark again when `all`), or after the usual wait.
        var now: [String] = []
        var later: [String] = []
        var all = false
        /// Quit Aki (Settings' footer), the bar and all, until the next login.
        var quit = false
        /// A session to go to (History's "Open now"): the bar brings its window up.
        var open: String?
    }

    struct States: Codable {
        var states: [String: DeliveryState]
    }

    static func outbox(_ home: AkiHome = .default) -> URL { home.url.appending(path: "outbox") }
    static func statesURL(_ home: AkiHome = .default) -> URL { home.url.appending(path: "delivery.json") }
    static func lockURL(_ home: AkiHome = .default) -> URL { home.url.appending(path: "bar.lock") }
    /// Touched by Settings while open: the bar then saves its usage at every pass, for
    /// Settings to read (one writer, never ten minutes behind).
    static func settingsOpenURL(_ home: AkiHome = .default) -> URL { home.url.appending(path: "settings-open") }
    static func settingsOpen(home: AkiHome = .default) -> Bool {
        guard let at = (try? FileManager.default.attributesOfItem(atPath: settingsOpenURL(home).path))?[.modificationDate] as? Date
        else { return false }
        return Date().timeIntervalSince(at) < 150
    }
    static func markSettingsOpen(home: AkiHome = .default) {
        let url = settingsOpenURL(home)
        if !FileManager.default.createFile(atPath: url.path, contents: nil) {
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        }
    }

    // MARK: History's side

    static func post(_ request: Request, home: AkiHome = .default) -> Bool {
        let folder = outbox(home)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let data = try? JSONEncoder().encode(request) else { return false }
        return (try? data.write(to: folder.appending(path: UUID().uuidString + ".json"), options: .atomic)) != nil
    }

    static func states(home: AkiHome = .default) -> [String: DeliveryState] {
        guard let data = try? Data(contentsOf: statesURL(home)) else { return [:] }
        return (try? JSONDecoder().decode(States.self, from: data))?.states ?? [:]
    }

    /// Whether a bar is running (it holds the lock while it lives).
    static func barRunning(home: AkiHome = .default) -> Bool {
        let fd = open(lockURL(home).path, O_RDONLY)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        if flock(fd, LOCK_SH | LOCK_NB) == 0 {
            flock(fd, LOCK_UN)
            return false
        }
        return true
    }

    // MARK: The bar's side

    /// Held for the bar's whole life; nil when another bar already holds it.
    static func hold(home: AkiHome = .default) -> Int32? {
        try? FileManager.default.createDirectory(at: home.url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let fd = open(lockURL(home).path, O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { return nil }
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return nil
        }
        return fd
    }

    /// The requests waiting, oldest first; each is gone once read.
    static func take(home: AkiHome = .default) -> [Request] {
        let folder = outbox(home)
        guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
        else { return [] }
        let dated = files.filter { $0.pathExtension == "json" }.map {
            ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast)
        }
        return dated.sorted { $0.1 < $1.1 }.compactMap { url, _ in
            defer { try? FileManager.default.removeItem(at: url) }
            return (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Request.self, from: $0) }
        }
    }

    /// The session marks go to, as the bar has it (History numbers the sessions with it).
    static func destinationURL(_ home: AkiHome = .default) -> URL { home.url.appending(path: "destination") }
    static func writeDestination(_ id: String?, home: AkiHome = .default) {
        try? Data((id ?? "").utf8).write(to: destinationURL(home), options: .atomic)
    }
    static func destination(home: AkiHome = .default) -> String? {
        (try? String(contentsOf: destinationURL(home), encoding: .utf8)).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func write(_ states: [String: DeliveryState], home: AkiHome = .default) {
        guard let data = try? JSONEncoder().encode(States(states: states)) else { return }
        try? data.write(to: statesURL(home), options: .atomic)
    }
}
