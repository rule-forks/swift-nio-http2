// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2021 Apple Inc. and the SwiftNIO project authors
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
import NIOCore

public struct HTTP2ErrorCode: Sendable {

    fileprivate var _networkCode: UInt32

    public init(networkCode: Int) {
        self._networkCode = UInt32(networkCode)
    }

    internal init(_ networkInteger: UInt32) {
        self._networkCode = networkInteger
    }
}

extension HTTP2ErrorCode: Equatable {}

extension HTTP2ErrorCode: Hashable {}

extension HTTP2ErrorCode: CustomDebugStringConvertible {
    public var debugDescription: String {
        let errorCodeDescription: String
        switch self {
        case .noError:
            errorCodeDescription = "No Error"

        case .protocolError:
            errorCodeDescription = "ProtocolError"

        case .internalError:
            errorCodeDescription = "Internal Error"

        case .flowControlError:
            errorCodeDescription = "Flow Control Error"

        case .settingsTimeout:
            errorCodeDescription = "Settings Timeout"

        case .streamClosed:
            errorCodeDescription = "Stream Closed"

        case .frameSizeError:
            errorCodeDescription = "Frame Size Error"

        case .refusedStream:
            errorCodeDescription = "Refused Stream"

        case .cancel:
            errorCodeDescription = "Cancel"

        case .compressionError:
            errorCodeDescription = "Compression Error"

        case .connectError:
            errorCodeDescription = "Connect Error"

        case .enhanceYourCalm:
            errorCodeDescription = "Enhance Your Calm"

        case .inadequateSecurity:
            errorCodeDescription = "Inadequate Security"

        case .http11Required:
            errorCodeDescription = "HTTP/1.1 Required"

        default:
            errorCodeDescription = "Unknown Error"
        }

        return "HTTP2ErrorCode<0x\(String(self.networkCode, radix: 16)) \(errorCodeDescription)>"
    }
}

extension UInt32 {
    public init(http2ErrorCode code: HTTP2ErrorCode) {
        self = code._networkCode
    }
}

extension Int {
    public init(http2ErrorCode code: HTTP2ErrorCode) {
        self = code.networkCode
    }
}

extension ByteBuffer {
    public mutating func write(http2ErrorCode code: HTTP2ErrorCode) -> Int {
        self.writeInteger(UInt32(http2ErrorCode: code))
    }
}

extension HTTP2ErrorCode {
    public var networkCode: Int {
        get {
            Int(self._networkCode)
        }
        set {
            self._networkCode = UInt32(newValue)
        }
    }

    public static let noError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.none)

    public static let protocolError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.protocol)

    public static let internalError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.internal)

    public static let flowControlError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.flowControl)

    public static let settingsTimeout = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.settingsTimeout)

    public static let streamClosed = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.streamClosed)

    public static let frameSizeError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.frameSize)

    public static let refusedStream = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.refusedStream)

    public static let cancel = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.cancel)

    public static let compressionError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.compression)

    public static let connectError = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.connect)

    public static let enhanceYourCalm = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.enhanceYourCalm)

    public static let inadequateSecurity = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.inadequateSecurity)

    public static let http11Required = HTTP2ErrorCode(IETF.RFC.`9113`.Error.Code.http11Required)
}

extension HTTP2ErrorCode {

    init(_ code: IETF.RFC.`9113`.Error.Code) {
        self.init(code.rawValue)
    }
}
