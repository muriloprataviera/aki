import Foundation

/// How much room Aki's pictures take, next to the disk they're on, and which of
/// them nothing needs any more (their marks are done or gone).
public struct DiskUsage: Sendable, Equatable {
    public var imageBytes: Int64 = 0
    public var imageCount = 0
    /// Pictures no pending mark points to.
    public var unusedBytes: Int64 = 0
    public var unusedCount = 0
    public var diskFree: Int64 = 0
    public var diskTotal: Int64 = 0

    public init() {}

    /// Share of the disk the pictures take (0…1).
    public var shareOfDisk: Double { diskTotal > 0 ? Double(imageBytes) / Double(diskTotal) : 0 }

    public static func measure(pending: [Annotation], home: AkiHome = .default) -> DiskUsage {
        var usage = DiskUsage()
        let used = Set(pending.compactMap { $0["image_path"]?.string }.map { URL(filePath: $0).standardizedFileURL.path })
        for file in files(home: home) {
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            usage.imageBytes += size
            usage.imageCount += 1
            if !used.contains(file.standardizedFileURL.path) {
                usage.unusedBytes += size
                usage.unusedCount += 1
            }
        }
        #if os(macOS)
        if let values = try? home.url.deletingLastPathComponent().resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        {
            // To the GB: it moves every second, and each change redrew the sidebar.
            usage.diskFree = (values.volumeAvailableCapacityForImportantUsage ?? 0) / 1_000_000_000 * 1_000_000_000
            usage.diskTotal = Int64(values.volumeTotalCapacity ?? 0)
        }
        #else
        if let values = try? FileManager.default.attributesOfFileSystem(forPath: home.url.deletingLastPathComponent().path) {
            let free = (values[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
            usage.diskFree = free / 1_000_000_000 * 1_000_000_000
            usage.diskTotal = (values[.systemSize] as? NSNumber)?.int64Value ?? 0
        }
        #endif
        return usage
    }

    /// Deletes the pictures no pending mark needs. Returns the bytes freed.
    @discardableResult
    public static func clean(pending: [Annotation], home: AkiHome = .default) -> Int64 {
        let used = Set(pending.compactMap { $0["image_path"]?.string }.map { URL(filePath: $0).standardizedFileURL.path })
        var freed: Int64 = 0
        for file in files(home: home) where !used.contains(file.standardizedFileURL.path) && !justMade(file) {
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            if (try? FileManager.default.removeItem(at: file)) != nil { freed += size }
        }
        return freed
    }

    /// Every picture: each mark's folder (marks/<day>/<code>/) and the old images/.
    /// Pictures only: a mark's record (mark.json) stays with it.
    private static func files(home: AkiHome) -> [URL] {
        ["marks", "images"].flatMap { name -> [URL] in
            guard let walker = FileManager.default.enumerator(
                at: home.url.appending(path: name), includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles])
            else { return [] }
            return walker.compactMap { $0 as? URL }.filter {
                ["jpg", "jpeg", "png", "webp"].contains($0.pathExtension.lowercased())
                    && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
        }
    }

    /// Written in the last ten minutes: a mark saved after the pending list was read
    /// (its picture is new, the list doesn't know it yet).
    private static func justMade(_ file: URL) -> Bool {
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return modified.map { Date().timeIntervalSince($0) < 600 } ?? false
    }

    /// Keeps the pictures under `maxBytes`: the ones no waiting mark needs go, oldest
    /// first. A waiting mark's picture is never taken (the agent hasn't seen it yet).
    /// Returns the bytes freed.
    @discardableResult
    public static func trim(toMax maxBytes: Int64, pending: [Annotation], home: AkiHome = .default) -> Int64 {
        let used = Set(pending.compactMap { $0["image_path"]?.string }.map { URL(filePath: $0).standardizedFileURL.path })
        let all = files(home: home).map { file -> (URL, Int64, Date, Bool) in
            let v = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return (file, Int64(v?.fileSize ?? 0), v?.contentModificationDate ?? .distantPast,
                    used.contains(file.standardizedFileURL.path))
        }
        var total = all.reduce(Int64(0)) { $0 + $1.1 }
        guard total > maxBytes else { return 0 }
        var freed: Int64 = 0
        for (file, size, _, _) in all.filter({ !$0.3 && !justMade($0.0) }).sorted(by: { $0.2 < $1.2 }) where total > maxBytes {
            if (try? FileManager.default.removeItem(at: file)) != nil {
                total -= size
                freed += size
            }
        }
        return freed
    }
}
