#if !canImport(Network)
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

/// The same server where there's no Network framework (Linux): plain sockets, bound to
/// 127.0.0.1 only, one thread waiting for connections and each one read on its own.
public final class HTTPServer: @unchecked Sendable {
    public typealias Handler = @Sendable (HTTPRequest) async -> HTTPResponse

    private let requestedPort: UInt16
    private let maxBody: Int
    private let handler: Handler
    private let lock = NSLock()
    private var socket: Int32 = -1

    /// `port` 0 picks a free port (used by the checks).
    public init(port: UInt16, maxBody: Int = 25 * 1024 * 1024, handler: @escaping Handler) {
        requestedPort = port
        self.maxBody = maxBody
        self.handler = handler
    }

    /// Starts listening and returns the port. Throws if the port is taken.
    public func start() async throws -> UInt16 {
        let fd = Self.socketStream()
        guard fd >= 0 else { throw POSIXError.last }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = requestedPort.bigEndian
        address.sin_addr.s_addr = UInt32(0x7F00_0001).bigEndian  // 127.0.0.1
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, listen(fd, 64) == 0 else {
            let error = POSIXError.last
            close(fd)
            throw error
        }
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(fd, $0, &length) }
        }
        lock.withLock { socket = fd }
        let thread = Thread { [weak self] in self?.acceptLoop(fd) }
        thread.name = "aki.http"
        thread.start()
        return UInt16(bigEndian: address.sin_port)
    }

    public func stop() {
        let fd = lock.withLock { () -> Int32 in
            defer { socket = -1 }
            return socket
        }
        guard fd >= 0 else { return }
        shutdown(fd, Int32(SHUT_RDWR))
        close(fd)
    }

    private static func socketStream() -> Int32 {
        #if canImport(Glibc)
        return Glibc.socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        return Musl.socket(AF_INET, SOCK_STREAM, 0)
        #endif
    }

    private func acceptLoop(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                return  // stopped
            }
            // A client that never finishes its request, or stops reading the answer, doesn't
            // hold the connection forever.
            var timeout = timeval(tv_sec: 10, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            DispatchQueue.global().async { [weak self] in
                guard let self else { close(client); return }
                self.serve(client)
            }
        }
    }

    private func serve(_ client: Int32) {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let count = recv(client, &chunk, chunk.count, 0)
            if count < 0 && errno == EINTR { continue }
            if count > 0 { buffer.append(chunk, count: count) }
            switch HTTPRequest.parse(buffer, maxBody: maxBody) {
            case .complete(let request):
                let handler = self.handler
                Task {
                    let response = await handler(request)
                    // Written off Swift's own threads: a slow reader never holds them.
                    DispatchQueue.global().async {
                        Self.write(response.serialized(), to: client)
                        close(client)
                    }
                }
                return
            case .incomplete where count > 0:
                continue
            case .incomplete:
                close(client)
                return
            case .invalid(let status, let reason):
                Self.write(HTTPResponse.error(status, reason).serialized(), to: client)
                close(client)
                return
            }
        }
    }

    private static func write(_ data: Data, to client: Int32) {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            var sent = 0
            while sent < raw.count {
                let n = send(client, base + sent, raw.count - sent, Int32(MSG_NOSIGNAL))
                if n < 0 && errno == EINTR { continue }
                if n <= 0 { return }
                sent += n
            }
        }
    }
}

extension POSIXError {
    static var last: POSIXError { POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}
#endif
