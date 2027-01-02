import NIOCore
import NIOHPACK
import NIOHTTP2

extension Case {
    func conversation(_ change: (inout Conversation) -> Void) -> Case {
        var input = self
        change(&input.conversation)
        return input
    }

    func section(_ change: (inout Section) -> Void) -> Case {
        var input = self
        change(&input.section)
        return input
    }
}

extension String {
    var withoutBlankEnds: String {
        var octets = utf8[...]
        while let first = octets.first, first == 0x20 || first == 0x09 { octets.removeFirst() }
        while let last = octets.last, last == 0x20 || last == 0x09 { octets.removeLast() }
        return String(decoding: octets, as: UTF8.self)
    }

    /// A status of three digits in its place, informational where NIO reads it so.
    var asStatus: String {
        let isStatus = utf8.count == 3 && utf8.allSatisfy { (0x30...0x39).contains($0) } && utf8.first != 0x30
        return isStatus || utf8.contains { $0 <= 0x20 || $0 == 0x7F } ? self : "200"
    }
}

extension Conversation {
    static let request: HPACKHeaders = [":method": "POST", ":path": "/", ":scheme": "http", ":authority": "a"]

    /// Gives each request that the client writes the plain fields that are always sent.
    mutating func sendEachRequest() {
        var opened: Set<Int> = []
        for index in steps.indices {
            guard case .write(.client, let stream, .headers(var headers)) = steps[index] else { continue }
            guard stream % 2 == 1, opened.insert(stream).inserted else { continue }
            headers.headers = Self.request
            steps[index] = .write(.client, stream: stream, .headers(headers))
        }
    }

    mutating func emptyData() {
        for index in steps.indices {
            guard case .write(let side, let stream, let payload) = steps[index] else { continue }
            steps[index] = .write(side, stream: stream, payload.emptied)
        }
    }
}

extension Conversation {
    mutating func answerWithFinalStatuses() {
        change { payload in
            guard case .headers(var headers) = payload, let status = headers.headers.first(name: ":status") else { return }
            guard status == "101" || (headers.endStream && status.hasPrefix("1")) else { return }
            headers.headers.remove(name: ":status")
            headers.headers = [":status": "200"]
            payload = .headers(headers)
        }
    }

    /// Leaves out what is on a stream that nothing opened when another was opened after it.
    mutating func leaveOutPassedStreams() {
        let written = Self.opened(steps.map { step in if case .write = step { step.request } else { nil } })
        let requested = Self.opened(steps.map(\.request))
        let promised = Self.opened(steps.map(\.promise))
        steps.removeAll { step in
            guard let stream = step.stream, stream > 0 else { return false }
            if stream % 2 == 0, step.isToServer { return true }
            if case .write(.server, _, .rstStream) = step { return true }
            if case .insert(to: .client, let frame) = step, [3, 8].contains(frame.kind) { return true }
            if case .insert(to: .server, _) = step, step.request != nil { return !written.contains(stream) }
            let opened = stream % 2 == 0 ? promised : step.isToServer ? requested : written
            return stream < opened.max() ?? 0 && !opened.contains(stream)
        }
    }

    private static func opened(_ streams: [Int?]) -> Set<Int> {
        streams.compactMap(\.self).reduce(into: []) { opened, stream in
            if stream > opened.max() ?? 0 { opened.insert(stream) }
        }
    }

    /// Leaves out the HEADERS that reach the server on a stream beside the first that the client writes.
    mutating func sendOneBlockOnAStream() {
        let written = Set(steps.compactMap { step in if case .write = step { step.request } else { nil } })
        var opened: Set<Int> = []
        steps.removeAll { step in
            if case .insert(to: .server, _) = step, let stream = step.request, written.contains(stream) { return true }
            guard let stream = step.request else { return false }
            return !opened.insert(stream).inserted
        }
    }

    /// Leaves out what follows a request that reaches the server once it may have sent a GOAWAY, and what
    /// makes the client reset it.
    mutating func makeLateRequestsAlone() {
        remembered = 32
        var sent: Set<Int> = []
        var arrived: Set<Int> = []
        guard let end = steps.firstIndex(where: \.mayEndServer) else { return }
        for step in steps[..<end] {
            if let stream = step.request { sent.insert(stream) }
            if case .carry(to: .server) = step { arrived = sent }
        }
        steps.removeAll { step in
            guard step.request == nil, let stream = step.stream, stream % 2 == 1 else { return false }
            if case .write(.server, _, _) = step { return false }
            return !arrived.contains(stream)
        }
    }

    /// Gives each response the right to hold content.
    mutating func answerWithContent() {
        change { payload in
            guard case .headers(var headers) = payload, headers.headers.first(name: ":status") == "204" else { return }
            headers.headers.remove(name: ":status")
            headers.headers = HPACKHeaders([(":status", "200")] + headers.headers.map { ($0.name, $0.value) })
            payload = .headers(headers)
        }
    }

    /// Gives a promised stream no informational response.
    mutating func answerPromisesOnce() {
        for index in steps.indices {
            guard case .write(.server, let stream, .headers(var headers)) = steps[index], stream % 2 == 0 else { continue }
            guard headers.headers.first(name: ":status")?.hasPrefix("1") == true else { continue }
            headers.headers = [":status": "200"]
            steps[index] = .write(.server, stream: stream, .headers(headers))
        }
    }

    mutating func changeFields(_ field: (String, String) -> (String, String)) {
        change { payload in
            switch payload {
            case .headers(var headers):
                headers.headers = HPACKHeaders(headers.headers.map { field($0.name, $0.value) })
                payload = .headers(headers)
            case .pushPromise(var promise):
                promise.headers = HPACKHeaders(promise.headers.map { field($0.name, $0.value) })
                payload = .pushPromise(promise)
            default: break
            }
        }
    }

    mutating func leaveOut(_ parameter: HTTP2SettingsParameter, from sides: [Side] = [.client, .server], where isLeftOut: (Int) -> Bool = { _ in true }) {
        func kept(_ settings: [HTTP2Setting]) -> [HTTP2Setting] {
            settings.filter { $0.parameter != parameter || !isLeftOut($0.value) }
        }
        if sides.contains(.client) { clientSettings = kept(clientSettings) }
        if sides.contains(.server) { serverSettings = kept(serverSettings) }
        for index in steps.indices {
            guard case .write(let side, let stream, .settings(.settings(let settings))) = steps[index], sides.contains(side) else { continue }
            steps[index] = .write(side, stream: stream, .settings(.settings(kept(settings))))
        }
    }

    mutating func change(_ change: (inout HTTP2Frame.FramePayload) -> Void) {
        for index in steps.indices {
            guard case .write(let side, let stream, var payload) = steps[index] else { continue }
            change(&payload)
            steps[index] = .write(side, stream: stream, payload)
        }
    }
}

extension Sent {
    mutating func emptyData() {
        for index in frames.indices { frames[index].payload = frames[index].payload.emptied }
    }

    mutating func sendEachRequest() {
        guard !isServer else { return }
        var opened: Set<Int> = []
        for index in frames.indices {
            guard case .headers(var headers) = frames[index].payload, opened.insert(frames[index].stream).inserted else { continue }
            headers.headers = Conversation.request
            frames[index].payload = .headers(headers)
        }
    }
}

extension HTTP2Frame.FramePayload {
    var emptied: Self {
        guard case .data(var data) = self else { return self }
        data.data = .byteBuffer(ByteBuffer())
        return .data(data)
    }
}

extension Conversation.Step {
    var stream: Int? {
        switch self {
        case .write(_, let stream, _): stream
        case .insert(_, let frame): Int(frame.stream)
        case .carry: nil
        }
    }

    var isToServer: Bool {
        switch self {
        case .write(.client, _, _), .insert(to: .server, _): true
        default: false
        }
    }

    /// The stream that a PUSH_PROMISE on a request's stream reserves.
    var promise: Int? {
        switch self {
        case .write(.server, let stream, .pushPromise(let promise)) where stream % 2 == 1: Int(promise.pushedStreamID)
        case .insert(to: .client, let frame) where frame.kind == 5 && frame.stream % 2 == 1: frame.promised.map { Int($0) }
        default: nil
        }
    }

    var mayEndServer: Bool {
        switch self {
        case .write(.server, _, .goAway), .insert(to: .server, _): true
        default: false
        }
    }

    /// The stream of a HEADERS frame that goes from the client to the server.
    var request: Int? {
        switch self {
        case .write(.client, let stream, .headers) where stream % 2 == 1: stream
        case .insert(to: .server, let frame) where frame.kind == 1 && frame.stream % 2 == 1: Int(frame.stream)
        default: nil
        }
    }
}

extension Received {
    /// Leaves out what the peer sends on a stream of its own that it did not open when it opened a later one.
    mutating func leaveOutPassedStreams() {
        var opened: Set<UInt32> = []
        for frame in frames {
            let stream = isServer ? (frame.kind == 1 ? frame.stream & 0x7FFF_FFFF : nil) : (frame.kind == 5 ? frame.promised : nil)
            if let stream, stream > opened.max() ?? 0 { opened.insert(stream) }
        }
        frames.removeAll { frame in
            let stream = frame.stream & 0x7FFF_FFFF
            return stream != 0 && (stream % 2 == 1) == isServer && stream < opened.max() ?? 0 && !opened.contains(stream)
        }
    }

    /// Leaves out each PUSH_PROMISE on the stream that it promises, or on one that has ended.
    mutating func promiseOnOpenStreams() {
        var ended: Set<UInt32> = []
        frames.removeAll { frame in
            let stream = frame.stream & 0x7FFF_FFFF
            if [0, 1].contains(frame.kind), frame.flags & 1 == 1 { ended.insert(stream) }
            return frame.kind == 5 && (frame.promised == stream || ended.contains(stream))
        }
    }

    /// Gives each PUSH_PROMISE a whole request.
    mutating func promiseRequests() {
        var isPromise = false
        frames = frames.compactMap { frame in
            if frame.kind == 9, isPromise { return nil }
            isPromise = frame.kind == 5
            guard isPromise, let stream = frame.promised else { return frame }
            return Frame(kind: 5, flags: 4, stream: frame.stream, payload: Frame.word(stream) + Frame.request)
        }
    }
}

extension Frame {
    var promised: UInt32? {
        let octets = payload.dropFirst(isPadded ? 1 : 0).prefix(4)
        return octets.count == 4 ? octets.reduce(0) { $0 << 8 | UInt32($1) } & 0x7FFF_FFFF : nil
    }
}
