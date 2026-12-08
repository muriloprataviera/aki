import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// What Aki asks the system about other processes, in one place per system: macOS asks
/// the kernel (`sysctl`, `proc_pidinfo`), Linux reads `/proc`. A new system adds its
/// branch here and the rest of the core stays as is.
public enum Kernel {
    /// The process that started this one.
    public static func parent(of pid: Int32) -> Int32? {
        #if canImport(Darwin)
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
        #else
        return stat(of: pid).flatMap { Int32($0[1]) }
        #endif
    }

    /// When a process started.
    public static func started(_ pid: Int32) -> Date? {
        #if canImport(Darwin)
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let time = info.kp_proc.p_starttime
        guard time.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000)
        #else
        // Field 22 of /proc/<pid>/stat: clock ticks after boot; boot time from /proc/stat.
        guard let fields = stat(of: pid), fields.count > 19, let ticks = Double(fields[19]),
              let boot = bootTime else { return nil }
        let hertz = Double(sysconf(Int32(_SC_CLK_TCK)))
        return Date(timeIntervalSince1970: boot + ticks / (hertz > 0 ? hertz : 100))
        #endif
    }

    /// The folder a process is working in.
    public static func workingDirectory(of pid: Int32) -> String? {
        #if canImport(Darwin)
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
        #else
        let path = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(pid)/cwd")
        return path?.isEmpty == false ? path : nil
        #endif
    }

    /// One variable of a process's environment (as it was when it started).
    public static func environment(_ name: String, of pid: Int32) -> String? {
        #if canImport(Darwin)
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0, size <= 4 * 1024 * 1024 else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0 else { return nil }
        return environment(name, inProcessArguments: Data(bytes.prefix(size)))
        #else
        guard let data = FileManager.default.contents(atPath: "/proc/\(pid)/environ") else { return nil }
        let prefix = Array((name + "=").utf8)
        for entry in data.split(separator: 0) where entry.starts(with: prefix) {
            let value = String(decoding: entry.dropFirst(prefix.count), as: UTF8.self)
            return value.isEmpty ? nil : value
        }
        return nil
        #endif
    }

    /// One variable from macOS's `KERN_PROCARGS2` block (argc, the executable, argv, then
    /// the environment). Only the environment is read: a prompt mentioning a variable in
    /// its arguments is not the variable.
    public static func environment(_ name: String, inProcessArguments data: Data) -> String? {
        guard data.count >= MemoryLayout<Int32>.size else { return nil }
        let argc = data.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc >= 0, argc < 65536 else { return nil }
        let bytes = Array(data)
        var index = MemoryLayout<Int32>.size
        func skipString() -> Bool {
            while index < bytes.count, bytes[index] != 0 { index += 1 }
            guard index < bytes.count else { return false }
            index += 1
            return true
        }
        guard skipString() else { return nil } // executable path
        while index < bytes.count, bytes[index] == 0 { index += 1 }
        for _ in 0..<argc { guard skipString() else { return nil } }
        while index < bytes.count, bytes[index] != 0 {
            let start = index
            guard skipString() else { return nil }
            let entry = String(decoding: bytes[start..<(index - 1)], as: UTF8.self)
            if entry.hasPrefix(name + "=") {
                let value = String(entry.dropFirst(name.count + 1))
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    /// The processes this one started.
    public static func children(of pid: Int32) -> [Int32] {
        #if canImport(Darwin)
        var children = [pid_t](repeating: 0, count: 64)
        let count = proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size))
        return children.prefix(max(0, Int(count))).filter { $0 > 0 }
        #else
        let tasks = (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/task")) ?? []
        return tasks.flatMap { task -> [Int32] in
            let text = (try? String(contentsOfFile: "/proc/\(pid)/task/\(task)/children", encoding: .utf8)) ?? ""
            return text.split(separator: " ").compactMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        #endif
    }

    /// Where `lsof` lives.
    public static let lsof: String = {
        #if canImport(Darwin)
        return "/usr/sbin/lsof"
        #else
        return ["/usr/bin/lsof", "/usr/sbin/lsof", "/bin/lsof"].first { FileManager.default.isExecutableFile(atPath: $0) }
            ?? "/usr/bin/lsof"
        #endif
    }()

    /// Reads from a file descriptor.
    public static func read(_ fd: Int32, _ buffer: UnsafeMutableRawPointer, _ count: Int) -> Int {
        #if canImport(Darwin)
        return Darwin.read(fd, buffer, count)
        #else
        return Glibc.read(fd, buffer, count)
        #endif
    }

    /// Writing to a pipe whose reader is gone fails instead of stopping Aki (SIGPIPE).
    public static func noSigPipe(_ fd: Int32) {
        #if canImport(Darwin)
        _ = fcntl(fd, F_SETNOSIGPIPE, 1)
        #else
        // Linux has no such flag per descriptor: Aki ignores the signal altogether.
        signal(SIGPIPE, SIG_IGN)
        #endif
    }

    #if !canImport(Darwin)
    /// `/proc/<pid>/stat`'s fields after the name (which may hold spaces): state is [0], parent [1].
    private static func stat(of pid: Int32) -> [String]? {
        guard let text = try? String(contentsOfFile: "/proc/\(pid)/stat", encoding: .utf8),
              let close = text.lastIndex(of: ")") else { return nil }
        return text[text.index(after: close)...].split(separator: " ").map(String.init)
    }

    private static let bootTime: Double? = {
        guard let text = try? String(contentsOfFile: "/proc/stat", encoding: .utf8) else { return nil }
        for line in text.split(separator: "\n") where line.hasPrefix("btime ") {
            return Double(line.dropFirst(6).trimmingCharacters(in: .whitespaces))
        }
        return nil
    }()
    #endif
}

#if !canImport(ObjectiveC)
/// Without Objective-C there's no pool to drain: the body just runs.
@inlinable
public func autoreleasepool<Result>(invoking body: () throws -> Result) rethrows -> Result {
    try body()
}
#endif
