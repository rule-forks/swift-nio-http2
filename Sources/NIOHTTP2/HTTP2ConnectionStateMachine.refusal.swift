import IETF_RFC
import IETF_RFC_9110
import IETF_RFC_9113
import NIOCore
import NIOHPACK

extension HTTP2ConnectionStateMachine {

    mutating func receiveHeaders(
        streamID: HTTP2StreamID,
        headers: HPACKHeaders,
        isEndStreamSet endStream: Bool
    ) -> StateMachineResultWithEffect {
        guard !self.fullyQuiesced else { return .init(result: Self.refusal(of: streamID).result, effect: nil) }
        return self.answer { machine throws(HTTP2Fault) in
            try machine.checkReceiving()
            return try machine.receive(headers, on: streamID, end: endStream ? .ended : .open)
        }
    }

    private static func refusal(of streamID: HTTP2StreamID) -> HTTP2Fault {
        let error = NIOHTTP2Errors.streamError(streamID: streamID, baseError: NIOHTTP2Errors.createdStreamAfterGoaway())
        return .stream(streamID, error, .refusedStream)
    }

    private mutating func receive(
        _ headers: HPACKHeaders,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        let stream = IETF.RFC.`9113`.Stream.ID(streamID)
        let state = self.state[stream]
        if state == .idle, self.role == .server, streamID.isClientInitiated {
            return try self.receive(request: headers, on: streamID, end: end)
        }
        guard state.receiving(.headers(end)) != nil, var exchange = self.exchanges[streamID], var message = exchange.inbound else {
            return try self.receive(strayHeaders: stream, on: streamID, end: end)
        }
        try self.read(headers, into: &message, end: end, streamID: streamID)
        let change = try self.received(.headers(stream, end: end), on: streamID)
        exchange.inbound = message
        self.exchanges.update(exchange)
        return self.effect(of: change, on: streamID)
    }

    private mutating func receive(
        strayHeaders stream: IETF.RFC.`9113`.Stream.ID,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        if self.role == .client, streamID.isServerInitiated, let last = self.state.goawaySent, streamID > HTTP2StreamID(last) {
            throw HTTP2Fault(result: .ignoreFrame)
        }
        if self.state.goawaySent != nil, self.state[stream] == .idle { throw Self.refusal(of: streamID) }
        let isReused = self.role == .server && streamID.isClientInitiated && self.state[stream] == .closed
        do throws(HTTP2Fault) {
            return self.effect(of: try self.received(.headers(stream, end: end), on: streamID), on: streamID)
        } catch {
            guard isReused, self.state.goawaySent == nil, case .connectionError = error.result else { throw error }
            try self.checkCount(initiatedBy: .client)
            throw .connection(NIOHTTP2Errors.streamIDTooSmall())
        }
    }

    private mutating func receive(
        request headers: HPACKHeaders,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        let stream = IETF.RFC.`9113`.Stream.ID(streamID)
        let isLate = self.state.goawaySent != nil
        if !isLate { try self.checkCount(initiatedBy: .client) }
        do {
            let exchange = try self.opened(headers, end: end, streamID: streamID)
            let change = try self.received(.headers(stream, end: end), on: streamID)
            self.exchanges.insert(exchange)
            guard isLate else { return self.effect(of: change, on: streamID) }
        } catch {
            if isLate, case .streamError = error.result, self.state[stream] != .idle { throw Self.refusal(of: streamID) }
            guard self.state[stream] == .idle else { throw error }
            _ = try self.received(.headers(stream, end: .open), on: streamID)
            let method = self.method(of: headers)
            self.exchanges.insert(self.exchange(request: .init(.request(method)), method: method, streamID: streamID))
            guard isLate else { throw error }
        }
        self.exchanges.modify(streamID: streamID) { $0.isRefused = true }
        throw Self.refusal(of: streamID)
    }

    mutating func receiveData(
        streamID: HTTP2StreamID,
        contentLength: Int,
        flowControlledBytes: Int,
        isEndStreamSet endStream: Bool
    ) -> StateMachineResultWithEffect {
        let isConnected = !self.fullyQuiesced && !self.mustReceivePreamble
        let window = self.receivingWindow(of: .rootStream) ?? 0
        var answer = self.answer { machine throws(HTTP2Fault) in
            try machine.checkReceiving()
            let end: IETF.RFC.`9113`.Stream.End = endStream ? .ended : .open
            return try machine.receive(contentLength, size: flowControlledBytes, on: streamID, end: end)
        }
        if answer.effect == nil, isConnected, flowControlledBytes <= window { answer.effect = self.flow() }
        return answer
    }

    private mutating func receive(
        _ octets: Int,
        size: Int,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        let stream = IETF.RFC.`9113`.Stream.ID(streamID)
        guard self.state[stream].receiving(.data(end)) != nil, var exchange = self.exchanges[streamID], var message = exchange.inbound else {
            let change = try self.received(.data(stream, size: size, end: end), on: streamID)
            return self.effect(of: change, on: streamID)
        }
        do {
            try self.count(octets, in: &message, end: end, streamID: streamID)
        } catch {
            let isMisplaced = message.stage == .head || message.stage == .ended
            do throws(HTTP2Fault) {
                _ = try self.received(.data(stream, size: size, end: .open), on: streamID)
            } catch let fault {
                guard isMisplaced, case .streamError = fault.result else { throw fault }
            }
            throw error
        }
        let change = try self.received(.data(stream, size: size, end: end), on: streamID)
        exchange.inbound = message
        self.exchanges.update(exchange)
        return self.effect(of: change, on: streamID)
    }

    mutating func receivePushPromise(
        originalStreamID: HTTP2StreamID,
        childStreamID: HTTP2StreamID,
        headers: HPACKHeaders
    ) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkReceiving()
            let child = IETF.RFC.`9113`.Stream.ID(childStreamID)
            if machine.role == .client, machine.state.local.push == .enabled {
                guard machine.state.goawaySent == nil else { throw HTTP2Fault(result: .ignoreFrame) }
                try machine.checkCount(initiatedBy: .server)
            }
            let signal = IETF.RFC.`9113`.Connection.Signal.promise(child, on: .init(originalStreamID))
            _ = try machine.received(signal, on: machine.state[child] == .idle && childStreamID.isServerInitiated ? originalStreamID : childStreamID)
            let response = IETF.RFC.`9113`.Message(.response(to: machine.method(of: headers)))
            machine.exchanges.insert(.init(streamID: childStreamID, inbound: response, outbound: nil, isRefused: false))
            guard machine.state[.init(originalStreamID)] != .closed else { throw HTTP2Fault(result: .ignoreFrame) }
            do {
                try machine.validate(request: headers, supportsExtendedConnect: false)
            } catch {
                throw .stream(childStreamID, error)
            }
            return nil
        }
    }

    mutating func receiveRstStream(streamID: HTTP2StreamID, reason: HTTP2ErrorCode) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkReceiving()
            let change = try machine.received(.reset(.init(streamID), .init(reason)), on: streamID)
            return machine.effect(of: change, on: streamID, reason: reason)
        }
    }

    mutating func receiveWindowUpdate(streamID: HTTP2StreamID, windowIncrement: UInt32) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkReceiving()
            let stream = IETF.RFC.`9113`.Stream.ID(streamID)
            guard machine.state[stream] != .halfClosedLocal else { return nil }
            let isOpen = streamID == .rootStream || machine.state[stream].receiving(.window) != nil
            guard let increment = IETF.RFC.`9113`.Frame.Window.Increment(rawValue: isOpen ? windowIncrement : 1) else {
                throw streamID == .rootStream
                    ? .connection(NIOHTTP2Errors.invalidWindowIncrementSize())
                    : .stream(streamID, NIOHTTP2Errors.invalidWindowIncrementSize())
            }
            let current = machine.sendingWindow(of: streamID)
            do throws(HTTP2Fault) {
                _ = try machine.received(.window(stream, increment), on: streamID)
            } catch {
                throw machine.window(error, of: streamID, increment: windowIncrement, current: current)
            }
            return streamID == .rootStream ? machine.flow() : machine.flow(on: machine.windows(of: streamID))
        }
    }

    func receivePriority() -> StateMachineResultWithEffect {
        do {
            try self.checkReceiving()
            return .init(result: .succeed, effect: nil)
        } catch {
            return .init(result: error.result, effect: nil)
        }
    }

    func receivePing(ackFlagSet: Bool) -> (StateMachineResultWithEffect, PostFrameOperation) {
        guard !self.mustReceivePreamble else {
            return (.init(result: HTTP2Fault.connection(NIOHTTP2Errors.missingPreface()).result, effect: nil), .nothing)
        }
        return (.init(result: .succeed, effect: nil), ackFlagSet ? .nothing : .sendAck)
    }

    mutating func receiveAlternativeService(origin: String?, field: ByteBuffer?) -> StateMachineResultWithEffect {
        .init(result: .ignoreFrame, effect: nil)
    }

    mutating func receiveOrigin(origins: [String]) -> StateMachineResultWithEffect {
        .init(result: .ignoreFrame, effect: nil)
    }
}
