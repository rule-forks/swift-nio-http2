import NIOCore
import NIOEmbedded
import NIOHPACK
import NIOHTTP2

/// A client and a server that talk, with frames that cross on the way and frames out of place.
struct Conversation {
    enum Side { case client, server }

    enum Step {
        case write(Side, stream: Int, HTTP2Frame.FramePayload)
        case carry(to: Side)
        case insert(to: Side, Frame)
    }

    var clientSettings: [HTTP2Setting]
    var serverSettings: [HTTP2Setting]
    var remembered: Int
    var validates: Bool
    var steps: [Step]
    var endsAtAnError = false
    var settlesSettings = false

    var text: String {
        let steps = steps.map { step in
            switch step {
            case .write(let side, let stream, let payload):
                "\(side) writes \(described(HTTP2Frame(streamID: HTTP2StreamID(stream), payload: payload)))"
            case .carry(let side): "-> \(side)"
            case .insert(let side, let frame): "to \(side) \(frame.text)"
            }
        }
        return "client \(Self.text(clientSettings)) server \(Self.text(serverSettings)) remembered \(remembered) validates \(validates): "
            + steps.joined(separator: "; ")
    }

    private static func text(_ settings: [HTTP2Setting]) -> String {
        "[\(settings.map { "\($0.parameter)=\($0.value)" }.joined(separator: ", "))]"
    }

    func run() throws -> String {
        let client = try Peer(.client, clientSettings, remembered: remembered, validates: validates)
        let server = try Peer(.server, serverSettings, remembered: remembered, validates: validates)
        try client.carry(to: server)
        try server.carry(to: client)
        if settlesSettings { try Self.settle(client, server) }
        for step in steps {
            if endsAtAnError, client.hasFailed || server.hasFailed { return Self.text(client, server) }
            if settlesSettings, case .write(_, _, .settings) = step { try Self.settle(client, server) }
            switch step {
            case .write(.client, let stream, let payload): client.write(stream, payload)
            case .write(.server, let stream, let payload): server.write(stream, payload)
            case .carry(to: .client): try server.carry(to: client)
            case .carry(to: .server): try client.carry(to: server)
            case .insert(to: .client, let frame): try client.take(ByteBuffer(bytes: frame.octets))
            case .insert(to: .server, let frame): try server.take(ByteBuffer(bytes: frame.octets))
            }
            if settlesSettings, case .write(_, _, .settings) = step { try Self.settle(client, server) }
        }
        for _ in 0..<2 {
            if endsAtAnError, client.hasFailed || server.hasFailed { break }
            try client.carry(to: server)
            try server.carry(to: client)
        }
        return Self.text(client, server)
    }

    /// Carries all there is, so that each side has the settings of the other and their acknowledgement.
    private static func settle(_ client: Peer, _ server: Peer) throws {
        for _ in 0..<2 {
            try client.carry(to: server)
            try server.carry(to: client)
        }
    }

    private static func text(_ client: Peer, _ server: Peer) -> String {
        "client\n\(client.close())\nserver\n\(server.close())"
    }
}

extension Conversation {
    final class Peer {
        private let observer = Observer()
        private let channel = EmbeddedChannel()

        private var outgoing = ByteBuffer()

        /// Whether it has sent a GOAWAY for a connection error.
        private(set) var hasFailed = false

        init(_ side: Side, _ settings: [HTTP2Setting], remembered: Int, validates: Bool) throws {
            var connection = NIOHTTP2Handler.ConnectionConfiguration()
            connection.initialSettings = settings
            connection.headerBlockValidation = validates ? .enabled : .disabled
            connection.contentLengthValidation = validates ? .enabled : .disabled
            connection.maximumRecentlyResetStreams = remembered
            let handler = NIOHTTP2Handler(
                mode: side == .client ? .client : .server,
                connectionConfiguration: connection,
                streamConfiguration: .init()
            )
            try channel.pipeline.syncOperations.addHandlers([handler, observer])
            channel.connect(to: try SocketAddress(ipAddress: "127.0.0.1", port: 1), promise: nil)
        }

        func write(_ stream: Int, _ payload: HTTP2Frame.FramePayload) {
            let promise = channel.eventLoop.makePromise(of: Void.self)
            observer.given.append("-- write")
            promise.futureResult.whenComplete { [observer] result in
                switch result {
                case .success: observer.given.append("written")
                case .failure(let error): observer.given.append("not written \(type(of: error))")
                }
            }
            channel.writeAndFlush(HTTP2Frame(streamID: HTTP2StreamID(stream), payload: payload), promise: promise)
        }

        func take(_ octets: ByteBuffer) throws {
            observer.given.append("-- read")
            try channel.writeInbound(octets)
            try gather()
        }

        func carry(to peer: Peer) throws {
            try gather()
            guard outgoing.readableBytes > 0 else { return }
            observer.given.append("sent \(hex(outgoing))")
            let octets = outgoing
            outgoing.clear()
            try peer.take(octets)
        }

        private func gather() throws {
            while let part = try channel.readOutbound(as: IOData.self) {
                guard case .byteBuffer(var buffer) = part else { continue }
                let head = Array(buffer.readableBytesView.prefix(17))
                if head.count == 17, head[3] == 7, head[13...16] != [0, 0, 0, 0] { hasFailed = true }
                outgoing.writeBuffer(&buffer)
            }
        }

        func close() -> String {
            _ = try? channel.finish(acceptAlreadyClosed: true)
            return observer.given.joined(separator: "\n")
        }
    }
}
