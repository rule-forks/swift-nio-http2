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

enum StateMachineResult {
    case streamError(streamID: HTTP2StreamID, underlyingError: Error, type: HTTP2ErrorCode)

    case connectionError(
        underlyingError: Error,
        type: HTTP2ErrorCode,
        isMisbehavingPeer: Bool = false
    )

    case ignoreFrame

    case succeed
}
