import NIOCore
import NIOEmbedded
import NIOHTTP2

struct Received {
    var isServer: Bool
    var listSize: Int
    var preface: [UInt8]
    var frames: [Frame]
    var cuts: [Int]
    var isCutShort: Bool
    var endsAtAnError = false
    var keepsThePrefaceWhole = false

    init(_ random: inout Random) {
        isServer = random.chance(65)
        listSize = random.chance(50) ? 16_384 : random.pick([1, 12, 200, 100_000])
        preface = isServer ? Frame.preface : []
        if isServer, random.chance(4) { preface = Array("GET /index.html HTTP/1.1\r\n\r\n".utf8) }
        if isServer, random.chance(3) { preface[random.number(0...23)] ^= 1 }
        frames = random.chance(95) ? [Frame(kind: 4, stream: 0, payload: Frame.setting(3, 100))] : []
        if random.chance(90) { frames.append(Frame(kind: 4, flags: 1, stream: 0)) }
        var stream: UInt32 = 1
        if isServer { frames.append(Frame(kind: 1, flags: 4, stream: stream, payload: Frame.request)) }
        stream += 2
        for _ in 0..<random.number(0...9) { frames += Frame.some(&random, isServer: isServer, stream: &stream) }
        let size = random.pick([1, 5, 30, 400, 100_000])
        cuts = (0..<random.number(1...30)).map { _ in random.number(1...size) }
        isCutShort = random.chance(10)
    }

    var text: String {
        "\(isServer ? "server" : "client") list \(listSize) preface \(preface.count) \(preface == Frame.preface) "
            + "frames [\(frames.map(\.text).joined(separator: ", "))] cuts \(cuts) short \(isCutShort)"
    }

    private var chunks: [[UInt8]] {
        var octets = (preface + frames.flatMap(\.octets))[...]
        if isCutShort { octets = octets.dropLast(3) }
        var chunks: [[UInt8]] = []
        var turn = 0
        while !octets.isEmpty {
            var size = cuts[turn % cuts.count]
            if size < 30, octets.count > 2_000 { size *= 100 }
            if turn == 0, keepsThePrefaceWhole { size = max(size, 24) }
            chunks.append(Array(octets.prefix(size)))
            octets = octets.dropFirst(size)
            turn += 1
        }
        return chunks
    }

    func read() throws -> String {
        let observer = Observer()
        let channel = EmbeddedChannel()
        let settings = [
            HTTP2Setting(parameter: .maxConcurrentStreams, value: 100), HTTP2Setting(parameter: .maxHeaderListSize, value: listSize),
        ]
        let handler = NIOHTTP2Handler(mode: isServer ? .server : .client, initialSettings: settings)
        try channel.pipeline.syncOperations.addHandlers([handler, observer])
        channel.connect(to: try SocketAddress(ipAddress: "127.0.0.1", port: 1), promise: nil)
        if !isServer {
            for stream in [1, 3, 5] {
                let headers = HTTP2Frame.FramePayload.Headers(
                    headers: [":method": "GET", ":path": "/", ":scheme": "http", ":authority": "a"]
                )
                channel.writeAndFlush(HTTP2Frame(streamID: HTTP2StreamID(stream), payload: .headers(headers)), promise: nil)
            }
        }
        for chunk in chunks {
            observer.given.append("-- \(chunk.count)")
            try channel.writeInbound(ByteBuffer(bytes: chunk))
            let isOver = try observer.sent(from: channel)
            if endsAtAnError, isOver { break }
        }
        _ = try? channel.finish(acceptAlreadyClosed: true)
        return observer.given.joined(separator: "\n")
    }
}

final class Observer: ChannelInboundHandler {
    typealias InboundIn = HTTP2Frame

    var given: [String] = []

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        given.append(described(unwrapInboundIn(data)))
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        given.append("error \(type(of: error))")
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        given.append("event \(event)")
    }

    /// Notes what the handler sent, and answers whether a GOAWAY was among it.
    func sent(from channel: EmbeddedChannel) throws -> Bool {
        var octets = ByteBuffer()
        while let part = try channel.readOutbound(as: IOData.self) {
            guard case .byteBuffer(var buffer) = part else { continue }
            octets.writeBuffer(&buffer)
        }
        guard octets.readableBytes > 0 else { return false }
        given.append("sent \(hex(octets))")
        var isOver = false
        var frames = octets.readableBytesView[...]
        if frames.starts(with: Frame.preface) { frames = frames.dropFirst(24) }
        while frames.count >= 9 {
            let head = Array(frames.prefix(9))
            if head[3] == 7 { isOver = true }
            frames = frames.dropFirst(9 + Int(head[0]) << 16 + Int(head[1]) << 8 + Int(head[2]))
        }
        return isOver
    }
}

func described(_ frame: HTTP2Frame) -> String {
    let content =
        switch frame.payload {
        case .data(let data):
            "data \(body(data.data)) \(data.endStream) \(String(describing: data.paddingBytes))"
        case .headers(let headers):
            "headers \(headers.headers.map { "\($0.name)=\($0.value)" }) \(headers.endStream) "
                + "\(String(describing: headers.priorityData)) \(String(describing: headers.paddingBytes))"
        case .priority(let priority): "priority \(priority)"
        case .rstStream(let code): "reset \(code.networkCode)"
        case .settings(.ack): "settings ack"
        case .settings(.settings(let settings)): "settings \(settings.map { "\($0.parameter)=\($0.value)" })"
        case .pushPromise(let promise):
            "promise \(promise.pushedStreamID) \(promise.headers.map { "\($0.name)=\($0.value)" }) \(String(describing: promise.paddingBytes))"
        case .ping(let data, let ack): "ping \(data.integer) \(ack)"
        case .goAway(let last, let code, let data): "goaway \(last) \(code.networkCode) \(data.map(hex) ?? "-")"
        case .windowUpdate(let size): "window \(size)"
        case .alternativeService(let origin, let field): "altsvc \(origin ?? "-") \(field.map(hex) ?? "-")"
        case .origin(let origins): "origin \(origins)"
        }
    return "\(frame.streamID) \(content)"
}

private func body(_ data: IOData) -> String {
    switch data {
    case .byteBuffer(let buffer): hex(buffer)
    case .fileRegion(let region): "\(region.readableBytes) octets of a file"
    }
}
