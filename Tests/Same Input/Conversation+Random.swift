import NIOCore
import NIOHPACK
import NIOHTTP2

extension Conversation {
    init(_ random: inout Random) {
        clientSettings = Self.settings(&random, isServer: false)
        serverSettings = Self.settings(&random, isServer: true)
        remembered = random.pick([32, 32, 3])
        validates = random.chance(85)
        steps = []
        var next = (client: 1, server: 2)
        for _ in 0..<random.number(1...16) {
            steps.append(Self.step(&random, &next))
            if random.chance(70) { steps.append(.carry(to: random.chance(50) ? .client : .server)) }
        }
    }

    private static func settings(_ random: inout Random, isServer: Bool) -> [HTTP2Setting] {
        var settings: [HTTP2Setting] = []
        if random.chance(60) { settings.append(.init(parameter: .maxConcurrentStreams, value: random.pick([0, 1, 2, 100]))) }
        if random.chance(30) { settings.append(.init(parameter: .initialWindowSize, value: random.pick([0, 10, 65_535, 0x7FFF_FFFF]))) }
        if random.chance(15) { settings.append(.init(parameter: .enableConnectProtocol, value: random.number(0...1))) }
        if random.chance(10) { settings.append(.init(parameter: .enablePush, value: isServer ? 0 : random.number(0...1))) }
        if random.chance(10) { settings.append(.init(parameter: .headerTableSize, value: random.pick([0, 100, 4_096]))) }
        if random.chance(5) { settings.append(.init(parameter: .maxFrameSize, value: random.pick([16_384, 16_385]))) }
        return settings
    }

    private static func step(_ random: inout Random, _ next: inout (client: Int, server: Int)) -> Step {
        switch random.number(0...99) {
        case 0..<26:
            let stream = next.client
            if random.chance(95) { next.client += random.chance(90) ? 2 : 4 }
            return .write(.client, stream: stream, .headers(.init(headers: request(&random), endStream: random.chance(40))))
        case 26..<46:
            return .write(.server, stream: known(&random), .headers(.init(headers: response(&random), endStream: random.chance(30))))
        case 46..<50:
            let side: Side = random.chance(50) ? .client : .server
            return .write(side, stream: known(&random), .headers(.init(headers: trailers(&random), endStream: random.chance(85))))
        case 50..<67:
            let octets = ByteBuffer(repeating: 7, count: random.pick([0, 3, 3, 5, 8, 20]))
            let side: Side = random.chance(50) ? .client : .server
            return .write(side, stream: known(&random), .data(.init(data: .byteBuffer(octets), endStream: random.chance(40))))
        case 67..<74:
            let pushed = random.chance(85) ? next.server : random.pick([1, 2, 3, 4])
            next.server = max(next.server, pushed + 2 - pushed % 2)
            return .write(.server, stream: known(&random), .pushPromise(.init(pushedStreamID: HTTP2StreamID(pushed), headers: request(&random))))
        case 74..<82:
            return .write(random.chance(50) ? .client : .server, stream: known(&random), .rstStream(random.pick([.cancel, .noError, .internalError])))
        case 82..<86:
            return .write(
                random.chance(50) ? .client : .server,
                stream: random.chance(30) ? 0 : known(&random),
                .windowUpdate(windowSizeIncrement: random.pick([1, 10, 1_000, 0x7FFF_FFFF]))
            )
        case 86..<90:
            let side: Side = random.chance(50) ? .client : .server
            return .write(side, stream: 0, .settings(.settings(settings(&random, isServer: side == .server))))
        case 90..<94:
            let side: Side = random.chance(25) ? .client : .server
            let last: HTTP2StreamID = random.pick(side == .server ? [0, 1, 3, 5, .maxID] : [0, 2, 4, .maxID])
            return .write(side, stream: 0, .goAway(lastStreamID: last, errorCode: .noError, opaqueData: nil))
        default:
            return .insert(to: random.chance(50) ? .client : .server, misplaced(&random))
        }
    }

    private static func known(_ random: inout Random) -> Int { random.pick([1, 1, 1, 1, 3, 3, 3, 5, 5, 7, 2, 2, 4]) }

    private static func request(_ random: inout Random) -> HPACKHeaders {
        let method = random.pick(["GET", "GET", "POST", "POST", "HEAD", "CONNECT"])
        var headers: HPACKHeaders =
            method == "CONNECT" && random.chance(70)
            ? [":method": method, ":authority": "a:1"] : [":method": method, ":path": "/", ":scheme": "http", ":authority": "a"]
        if method == "CONNECT", random.chance(50) { headers.add(name: ":protocol", value: "websocket") }
        if random.chance(25) { headers.add(name: "content-length", value: length(&random)) }
        if random.chance(5) { headers.add(name: random.pick(["te", "connection", ":path", "X", ""]), value: "trailers") }
        if random.chance(3) { headers.add(name: "x", value: random.pick([" a", "a\t", "a\nb", "a b"])) }
        return headers
    }

    private static func response(_ random: inout Random) -> HPACKHeaders {
        let status = random.pick(["200", "200", "200", "200", "404", "100", "103", "101", "204", "304", "20", "abc", "1xx"])
        var headers: HPACKHeaders = random.chance(97) ? [":status": status] : ["x": "1"]
        if random.chance(25) { headers.add(name: "content-length", value: length(&random)) }
        if random.chance(10) { headers.add(name: "content-length", value: length(&random)) }
        if random.chance(4) { headers.add(name: random.pick(["te", "connection", ":status", ":path"]), value: random.pick(["1", "trailers"])) }
        if random.chance(3) { headers.add(name: "x", value: random.pick([" a", "a\t", "a\nb", "a b"])) }
        return headers
    }

    private static func trailers(_ random: inout Random) -> HPACKHeaders {
        guard random.chance(10) else { return ["x-end": "1"] }
        return random.pick([["te": "trailers"], ["x-end": " 1"], ["x-end": "1", ":status": "200"], ["connection": "a"]])
    }

    private static func length(_ random: inout Random) -> String {
        random.pick(["0", "3", "3", "5", "8", "8", "20", "05", "-1", "x", "+3", "3, 3", "", "9223372036854775808"])
    }

    private static func misplaced(_ random: inout Random) -> Frame {
        let stream = UInt32(random.chance(85) ? known(&random) : random.pick([9, 11, 6, 8]))
        return switch random.number(0...9) {
        case 0...2: Frame(kind: 0, flags: random.chance(40) ? 1 : 0, stream: stream, payload: [1, 2, 3])
        case 3...4: Frame(kind: 1, flags: random.chance(40) ? 5 : 4, stream: stream, payload: random.pick([Frame.request, Frame.response]))
        case 5: Frame(kind: 3, stream: stream, payload: Frame.word(8))
        case 6: Frame(kind: 8, stream: random.chance(30) ? 0 : stream, payload: Frame.word(random.pick([1, 0x7FFF_FFFF])))
        case 7: Frame(kind: 4, flags: 1, stream: 0)
        case 8: Frame(kind: 5, flags: 4, stream: stream, payload: Frame.word(random.pick([2, 4, 6, 3])) + Frame.request)
        default: Frame(kind: 4, stream: 0, payload: Frame.setting(random.pick([2, 3, 4, 8]), random.pick([0, 1, 5, 0x7FFF_FFFF, 0x8000_0000])))
        }
    }
}
