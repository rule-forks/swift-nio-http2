import IETF_RFC
import IETF_RFC_9113

extension HTTP2ConnectionStateMachine {

    mutating func receiveGoaway(lastStreamID: HTTP2StreamID) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            guard !machine.mustReceivePreamble else { throw .connection(NIOHTTP2Errors.missingPreface()) }
            try Self.check(lastStreamID, initiatedBy: machine.role, until: machine.state.goawayReceived)
            return machine.close(try machine.received(.goaway(last: .init(lastStreamID))), after: lastStreamID, initiatedBy: machine.role)
        }
    }

    mutating func sendGoaway(lastStreamID: HTTP2StreamID) -> StateMachineResultWithEffect {
        self.answer { machine throws(HTTP2Fault) in
            guard !machine.mustSendPreamble else { throw .connection(NIOHTTP2Errors.missingPreface()) }
            try Self.check(lastStreamID, initiatedBy: machine.peerRole, until: machine.state.goawaySent)
            return machine.close(try machine.sent(.goaway(last: .init(lastStreamID))), after: lastStreamID, initiatedBy: machine.peerRole)
        }
    }

    private static func check(
        _ last: HTTP2StreamID,
        initiatedBy role: ConnectionRole,
        until earlier: IETF.RFC.`9113`.Stream.ID?
    ) throws(HTTP2Fault) {
        guard last.mayBeInitiatedBy(role) || last == .rootStream || last == .maxID else {
            throw .connection(NIOHTTP2Errors.invalidStreamIDForPeer())
        }
        guard last <= earlier.map(HTTP2StreamID.init) ?? .maxID else {
            throw .connection(NIOHTTP2Errors.raisedGoawayLastStreamID())
        }
    }

    private mutating func close(
        _ change: IETF.RFC.`9113`.Connection.Change,
        after last: HTTP2StreamID,
        initiatedBy role: ConnectionRole
    ) -> NIOHTTP2ConnectionStateChange? {
        guard case .goaway(let closed) = change, !closed.isEmpty else { return nil }
        self.exchanges.dropDataWithStreamIDGreaterThan(last, initiatedBy: role) { _ in }
        return .bulkStreamClosure(.init(closedStreams: closed.map(HTTP2StreamID.init)))
    }
}
