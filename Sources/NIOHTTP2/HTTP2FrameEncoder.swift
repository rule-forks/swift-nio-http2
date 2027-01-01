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
import NIOHPACK

struct HTTP2FrameEncoder {

    var headerEncoder: HPACKEncoder

    private var writer = IETF.RFC.`9113`.Frame.Writer()

    private var output = HTTP2FrameOutput()

    init(allocator: ByteBufferAllocator) {
        self.headerEncoder = HPACKEncoder(allocator: allocator)
    }
}

extension HTTP2FrameEncoder {

    var maxFrameSize: UInt32 {
        get { UInt32(self.writer.maximum) }
        set { self.writer = .init(maximum: .init(clamping: newValue)) }
    }

    mutating func encode(frame: HTTP2Frame, to buf: inout ByteBuffer) throws -> IOData? {
        swap(&self.output.buffer, &buf)
        defer { swap(&self.output.buffer, &buf) }
        do {
            return try self.write(frame)
        } catch let error as IETF.RFC.`9113`.Frame.Error {
            throw InternalError.codecError(code: HTTP2ErrorCode(error.code))
        }
    }

    private mutating func write(_ frame: HTTP2Frame) throws -> IOData? {
        let stream = IETF.RFC.`9113`.Stream.ID(frame.streamID)
        switch frame.payload {
        case .data(let content):
            try self.refuse(padding: content.paddingBytes)
            try self.announce(
                .data(
                    stream: stream,
                    payload: content.data.readableBytes,
                    end: content.endStream ? .ended : .open,
                    padding: nil
                )
            )
            return content.data

        case .headers(let content):
            try self.refuse(padding: content.paddingBytes)
            try self.write(
                .headers(
                    stream: stream,
                    fragment: content.headers,
                    end: content.endStream ? .ended : .open,
                    completion: .completed,
                    priority: content.priorityData.map { IETF.RFC.`9113`.Stream.Priority($0) },
                    padding: nil
                )
            )

        case .pushPromise(let content):
            try self.refuse(padding: content.paddingBytes)
            try self.write(
                .promise(
                    stream: stream,
                    promised: IETF.RFC.`9113`.Stream.ID(content.pushedStreamID),
                    fragment: content.headers,
                    completion: .completed,
                    padding: nil
                )
            )

        case .priority(let priority):
            try self.write(.priority(.init(stream: stream, priority: IETF.RFC.`9113`.Stream.Priority(priority))))

        case .rstStream(let code):
            try self.write(.reset(.init(stream: stream, code: IETF.RFC.`9113`.Error.Code(code))))

        case .settings(.settings(let settings)):
            try self.writer.write(settings: HTTP2SettingValues(settings: settings), into: &self.output)

        case .settings(.ack):
            try self.write(.settings(.acknowledgement))

        case .ping(let data, let ack):
            try self.write(
                .ping(.init(opaque: .init(rawValue: data.integer), acknowledgement: ack ? .acknowledged : .requested))
            )

        case .goAway(let lastStreamID, let errorCode, let opaqueData):
            try self.announce(
                .goaway(
                    last: IETF.RFC.`9113`.Stream.ID(lastStreamID),
                    code: IETF.RFC.`9113`.Error.Code(errorCode),
                    debug: opaqueData?.readableBytes ?? 0
                )
            )
            return opaqueData.map { .byteBuffer($0) }

        case .windowUpdate(let size):
            guard let increment = IETF.RFC.`9113`.Frame.Window.Increment(rawValue: UInt32(size) & 0x7FFF_FFFF) else {
                throw InternalError.codecError(code: .protocolError)
            }
            try self.write(.window(.init(stream: stream, increment: increment)))

        case .alternativeService(let origin, let field):
            let count = 2 + (origin?.utf8.count ?? 0) + (field?.readableBytes ?? 0)
            try self.announce(.unknown(kind: .alternativeService, flags: [], stream: stream, payload: count))
            self.output.buffer.writeOrigin(origin ?? "")
            return field.map { .byteBuffer($0) }

        case .origin(let origins):
            let count = origins.reduce(0) { $0 + 2 + $1.utf8.count }
            try self.announce(.unknown(kind: .origin, flags: [], stream: stream, payload: count))
            for origin in origins {
                self.output.buffer.writeOrigin(origin)
            }
        }
        return nil
    }

    private mutating func announce(_ part: IETF.RFC.`9113`.Frame.Part<Int>) throws {
        try self.writer.announce(part, into: &self.output)
    }

    private mutating func write(_ frame: IETF.RFC.`9113`.Frame) throws {
        try self.writer.write(frame, into: &self.output)
    }

    private mutating func write(_ part: IETF.RFC.`9113`.Frame.Part<HPACKHeaders>) throws {
        let mark = try self.writer.open(part, into: &self.output)
        try self.headerEncoder.encode(headers: part.payload, to: &self.output.buffer)
        try self.writer.close(mark, into: &self.output)
    }

    private func refuse(padding: Int?) throws {
        guard padding == nil else {
            throw NIOHTTP2Errors.unsupported(info: "Padding is not supported on sent frames at this time")
        }
    }
}
