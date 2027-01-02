// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2018 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes.

import IETF_RFC
import IETF_RFC_9113

public struct NIOHTTP2StreamState: Hashable, CustomStringConvertible, Sendable {

    private var state: State
}

extension NIOHTTP2StreamState {

    init(
        _ state: IETF.RFC.`9113`.Stream.State,
        role: HTTP2ConnectionStateMachine.ConnectionRole,
        hasHeard: Bool,
        hasAnswered: Bool
    ) {
        self =
            switch state {
            case .idle: .idle
            case .reservedLocal: .reservedLocal
            case .reservedRemote: .reservedRemote
            case .open where role == .client: hasHeard ? .fullyOpen : .halfOpenLocalPeerIdle
            case .open: hasAnswered ? .fullyOpen : .halfOpenRemoteLocalIdle
            case .halfClosedLocal: hasHeard ? .halfClosedLocalPeerActive : .halfClosedLocalPeerIdle
            case .halfClosedRemote: hasAnswered ? .halfClosedRemoteLocalActive : .halfClosedRemoteLocalIdle
            case .closed: .closed
            }
    }
}

extension NIOHTTP2StreamState {
    private enum State {
        case idle
        case reservedRemote
        case reservedLocal
        case halfOpenLocalPeerIdle
        case halfOpenRemoteLocalIdle
        case fullyOpen
        case halfClosedLocalPeerIdle
        case halfClosedLocalPeerActive
        case halfClosedRemoteLocalIdle
        case halfClosedRemoteLocalActive
        case closed
    }

    public var description: String {
        "\(state)"
    }

    public static let idle = NIOHTTP2StreamState(state: .idle)
    public static let reservedRemote = NIOHTTP2StreamState(state: .reservedRemote)
    public static let reservedLocal = NIOHTTP2StreamState(state: .reservedLocal)
    public static let halfOpenLocalPeerIdle = NIOHTTP2StreamState(state: .halfOpenLocalPeerIdle)
    public static let halfOpenRemoteLocalIdle = NIOHTTP2StreamState(state: .halfOpenRemoteLocalIdle)
    public static let fullyOpen = NIOHTTP2StreamState(state: .fullyOpen)
    public static let halfClosedLocalPeerIdle = NIOHTTP2StreamState(state: .halfClosedLocalPeerIdle)
    public static let halfClosedLocalPeerActive = NIOHTTP2StreamState(state: .halfClosedLocalPeerActive)
    public static let halfClosedRemoteLocalIdle = NIOHTTP2StreamState(state: .halfClosedRemoteLocalIdle)
    public static let halfClosedRemoteLocalActive = NIOHTTP2StreamState(state: .halfClosedRemoteLocalActive)
    public static let closed = NIOHTTP2StreamState(state: .closed)
}
