// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2019 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes.

internal enum NIOHTTP2ConnectionStateChange: Hashable {
    case streamCreated(StreamCreated)

    case streamClosed(StreamClosed)

    case streamCreatedAndClosed(StreamCreatedAndClosed)

    case flowControlChange(FlowControlChange)

    case bulkStreamClosure(BulkStreamClosure)

    case remoteSettingsChanged(RemoteSettingsChanged)

    case localSettingsChanged(LocalSettingsChanged)

    internal struct StreamCreated: Hashable {
        internal var streamID: HTTP2StreamID

        internal var localStreamWindowSize: Int?

        internal var remoteStreamWindowSize: Int?
    }

    internal struct StreamClosed: Hashable {
        internal var streamID: HTTP2StreamID

        internal var localConnectionWindowSize: Int

        internal var remoteConnectionWindowSize: Int

        internal var reason: HTTP2ErrorCode?
    }

    internal struct StreamCreatedAndClosed: Hashable {
        internal var streamID: HTTP2StreamID
    }

    internal struct FlowControlChange: Hashable {
        internal var localConnectionWindowSize: Int

        internal var remoteConnectionWindowSize: Int

        internal var localStreamWindowSize: StreamWindowSizeChange?

        internal struct StreamWindowSizeChange: Hashable {
            internal var streamID: HTTP2StreamID

            internal var localStreamWindowSize: Int?

            internal var remoteStreamWindowSize: Int?
        }

        internal init(
            localConnectionWindowSize: Int,
            remoteConnectionWindowSize: Int,
            localStreamWindowSize: StreamWindowSizeChange?
        ) {
            self.localConnectionWindowSize = localConnectionWindowSize
            self.remoteConnectionWindowSize = remoteConnectionWindowSize
            self.localStreamWindowSize = localStreamWindowSize
        }
    }

    internal struct BulkStreamClosure: Hashable {
        internal var closedStreams: [HTTP2StreamID]
    }

    internal struct RemoteSettingsChanged: Hashable {
        internal var streamWindowSizeChange: Int = 0

        internal var newMaxFrameSize: UInt32?

        internal var newMaxConcurrentStreams: UInt32?

        internal var enableConnectProtocol: Bool?
    }

    internal struct LocalSettingsChanged: Hashable {
        internal var streamWindowSizeChange: Int = 0

        internal var newMaxFrameSize: UInt32?

        internal var newMaxHeaderListSize: UInt32?

        internal var enableConnectProtocol: Bool?
    }
}
