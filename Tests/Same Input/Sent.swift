import NIOCore
import NIOEmbedded
import NIOHPACK
import NIOHTTP2

struct Sent {
    var isServer: Bool
    var frames: [(stream: Int, payload: HTTP2Frame.FramePayload)]

    init(_ random: inout Random) {
        isServer = random.chance(30)
        frames = []
        for _ in 0..<random.number(0...10) {
            let payload = Self.payload(&random, isServer: isServer)
            let usual =
                switch payload {
                case .ping, .settings, .goAway: 0
                default: 1
                }
            frames.append((random.chance(90) ? usual : random.pick([0, 1, 2, 3, 5]), payload))
        }
    }

    private static func headers(_ random: inout Random, _ isServer: Bool) -> HPACKHeaders {
        var headers: HPACKHeaders =
            isServer ? [":status": "200"] : [":method": "POST", ":path": "/", ":scheme": "http", ":authority": "a"]
        for _ in 0..<random.number(0...4) {
            let field = Field(&random)
            headers.add(name: random.pick(["x", "accept", "date"]), value: random.pick(Field.values), indexing: field.indexing)
        }
        if random.chance(4) { headers.add(name: "x-long", value: String(repeating: "~", count: 30_000)) }
        return headers
    }

    private static func payload(_ random: inout Random, isServer: Bool) -> HTTP2Frame.FramePayload {
        let priority = HTTP2Frame.StreamPriorityData(
            exclusive: random.chance(50),
            dependency: HTTP2StreamID(random.pick([0, 3, 7])),
            weight: UInt8(random.number(0...255))
        )
        let octets = ByteBuffer(bytes: Frame.octets(&random, 0...40))
        switch random.number(0...99) {
        case 0..<30:
            return .data(.init(data: .byteBuffer(octets), endStream: random.chance(15), paddingBytes: random.chance(4) ? 3 : nil))
        case 30..<58:
            return .headers(
                .init(
                    headers: headers(&random, isServer),
                    priorityData: random.chance(25) ? priority : nil,
                    endStream: random.chance(15),
                    paddingBytes: random.chance(4) ? 3 : nil
                )
            )
        case 58..<63: return .priority(priority)
        case 63..<68: return .rstStream(HTTP2ErrorCode(networkCode: random.number(0...20)))
        case 68..<76:
            let settings = (0..<random.number(0...3)).map { _ in
                HTTP2Setting(parameter: .init(extensionSetting: random.number(1...9)), value: random.pick([0, 1, 16_384, 65_535, 0x8000_0000]))
            }
            return .settings(random.chance(20) ? .ack : .settings(settings))
        case 76..<83: return .ping(HTTP2PingData(withInteger: random.next()), ack: random.chance(40))
        case 83..<87:
            return .goAway(
                lastStreamID: random.pick([0, 1, .maxID]),
                errorCode: HTTP2ErrorCode(networkCode: random.number(0...14)),
                opaqueData: random.chance(50) ? octets : nil
            )
        case 87..<94: return .windowUpdate(windowSizeIncrement: random.pick([0, 1, 1_000, 0x7FFF_FFFF]))
        default:
            return .pushPromise(.init(pushedStreamID: random.pick([2, 4, 3]), headers: headers(&random, false)))
        }
    }

    var text: String {
        "\(isServer ? "server" : "client") "
            + frames.map { frame in
                let text = described(HTTP2Frame(streamID: HTTP2StreamID(frame.stream), payload: frame.payload))
                return text.count > 400 ? "\(text.prefix(400))..." : text
            }.joined(separator: ", ")
    }

    func write() throws -> String {
        let observer = Observer()
        let channel = EmbeddedChannel()
        try channel.pipeline.syncOperations.addHandlers([NIOHTTP2Handler(mode: isServer ? .server : .client), observer])
        channel.connect(to: try SocketAddress(ipAddress: "127.0.0.1", port: 1), promise: nil)
        let settings = Frame(kind: 4, stream: 0, payload: []).octets + Frame(kind: 4, flags: 1, stream: 0).octets
        let request = Frame(kind: 1, flags: 4, stream: 1, payload: Frame.request).octets
        try channel.writeInbound(ByteBuffer(bytes: isServer ? Frame.preface + settings + request : settings))
        for frame in frames {
            let promise = channel.eventLoop.makePromise(of: Void.self)
            promise.futureResult.whenComplete { result in
                switch result {
                case .success: observer.given.append("written")
                case .failure(let error): observer.given.append("not written \(type(of: error))")
                }
            }
            observer.given.append("-- write")
            channel.writeAndFlush(
                HTTP2Frame(streamID: HTTP2StreamID(frame.stream), payload: frame.payload),
                promise: promise
            )
            _ = try observer.sent(from: channel)
        }
        _ = try? channel.finish(acceptAlreadyClosed: true)
        return observer.given.joined(separator: "\n")
    }
}
