import NIOCore
import NIOHPACK
import NIOHTTP2

/// One field section, written by a side that judges it and read by a side that judges it.
struct Section {
    enum Kind: String, CaseIterable { case request, response, trailers, promise }

    var kind: Kind
    var fields: [(name: String, value: String)]
    var isExtended: Bool
    var namesErrors = true

    var isRequest: Bool { kind == .request || kind == .promise }

    init(_ random: inout Random) {
        kind = random.pick([.request, .request, .response, .response, .trailers, .promise])
        isExtended = random.chance(50)
        switch kind {
        case .request, .promise:
            fields = [(":method", "GET"), (":scheme", "https"), (":authority", "a"), (":path", "/"), ("x", "1")]
            if random.chance(30) { fields = [(":method", "CONNECT"), (":authority", "a:1"), ("x", "1")] }
            if random.chance(15) { fields = [(":method", "CONNECT"), (":protocol", "websocket")] + fields.filter { $0.name != ":method" } }
        case .response: fields = [(":status", random.pick(["200", "200", "103", "404"])), ("x", "1")]
        case .trailers: fields = [("x", "1")]
        }
        if isRequest, random.chance(6) {
            let scheme = random.pick(["coap", "https", "HTTP"])
            fields = [(":method", "GET"), (":scheme", scheme), (":path", ""), ("x", "1")]
        }
        for _ in 0..<random.pick([0, 1, 1, 1, 1, 2, 3]) { Self.change(&fields, &random) }
    }

    private static let names = [
        ":method", ":scheme", ":authority", ":path", ":protocol", ":status", ":other", ":Path", ":", ":a b", "x", "X", "xY", "", "x y", "x\u{e9}",
        "te", "te", "te", "TE", "connection", "proxy-connection", "keep-alive", "transfer-encoding", "upgrade", "Upgrade", "host", "cookie",
    ]

    private static let values = [
        "", "", "1", "200", "99", "099", "1xx", "2000", "abc", "+20", "a b", " a", "a ", "\ta", "a\t", " ", "a\tb", "a\0", "a\r\nb", "a\nb", "\u{1}a",
        "a\u{7f}", "caf\u{e9}", "trailers", "trailers", "Trailers", " trailers", "gzip", "CONNECT", "connect", "http", "HTTP", "coap", "a@:b",
    ]

    private static func change(_ fields: inout [(name: String, value: String)], _ random: inout Random) {
        let place = random.number(0...max(fields.count - 1, 0))
        switch random.number(0...99) {
        case 0..<15 where !fields.isEmpty: fields.remove(at: place)
        case 15..<25 where !fields.isEmpty: fields.append(fields[place])
        case 25..<35 where !fields.isEmpty: fields.append(fields.remove(at: place))
        case 35..<65 where !fields.isEmpty: fields[place].value = random.pick(values)
        default: fields.insert((random.pick(names), random.pick(values)), at: random.chance(70) ? fields.count : place)
        }
    }

    var text: String {
        "\(kind) extended \(isExtended) named \(namesErrors) [\(fields.map { "\(String(reflecting: $0.name)): \(String(reflecting: $0.value))" }.joined(separator: ", "))]"
    }

    func judge() throws -> String {
        let given = "written\n\(try exchange(writerJudges: true))\nread\n\(try exchange(writerJudges: false))"
        guard !namesErrors else { return given }
        return given.split(separator: "\n").map { line in
            line.hasPrefix("error ") ? "error" : line.hasPrefix("not written ") ? "not written" : String(line)
        }.joined(separator: "\n")
    }

    private func exchange(writerJudges: Bool) throws -> String {
        let isFromClient = kind == .request
        let client = try Conversation.Peer(.client, [], remembered: 32, validates: isFromClient == writerJudges)
        let settings = [HTTP2Setting(parameter: .enableConnectProtocol, value: isExtended ? 1 : 0)]
        let server = try Conversation.Peer(.server, settings, remembered: 32, validates: isFromClient != writerJudges)
        for _ in 0..<2 {
            try client.carry(to: server)
            try server.carry(to: client)
        }
        let headers = HPACKHeaders(fields.map { ($0.name, $0.value) })
        if !isFromClient {
            client.write(1, .headers(.init(headers: Conversation.request)))
            try client.carry(to: server)
        }
        switch kind {
        case .request: client.write(1, .headers(.init(headers: headers, endStream: true)))
        case .response: server.write(1, .headers(.init(headers: headers)))
        case .trailers:
            server.write(1, .headers(.init(headers: [":status": "200"])))
            server.write(1, .headers(.init(headers: headers, endStream: true)))
        case .promise: server.write(1, .pushPromise(.init(pushedStreamID: 2, headers: headers)))
        }
        for _ in 0..<2 {
            try client.carry(to: server)
            try server.carry(to: client)
        }
        return "client\n\(client.close())\nserver\n\(server.close())"
    }
}

extension Section {
    /// Sends the fields of a promise as a request: the same rules judge them, on a stream that both sides reset.
    mutating func askInPlaceOfPromising() {
        guard kind == .promise else { return }
        kind = .request
        isExtended = false
    }

    mutating func changeValues(where isChanged: (String) -> Bool = { _ in true }, _ change: (String) -> String) {
        for index in fields.indices where isChanged(fields[index].name) { fields[index].value = change(fields[index].value) }
    }
}
