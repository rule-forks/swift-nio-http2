// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2022 Apple Inc. and the SwiftNIO project authors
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

extension HTTP2Frame.FramePayload {

    init?(extension kind: IETF.RFC.`9113`.Frame.Kind, on streamID: HTTP2StreamID, _ octets: ByteBuffer) throws {
        var bytes = octets
        switch kind {
        case .alternativeService:
            guard let payload = try Self(alternativeServiceOn: streamID, from: &bytes) else { return nil }
            self = payload

        case .origin:
            guard let payload = try Self(originOn: streamID, from: &bytes) else { return nil }
            self = payload

        default:
            return nil
        }
    }

    private init?(alternativeServiceOn streamID: HTTP2StreamID, from bytes: inout ByteBuffer) throws {
        guard let originLen = bytes.readInteger(as: UInt16.self) else {
            throw InternalError.codecError(code: .frameSizeError)
        }

        let origin: String?
        if originLen > 0 {
            guard let originString = bytes.readString(length: Int(originLen)) else {
                throw InternalError.codecError(code: .frameSizeError)
            }

            origin = originString
        } else {
            origin = nil
        }

        let value = bytes.readableBytes > 0 ? bytes : nil

        if streamID == .rootStream && originLen == 0 {
            return nil
        }
        if streamID != .rootStream && originLen != 0 {
            return nil
        }

        self = .alternativeService(origin: origin, field: value)
    }

    private init?(originOn streamID: HTTP2StreamID, from bytes: inout ByteBuffer) throws {
        var origins: [String] = []
        while let originLen = bytes.readInteger(as: UInt16.self) {
            guard let origin = bytes.readString(length: Int(originLen)) else {
                throw InternalError.codecError(code: .frameSizeError)
            }
            origins.append(origin)
        }

        if bytes.readableBytes > 0 {
            throw InternalError.codecError(code: .frameSizeError)
        }

        guard streamID == .rootStream else {
            return nil
        }

        self = .origin(origins)
    }
}

extension ByteBuffer {

    mutating func writeOrigin(_ origin: String) {
        let sizeLoc = self.writerIndex
        self.moveWriterIndex(forwardBy: 2)

        let start = self.writerIndex
        self.writeString(origin)
        self.setInteger(UInt16(self.writerIndex - start), at: sizeLoc)
    }
}
