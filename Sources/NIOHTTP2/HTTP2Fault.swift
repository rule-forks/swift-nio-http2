struct HTTP2Fault: Swift.Error {

    let result: StateMachineResult
}

extension HTTP2Fault {

    static func connection(_ error: any Swift.Error, _ code: HTTP2ErrorCode = .protocolError) -> Self {
        Self(result: .connectionError(underlyingError: error, type: code))
    }

    static func stream(_ streamID: HTTP2StreamID, _ error: any Swift.Error, _ code: HTTP2ErrorCode = .protocolError) -> Self {
        Self(result: .streamError(streamID: streamID, underlyingError: error, type: code))
    }
}
