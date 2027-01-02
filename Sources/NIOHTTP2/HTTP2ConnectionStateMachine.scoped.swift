import IETF_RFC
import IETF_RFC_9110
import IETF_RFC_9113

extension HTTP2ConnectionStateMachine {

    func fault(
        _ error: IETF.RFC.`9113`.Message.Error,
        in message: IETF.RFC.`9113`.Message,
        streamID: HTTP2StreamID,
        code: HTTP2ErrorCode
    ) -> HTTP2Fault {
        switch error {
        case .length, .content:
            .stream(streamID, NIOHTTP2Errors.contentLengthViolated())

        case .informational(let status):
            .stream(streamID, NIOHTTP2Errors.invalidStatusValue(status.description))

        case .trailers where message.stage == .content:
            .stream(streamID, NIOHTTP2Errors.trailersWithoutEndStream(streamID: streamID))

        case .trailers, .status, .early, .late:
            .stream(streamID, NIOHTTP2Errors.badStreamStateTransition(from: self.streamState(streamID)), code)
        }
    }

    func fault(_ fault: IETF.RFC.`9113`.Frame.Error, streamID: HTTP2StreamID) -> HTTP2Fault {
        let code = HTTP2ErrorCode(fault.code)
        switch fault.cause {
        case .state(.idle), .state(.closed), .identifier:
            return .connection(NIOHTTP2Errors.noSuchStream(streamID: streamID), code)

        case .state:
            return .stream(streamID, NIOHTTP2Errors.badStreamStateTransition(from: self.streamState(streamID)))

        case .promised:
            let last = self.role == .server ? self.state.lastLocal : self.state.lastRemote
            return .connection(
                streamID > HTTP2StreamID(last) ? NIOHTTP2Errors.invalidStreamIDForPeer() : NIOHTTP2Errors.streamIDTooSmall()
            )

        case .window:
            return Self.scoped(fault, NIOHTTP2Errors.flowControlViolation())

        case .concurrency:
            return Self.scoped(fault, NIOHTTP2Errors.maxStreamsViolation())

        case .push, .role:
            return .connection(NIOHTTP2Errors.pushInViolationOfSetting())

        case .setting(let setting):
            return .connection(NIOHTTP2Errors.invalidSetting(setting: HTTP2Setting(setting)), code)

        case .acknowledgement:
            return .connection(NIOHTTP2Errors.receivedBadSettings())

        default:
            return .connection(NIOHTTP2Errors.missingPreface())
        }
    }

    private static func scoped(_ fault: IETF.RFC.`9113`.Frame.Error, _ error: any Swift.Error) -> HTTP2Fault {
        switch fault.scope {
        case .connection: .connection(error, HTTP2ErrorCode(fault.code))
        case .stream(let stream): .stream(HTTP2StreamID(stream), error, HTTP2ErrorCode(fault.code))
        }
    }
}

extension HTTP2ConnectionStateMachine {

    func unsent(_ fault: IETF.RFC.`9113`.Frame.Error, streamID: HTTP2StreamID) -> HTTP2Fault {
        switch fault.cause {
        case .concurrency: .connection(NIOHTTP2Errors.maxStreamsViolation())
        case .goaway: .connection(NIOHTTP2Errors.createdStreamAfterGoaway())
        default: self.fault(fault, streamID: streamID)
        }
    }

    func misplaced(_ fault: HTTP2Fault) -> HTTP2Fault {
        guard case .streamError(let streamID, let error as NIOHTTP2Errors.BadStreamStateTransition, _) = fault.result else { return fault }
        return .stream(streamID, error, .streamClosed)
    }

    func window(_ fault: HTTP2Fault, of streamID: HTTP2StreamID, increment: UInt32, current: Int?) -> HTTP2Fault {
        let error = NIOHTTP2Errors.invalidFlowControlWindowSize(delta: Int(increment), currentWindowSize: current ?? 0)
        switch fault.result {
        case .connectionError(_ as NIOHTTP2Errors.FlowControlViolation, let code, _): return .connection(error, code)
        case .streamError(_, _ as NIOHTTP2Errors.FlowControlViolation, let code): return .stream(streamID, error, code)
        default: return fault
        }
    }
}
