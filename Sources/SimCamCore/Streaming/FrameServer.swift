import Darwin
import Foundation
import os

/// AF_UNIX stream server speaking the FauxCam binary wire protocol (`Shared/faux_wire.h`).
public final class FrameServer: Sendable {
    private struct State: Sendable {
        var listenFD: Int32 = -1
        var clientFDs: Set<Int32> = []
        var isStopped: Bool = false
    }

    public let socketPath: String
    private let source: any FrameSource
    private let codec: WireCodec
    private let compositor: FrameCompositor
    private let onClientCountChanged: (@Sendable (Int) -> Void)?
    private let state = OSAllocatedUnfairLock(initialState: State())

    public var activeClientCount: Int {
        state.withLock { $0.clientFDs.count }
    }

    public init(
        socketPath: String,
        source: any FrameSource,
        codec: WireCodec = WireCodec(),
        compositor: FrameCompositor = FrameCompositor(),
        onClientCountChanged: (@Sendable (Int) -> Void)? = nil
    ) {
        self.socketPath = socketPath
        self.source = source
        self.codec = codec
        self.compositor = compositor
        self.onClientCountChanged = onClientCountChanged
    }

    deinit {
        stop()
    }

    public func start() throws {
        let alreadyRunning = state.withLock { $0.listenFD >= 0 }
        guard !alreadyRunning else { return }

        let fd = try bindAndListen()
        state.withLock { state in
            state.listenFD = fd
            state.isStopped = false
        }

        Thread.detachNewThread { [weak self] in
            self?.acceptLoop(listenFD: fd)
        }
    }

    public func stop() {
        let (listenFD, clients, hadClients) = state.withLock { state -> (Int32, [Int32], Bool) in
            state.isStopped = true
            let lfd = state.listenFD
            state.listenFD = -1
            let cfds = Array(state.clientFDs)
            let had = !cfds.isEmpty
            state.clientFDs.removeAll()
            return (lfd, cfds, had)
        }

        if listenFD >= 0 {
            Darwin.shutdown(listenFD, SHUT_RDWR)
            Darwin.close(listenFD)
        }
        for clientFD in clients {
            Darwin.shutdown(clientFD, SHUT_RDWR)
            Darwin.close(clientFD)
        }
        Darwin.unlink(socketPath)
        if hadClients {
            onClientCountChanged?(0)
        }
    }

    private func acceptLoop(listenFD: Int32) {
        while true {
            let clientFD = Darwin.accept(listenFD, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }

            let (stopped, newCount) = state.withLock { state -> (Bool, Int) in
                if state.isStopped { return (true, 0) }
                state.clientFDs.insert(clientFD)
                return (false, state.clientFDs.count)
            }
            if stopped {
                Darwin.close(clientFD)
                break
            }

            onClientCountChanged?(newCount)
            SocketIO.suppressSignalPipe(clientFD)
            Thread.detachNewThread { [weak self] in
                self?.serveClient(fd: clientFD)
            }
        }
    }

    private func serveClient(fd: Int32) {
        defer {
            let (removed, remainingCount) = state.withLock { state -> (Bool, Int) in
                let didRemove = state.clientFDs.remove(fd) != nil
                return (didRemove, state.clientFDs.count)
            }
            if removed {
                Darwin.shutdown(fd, SHUT_RDWR)
                Darwin.close(fd)
                onClientCountChanged?(remainingCount)
            }
        }

        var sequence: UInt32 = 0

        while true {
            guard let headerBytes = SocketIO.readFully(fd, count: WireProtocol.headerByteCount),
                  let header = try? codec.parseHeader(headerBytes),
                  let body = SocketIO.readFully(fd, count: Int(header.bodyLength))
            else {
                return
            }

            switch header.type {
            case .hello:
                continue
            case .demand:
                guard let demand = try? codec.decodeDemand(body) else { return }
                sequence &+= 1
                let image = source.latestImage()
                let frame = compositor.render(image: image, for: demand)
                let wireBytes = codec.encodeFrame(frame, sequence: sequence)
                if !SocketIO.writeFully(fd, wireBytes) {
                    return
                }
            case .frame, .bye:
                return
            }
        }
    }

    private func bindAndListen() throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        let requiredLength = socketPath.utf8.count + 1
        guard requiredLength <= capacity else {
            throw SocketError.pathTooLong(length: requiredLength, limit: capacity)
        }

        let directory = (socketPath as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: directory,
            withIntermediateDirectories: true
        )

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw SocketError.socketFailed }

        Darwin.unlink(socketPath)
        _ = withUnsafeMutablePointer(to: &address.sun_path) { raw in
            raw.withMemoryRebound(to: CChar.self, capacity: capacity) { dst in
                socketPath.withCString { strncpy(dst, $0, capacity - 1) }
            }
        }

        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bound == 0 else {
            Darwin.close(fd)
            throw SocketError.bindFailed
        }
        guard Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            Darwin.unlink(socketPath)
            throw SocketError.listenFailed
        }
        return fd
    }
}
