extension HTTP2StreamID {

    func mayBeInitiatedBy(_ role: HTTP2ConnectionStateMachine.ConnectionRole) -> Bool {
        switch role {
        case .client: self.isClientInitiated
        case .server: self.isServerInitiated
        }
    }
}
