import Cardinal
import IETF_RFC
import IETF_RFC_9110
import IETF_RFC_9113
import NIOCore
import NIOHPACK

struct HTTP2ConnectionStateMachine {

    let role: ConnectionRole

    let headerBlockValidation: ValidationState

    let contentLengthValidation: ValidationState

    var state: IETF.RFC.`9113`.Connection.State

    var exchanges = StreamMap<HTTP2Exchange>()

    var mustSendPreamble = true

    var mustReceivePreamble = true

    private(set) var fullyQuiesced = false

    init(
        role: ConnectionRole,
        headerBlockValidation: ValidationState = .enabled,
        contentLengthValidation: ValidationState = .enabled,
        maxResetStreams: Int = 32
    ) {
        self.role = role
        self.headerBlockValidation = headerBlockValidation
        self.contentLengthValidation = contentLengthValidation
        self.state = .init(role: role == .client ? .client : .server, remembered: UInt16(clamping: maxResetStreams))
    }
}

extension HTTP2ConnectionStateMachine {

    static let defaultMaxConcurrentStreams: UInt32 = 100

    var peerRole: ConnectionRole {
        self.role == .client ? .server : .client
    }

    func streamState(_ streamID: HTTP2StreamID) -> NIOHTTP2StreamState {
        let exchange = self.exchanges[streamID]
        return NIOHTTP2StreamState(
            self.state[.init(streamID)],
            role: self.role,
            hasHeard: exchange?.inbound.map { $0.stage != .head } ?? false,
            hasAnswered: exchange?.outbound.map { $0.stage != .head } ?? false
        )
    }

    func checkCount(initiatedBy role: ConnectionRole) throws(HTTP2Fault) {
        let settings = role == self.role ? self.state.remote : self.state.local
        let maximum = settings.maximumConcurrentStreams ?? Self.defaultMaxConcurrentStreams
        guard self.exchanges.count(initiatedBy: role) < maximum else { throw .connection(NIOHTTP2Errors.maxStreamsViolation()) }
    }

    func checkSending() throws(HTTP2Fault) {
        guard !self.fullyQuiesced else { throw .connection(NIOHTTP2Errors.ioOnClosedConnection()) }
        guard !self.mustSendPreamble else { throw .connection(NIOHTTP2Errors.missingPreface()) }
    }

    func checkReceiving() throws(HTTP2Fault) {
        guard !self.fullyQuiesced else { throw .connection(NIOHTTP2Errors.ioOnClosedConnection()) }
        guard !self.mustReceivePreamble else { throw .connection(NIOHTTP2Errors.missingPreface()) }
    }

    mutating func answer(
        _ body: (inout Self) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange?
    ) -> StateMachineResultWithEffect {
        let result: StateMachineResultWithEffect
        do throws(HTTP2Fault) {
            result = .init(result: .succeed, effect: try body(&self))
        } catch {
            result = .init(result: error.result, effect: nil)
        }
        self.quiesce()
        return result
    }

    private mutating func quiesce() {
        let isQuiescedByServer = (self.role == .client ? self.state.goawayReceived : self.state.goawaySent) != nil
        guard isQuiescedByServer, self.state.isDrained, !self.mustSendPreamble, !self.mustReceivePreamble else { return }
        self.fullyQuiesced = true
    }
}

extension HTTP2ConnectionStateMachine {

    mutating func received(
        _ signal: IETF.RFC.`9113`.Connection.Signal,
        on streamID: HTTP2StreamID = .rootStream
    ) throws(HTTP2Fault) -> IETF.RFC.`9113`.Connection.Change {
        let change: IETF.RFC.`9113`.Connection.Change
        do {
            change = try self.state.receive(signal)
        } catch {
            let fault = self.fault(error, streamID: streamID)
            guard case .data = signal else { throw fault }
            throw self.misplaced(fault)
        }
        guard change != .dropped else { throw HTTP2Fault(result: .ignoreFrame) }
        return change
    }

    mutating func sent(
        _ signal: IETF.RFC.`9113`.Connection.Signal,
        on streamID: HTTP2StreamID = .rootStream
    ) throws(HTTP2Fault) -> IETF.RFC.`9113`.Connection.Change {
        let change: IETF.RFC.`9113`.Connection.Change
        do {
            change = try self.state.send(signal)
        } catch {
            let fault = self.unsent(error, streamID: streamID)
            guard case .data = signal else { throw fault }
            throw self.misplaced(fault)
        }
        guard change != .dropped else { throw .connection(NIOHTTP2Errors.noSuchStream(streamID: streamID), .streamClosed) }
        return change
    }

    mutating func effect(
        of change: IETF.RFC.`9113`.Connection.Change,
        on streamID: HTTP2StreamID,
        reason: HTTP2ErrorCode? = nil
    ) -> NIOHTTP2ConnectionStateChange? {
        switch change {
        case .opened:
            return .streamCreated(
                .init(
                    streamID: streamID,
                    localStreamWindowSize: self.role == .client && streamID.isServerInitiated ? nil : self.sendingWindow(of: streamID),
                    remoteStreamWindowSize: self.role == .server && streamID.isServerInitiated ? nil : self.receivingWindow(of: streamID)
                )
            )

        case .passed:
            self.exchanges.removeValue(forStreamID: streamID)
            return .streamCreatedAndClosed(.init(streamID: streamID))

        case .closed, .data(_, .closed, _, _):
            let isRefused = self.exchanges.removeValue(forStreamID: streamID)?.isRefused ?? false
            return isRefused
                ? nil
                : .streamClosed(
                    .init(
                        streamID: streamID,
                        localConnectionWindowSize: self.sendingWindow(of: .rootStream) ?? 0,
                        remoteConnectionWindowSize: self.receivingWindow(of: .rootStream) ?? 0,
                        reason: reason
                    )
                )

        case .data, .window:
            return self.flow(on: self.windows(of: streamID))

        case .none, .dropped, .reserved, .settings, .goaway:
            return nil
        }
    }

    func flow(
        on stream: NIOHTTP2ConnectionStateChange.FlowControlChange.StreamWindowSizeChange? = nil
    ) -> NIOHTTP2ConnectionStateChange {
        .flowControlChange(
            .init(
                localConnectionWindowSize: self.sendingWindow(of: .rootStream) ?? 0,
                remoteConnectionWindowSize: self.receivingWindow(of: .rootStream) ?? 0,
                localStreamWindowSize: stream
            )
        )
    }

    func windows(of streamID: HTTP2StreamID) -> NIOHTTP2ConnectionStateChange.FlowControlChange.StreamWindowSizeChange {
        let state = self.state[.init(streamID)]
        let maySend = state.sending(.data(.open)) != nil || state == .reservedLocal
        let mayReceive = state.receiving(.data(.open)) != nil || state == .reservedRemote
        return .init(
            streamID: streamID,
            localStreamWindowSize: maySend ? self.sendingWindow(of: streamID) : nil,
            remoteStreamWindowSize: mayReceive ? self.receivingWindow(of: streamID) : nil
        )
    }

    func sendingWindow(of streamID: HTTP2StreamID) -> Int? {
        self.state.sendingWindow(of: .init(streamID)).map { Int($0.available) }
    }

    func receivingWindow(of streamID: HTTP2StreamID) -> Int? {
        self.state.receivingWindow(of: .init(streamID)).map { Int($0.available) }
    }
}

extension HTTP2ConnectionStateMachine {

    func opened(_ headers: HPACKHeaders, end: IETF.RFC.`9113`.Stream.End, streamID: HTTP2StreamID) throws(HTTP2Fault) -> HTTP2Exchange {
        let method = self.method(of: headers)
        var request = IETF.RFC.`9113`.Message(.request(method))
        try self.read(headers, into: &request, end: end, streamID: streamID)
        return self.exchange(request: request, method: method, streamID: streamID)
    }

    func exchange(
        request: IETF.RFC.`9113`.Message,
        method: IETF.RFC.`9110`.Method,
        streamID: HTTP2StreamID
    ) -> HTTP2Exchange {
        let response = IETF.RFC.`9113`.Message(.response(to: method))
        return HTTP2Exchange(
            streamID: streamID,
            inbound: self.role == .client ? response : request,
            outbound: self.role == .client ? request : response,
            isRefused: false
        )
    }

    func method(of headers: HPACKHeaders) -> IETF.RFC.`9110`.Method {
        self.contentLengthValidation == .enabled ? headers.method : .get
    }

    func read(
        _ headers: HPACKHeaders,
        into message: inout IETF.RFC.`9113`.Message,
        end: IETF.RFC.`9113`.Stream.End,
        streamID: HTTP2StreamID
    ) throws(HTTP2Fault) {
        do {
            switch (message.stage, message.kind) {
            case (.head, .request):
                try message.head(length: self.contentLength(of: headers), end: end)
                let settings = self.role == .client ? self.state.remote : self.state.local
                try self.validate(request: headers, supportsExtendedConnect: settings.extendedConnect == .enabled)

            case (.head, .response(let method)):
                let status = headers.status
                let isCounted = self.contentLengthValidation == .enabled
                let hasContent = method != .head && status != .notModified
                try message.head(
                    isCounted || status.isInformational ? status : .ok,
                    length: hasContent ? self.contentLength(of: headers) : nil,
                    end: end
                )
                if self.headerBlockValidation == .enabled { try headers.validateResponseBlock(isSent: self.role == .server) }

            default:
                var ended = message
                try ended.trailers(end: .ended)
                if self.headerBlockValidation == .enabled { try headers.validateTrailersBlock() }
                try message.trailers(end: end)
            }
        } catch let error as IETF.RFC.`9113`.Message.Error {
            throw self.fault(error, in: message, streamID: streamID, code: .protocolError)
        } catch {
            throw .stream(streamID, error)
        }
    }

    private func contentLength(of headers: HPACKHeaders) throws -> IETF.RFC.`9110`.Content.Length? {
        self.contentLengthValidation == .enabled ? try headers.contentLength() : nil
    }

    func validate(request headers: HPACKHeaders, supportsExtendedConnect: Bool) throws {
        guard self.headerBlockValidation == .enabled else { return }
        try headers.validateRequestBlock(supportsExtendedConnect: supportsExtendedConnect)
    }

    func count(
        _ octets: Int,
        in message: inout IETF.RFC.`9113`.Message,
        end: IETF.RFC.`9113`.Stream.End,
        streamID: HTTP2StreamID
    ) throws(HTTP2Fault) {
        do {
            try message.data(.init(UInt(octets)), end: end)
        } catch {
            throw self.fault(error, in: message, streamID: streamID, code: .streamClosed)
        }
    }
}

extension HTTP2ConnectionStateMachine {

    mutating func sendHeaders(
        streamID: HTTP2StreamID,
        headers: HPACKHeaders,
        isEndStreamSet endStream: Bool
    ) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkSending()
            return try machine.send(headers, on: streamID, end: endStream ? .ended : .open)
        }
    }

    private mutating func send(
        _ headers: HPACKHeaders,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        let stream = IETF.RFC.`9113`.Stream.ID(streamID)
        let state = self.state[stream]
        if state == .idle, self.role == .client, streamID.isClientInitiated, self.state.goawayReceived == nil {
            try self.checkCount(initiatedBy: .client)
            let exchange = try self.opened(headers, end: end, streamID: streamID)
            let change = try self.sent(.headers(stream, end: end), on: streamID)
            self.exchanges.insert(exchange)
            return self.effect(of: change, on: streamID)
        }
        if state == .idle, self.role == .server {
            throw .connection(NIOHTTP2Errors.noSuchStream(streamID: streamID))
        }
        if state == .closed, self.role == .client, streamID.isClientInitiated, self.state.goawayReceived == nil {
            try self.checkCount(initiatedBy: .client)
            throw .connection(NIOHTTP2Errors.streamIDTooSmall())
        }
        guard state.sending(.headers(end)) != nil, var exchange = self.exchanges[streamID], var message = exchange.outbound else {
            let change = try self.sent(.headers(stream, end: end), on: streamID)
            return self.effect(of: change, on: streamID)
        }
        try self.read(headers, into: &message, end: end, streamID: streamID)
        let change = try self.sent(.headers(stream, end: end), on: streamID)
        exchange.outbound = message
        self.exchanges.update(exchange)
        return self.effect(of: change, on: streamID)
    }

    mutating func sendData(
        streamID: HTTP2StreamID,
        contentLength: Int,
        flowControlledBytes: Int,
        isEndStreamSet endStream: Bool
    ) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkSending()
            let end: IETF.RFC.`9113`.Stream.End = endStream ? .ended : .open
            return try machine.send(contentLength, size: flowControlledBytes, on: streamID, end: end)
        }
    }

    private mutating func send(
        _ octets: Int,
        size: Int,
        on streamID: HTTP2StreamID,
        end: IETF.RFC.`9113`.Stream.End
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange? {
        let stream = IETF.RFC.`9113`.Stream.ID(streamID)
        guard self.state[stream].sending(.data(end)) != nil, var exchange = self.exchanges[streamID], var message = exchange.outbound else {
            let change = try self.sent(.data(stream, size: size, end: end), on: streamID)
            return self.effect(of: change, on: streamID)
        }
        try self.count(octets, in: &message, end: end, streamID: streamID)
        let change = try self.sent(.data(stream, size: size, end: end), on: streamID)
        exchange.outbound = message
        self.exchanges.update(exchange)
        guard case .data(_, .halfClosedLocal, let window, _) = change, exchange.inbound?.stage != .head else {
            return self.effect(of: change, on: streamID)
        }
        var windows = self.windows(of: streamID)
        windows.localStreamWindowSize = Int(window.available)
        return self.flow(on: windows)
    }

    mutating func sendPushPromise(
        originalStreamID: HTTP2StreamID,
        childStreamID: HTTP2StreamID,
        headers: HPACKHeaders
    ) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkSending()
            guard machine.state.goawayReceived == nil else { throw .connection(NIOHTTP2Errors.createdStreamAfterGoaway()) }
            let child = IETF.RFC.`9113`.Stream.ID(childStreamID)
            let parent = machine.state[.init(originalStreamID)]
            if machine.role == .server, machine.state.remote.push == .enabled, parent == .open || parent == .halfClosedRemote, originalStreamID.isClientInitiated {
                do {
                    try machine.validate(request: headers, supportsExtendedConnect: false)
                } catch {
                    throw .stream(originalStreamID, error)
                }
                try machine.checkCount(initiatedBy: .server)
            }
            let signal = IETF.RFC.`9113`.Connection.Signal.promise(child, on: .init(originalStreamID))
            _ = try machine.sent(signal, on: machine.state[child] == .idle && childStreamID.isServerInitiated ? originalStreamID : childStreamID)
            let response = IETF.RFC.`9113`.Message(.response(to: machine.method(of: headers)))
            machine.exchanges.insert(.init(streamID: childStreamID, inbound: nil, outbound: response, isRefused: false))
            return nil
        }
    }

    mutating func sendRstStream(streamID: HTTP2StreamID, reason: HTTP2ErrorCode) -> StateMachineResultWithEffect {
        guard !self.fullyQuiesced else { return .init(result: .succeed, effect: nil) }
        return self.answer { machine throws(HTTP2Fault) in
            try machine.checkSending()
            let change: IETF.RFC.`9113`.Connection.Change
            do throws(HTTP2Fault) {
                change = try machine.sent(.reset(.init(streamID), .init(reason)), on: streamID)
            } catch {
                return nil
            }
            return machine.effect(of: change, on: streamID, reason: reason)
        }
    }

    mutating func sendWindowUpdate(streamID: HTTP2StreamID, windowIncrement: UInt32) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            try machine.checkSending()
            let stream = IETF.RFC.`9113`.Stream.ID(streamID)
            guard machine.state[stream] != .halfClosedRemote else {
                throw .stream(streamID, NIOHTTP2Errors.badStreamStateTransition(from: machine.streamState(streamID)))
            }
            let isOpen = streamID == .rootStream || machine.state[stream].sending(.window) != nil
            guard let increment = IETF.RFC.`9113`.Frame.Window.Increment(rawValue: isOpen ? windowIncrement : 1) else {
                throw streamID == .rootStream
                    ? .connection(NIOHTTP2Errors.invalidWindowIncrementSize())
                    : .stream(streamID, NIOHTTP2Errors.invalidWindowIncrementSize())
            }
            let current = machine.receivingWindow(of: streamID)
            do throws(HTTP2Fault) {
                _ = try machine.sent(.window(stream, increment), on: streamID)
            } catch {
                throw machine.window(error, of: streamID, increment: windowIncrement, current: current)
            }
            return streamID == .rootStream ? nil : machine.flow(on: machine.windows(of: streamID))
        }
    }

    func sendPriority() -> StateMachineResultWithEffect {
        do throws(HTTP2Fault) {
            try self.checkSending()
            return .init(result: .succeed, effect: nil)
        } catch {
            return .init(result: error.result, effect: nil)
        }
    }

    func sendPing() -> StateMachineResultWithEffect {
        guard !self.mustSendPreamble else {
            return .init(result: HTTP2Fault.connection(NIOHTTP2Errors.missingPreface()).result, effect: nil)
        }
        return .init(result: .succeed, effect: nil)
    }

    mutating func sendAlternativeService(origin: String?, field: ByteBuffer?) -> Never {
        fatalError("Currently ALTSVC frames are unhandled.")
    }

    mutating func sendOrigin(origins: [String]) -> Never {
        fatalError("Currently ORIGIN frames are unhandled.")
    }
}

extension HTTP2ConnectionStateMachine {

    mutating func receiveSettings(
        _ payload: HTTP2Frame.FramePayload.Settings,
        frameEncoder: inout HTTP2FrameEncoder,
        frameDecoder: inout HTTP2FrameDecoder
    ) -> (StateMachineResultWithEffect, PostFrameOperation) {
        do throws(HTTP2Fault) {
            if self.fullyQuiesced {
                if case .settings(let settings) = payload {
                    try self.validate(settings.map(IETF.RFC.`9113`.Setting.init))
                }
                throw .connection(NIOHTTP2Errors.ioOnClosedConnection())
            }
            switch payload {
            case .ack:
                let effect = try self.receiveAcknowledgement(frameDecoder: &frameDecoder)
                return (.init(result: .succeed, effect: .localSettingsChanged(effect)), .nothing)

            case .settings(let settings):
                let effect = try self.receive(settings, frameEncoder: &frameEncoder)
                return (.init(result: .succeed, effect: .remoteSettingsChanged(effect)), .sendAck)
            }
        } catch {
            return (.init(result: error.result, effect: nil), .nothing)
        }
    }

    private mutating func receive(
        _ settings: HTTP2Settings,
        frameEncoder: inout HTTP2FrameEncoder
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange.RemoteSettingsChanged {
        if self.mustReceivePreamble, self.role == .server { _ = try self.received(.preface) }
        let before = self.state.remote.initialWindowSize
        do {
            _ = try self.received(.settings(settings.map(IETF.RFC.`9113`.Setting.init)))
        } catch {
            let new = settings.last { $0.parameter == .initialWindowSize }?._value ?? before
            throw self.window(error, of: .rootStream, increment: new &- before, current: Int(before))
        }
        self.mustReceivePreamble = false
        if !self.mustSendPreamble { _ = try self.sent(.acknowledgement) }
        var effect = NIOHTTP2ConnectionStateChange.RemoteSettingsChanged()
        effect.streamWindowSizeChange = Int(self.state.remote.initialWindowSize) - Int(before)
        for setting in settings {
            switch setting.parameter {
            case .maxConcurrentStreams: effect.newMaxConcurrentStreams = setting._value
            case .maxFrameSize: effect.newMaxFrameSize = setting._value
            case .enableConnectProtocol: effect.enableConnectProtocol = setting._value == 1

            case .headerTableSize:
                do {
                    try frameEncoder.headerEncoder.setDynamicTableSize(setting.value)
                } catch {
                    throw .connection(error)
                }

            default: break
            }
        }
        return effect
    }

    private mutating func receiveAcknowledgement(
        frameDecoder: inout HTTP2FrameDecoder
    ) throws(HTTP2Fault) -> NIOHTTP2ConnectionStateChange.LocalSettingsChanged {
        guard !self.mustSendPreamble, !self.mustReceivePreamble else { throw .connection(NIOHTTP2Errors.receivedBadSettings()) }
        let change = try self.receivedAcknowledgement()
        var effect = NIOHTTP2ConnectionStateChange.LocalSettingsChanged()
        guard case .settings(let settings, let before, let after) = change else { return effect }
        effect.streamWindowSizeChange = Int(after.initialWindowSize) - Int(before.initialWindowSize)
        for setting in settings {
            switch setting.identifier {
            case .headerTableSize: frameDecoder.headerDecoder.maxDynamicTableLength = Int(setting.value)
            case .maximumFrameSize: effect.newMaxFrameSize = setting.value
            case .maximumHeaderListSize: effect.newMaxHeaderListSize = setting.value
            default: break
            }
        }
        return effect
    }

    private mutating func receivedAcknowledgement() throws(HTTP2Fault) -> IETF.RFC.`9113`.Connection.Change {
        let before = self.state.local.initialWindowSize
        let after = self.state.announced.initialWindowSize
        do {
            return try self.received(.acknowledgement)
        } catch {
            guard case .connectionError(_ as NIOHTTP2Errors.FlowControlViolation, _, _) = error.result else { throw error }
            throw .connection(
                NIOHTTP2Errors.invalidFlowControlWindowSize(delta: Int(after) - Int(before), currentWindowSize: Int(before))
            )
        }
    }

    mutating func sendSettings(_ settings: HTTP2Settings) -> StateMachineResultWithEffect {
        do throws(HTTP2Fault) {
            let settings = settings.map(IETF.RFC.`9113`.Setting.init)
            try self.validate(settings)
            if self.role == .server, let push = settings.first(where: { $0.identifier == .enablePush && $0.value != 0 }) {
                throw .connection(NIOHTTP2Errors.invalidSetting(setting: HTTP2Setting(push)))
            }
            guard !self.fullyQuiesced else { throw .connection(NIOHTTP2Errors.ioOnClosedConnection()) }
            try self.checkAnnouncing(settings)
            if self.mustSendPreamble, self.role == .client { _ = try self.sent(.preface) }
            _ = try self.sent(.settings(settings))
            self.mustSendPreamble = false
            return .init(result: .succeed, effect: nil)
        } catch {
            return .init(result: error.result, effect: nil)
        }
    }

    private func validate(_ settings: [IETF.RFC.`9113`.Setting]) throws(HTTP2Fault) {
        do {
            for setting in settings { try setting.validate() }
        } catch {
            throw self.fault(error, streamID: .rootStream)
        }
    }

    private func checkAnnouncing(_ settings: [IETF.RFC.`9113`.Setting]) throws(HTTP2Fault) {
        var announced = self.state.announced
        do {
            try announced.apply(settings)
        } catch {
            throw self.fault(error, streamID: .rootStream)
        }
    }
}
