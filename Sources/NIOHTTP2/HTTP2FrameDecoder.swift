import Byte
import IETF_RFC
import IETF_RFC_9113
import NIOCore
import NIOHPACK

struct HTTP2FrameDecoder {

    var headerDecoder: HPACKDecoder

    private let maximumSequentialContinuationFrames: Int

    private var cursor: IETF.RFC.`9113`.Frame.Reader.Cursor

    private var buffer = ByteBuffer()

    private var spare = ByteBuffer()

    private var isJoined = false

    private var block: Block?

    private var skipped = 0

    init(
        allocator: ByteBufferAllocator,
        expectClientMagic: Bool,
        maximumSequentialContinuationFrames: Int
    ) {
        self.headerDecoder = HPACKDecoder(allocator: allocator)
        self.maximumSequentialContinuationFrames = maximumSequentialContinuationFrames
        self.cursor = .init(expecting: expectClientMagic ? .preface : .frame)
    }
}

extension HTTP2FrameDecoder {

    private struct Block {

        let start: IETF.RFC.`9113`.Frame.Part<Range<Int>>

        var fields: ByteBuffer

        var length: Int

        var continuations = 0
    }

    var maxFrameSize: UInt32 {
        get { UInt32(self.cursor.reader.maximum) }
        set { self.cursor.reader = .init(maximum: .init(clamping: newValue)) }
    }

    mutating func append(bytes: ByteBuffer) {
        guard self.buffer.readableBytes > 0 else {
            self.buffer = bytes
            return
        }
        if !self.isJoined {
            self.spare.clear()
            self.spare.writeImmutableBuffer(self.buffer)
            swap(&self.buffer, &self.spare)
            self.spare = ByteBuffer()
            self.isJoined = true
        } else if self.buffer.readerIndex > 1024 && self.buffer.readerIndex > self.buffer.capacity / 2 {
            self.buffer.discardReadBytes()
        }
        self.buffer.writeImmutableBuffer(bytes)
    }

    mutating func nextFrame() throws -> (HTTP2Frame, flowControlledLength: Int)? {
        while true {
            self.skip(0)
            let header = self.octets { self.cursor.header(in: $0) }
            if let header, let error = self.refusal(of: header) {
                self.skip(header)
                throw error
            }
            let step: IETF.RFC.`9113`.Frame.Reader.Cursor.Step?
            do throws(IETF.RFC.`9113`.Frame.Error) {
                step = try self.read()
            } catch {
                guard let header else {
                    self.skip(self.buffer.readableBytes)
                    throw NIOHTTP2Errors.badClientMagic()
                }
                let frame = self.frame(refusedFor: error, header)
                self.skip(header)
                return (try frame.get(), flowControlledLength: 0)
            }
            guard let step else { return nil }
            if let frame = try self.take(step) { return frame }
        }
    }
}

extension HTTP2FrameDecoder {

    private func octets<Result, Failure: Swift.Error>(
        _ body: (Span<Byte>) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try self.buffer.withUnsafeReadableBytes { (octets: UnsafeRawBufferPointer) throws(Failure) -> Result in
            try body(octets.bindMemory(to: Byte.self).span)
        }
    }

    private mutating func read() throws(IETF.RFC.`9113`.Frame.Error) -> IETF.RFC.`9113`.Frame.Reader.Cursor.Step? {
        var cursor = self.cursor
        defer { self.cursor = cursor }
        return try self.octets { octets throws(IETF.RFC.`9113`.Frame.Error) in try cursor.read(octets) }
    }

    private mutating func skip(_ header: IETF.RFC.`9113`.Frame.Header) {
        self.block = nil
        self.skip(IETF.RFC.`9113`.Frame.Header.count + Int(header.length))
    }

    private mutating func skip(_ count: Int) {
        self.skipped += count
        guard self.skipped > 0 || self.buffer.readableBytes == 0 else { return }
        let present = min(self.skipped, self.buffer.readableBytes)
        self.skipped -= present
        self.buffer.moveReaderIndex(forwardBy: present)
        guard self.buffer.readableBytes == 0 else { return }
        if self.isJoined { swap(&self.buffer, &self.spare) }
        self.buffer = ByteBuffer()
        self.isJoined = false
    }

    private func slice(_ range: Range<Int>) -> ByteBuffer {
        self.buffer.getSlice(at: self.buffer.readerIndex + range.lowerBound, length: range.count) ?? ByteBuffer()
    }

    private func settings(_ range: Range<Int>) -> [HTTP2Setting] {
        self.octets { octets in
            var settings: [HTTP2Setting] = []
            settings.reserveCapacity(range.count / IETF.RFC.`9113`.Setting.count)
            for offset in stride(from: range.lowerBound, to: range.upperBound, by: IETF.RFC.`9113`.Setting.count) {
                guard let setting = IETF.RFC.`9113`.Setting(octets.extracting(droppingFirst: offset)) else { break }
                settings.append(HTTP2Setting(setting))
            }
            return settings
        }
    }

    private mutating func take(
        _ step: IETF.RFC.`9113`.Frame.Reader.Cursor.Step
    ) throws -> (HTTP2Frame, flowControlledLength: Int)? {
        switch step.event {
        case nil, .preface:
            self.skip(step.count)
            return nil

        case .data(.data(let stream, let range, let end, let padding), _, let flowControlled, _):
            let octets = self.slice(range)
            self.skip(step.count)
            let data = HTTP2Frame.FramePayload.Data(
                data: .byteBuffer(octets),
                endStream: end == .ended,
                paddingBytes: padding.map { Int($0) }
            )
            return (HTTP2Frame(streamID: .init(stream), payload: .data(data)), flowControlledLength: flowControlled)

        case .data(let part, let header, _, _), .part(let part, let header):
            let octets = self.slice(part.payload)
            self.skip(step.count)
            return try self.frame(part, header, octets).map { ($0, flowControlledLength: 0) }

        case .settings(let range, _):
            let settings = self.settings(range)
            self.skip(step.count)
            return (HTTP2Frame(streamID: .rootStream, payload: .settings(.settings(settings))), flowControlledLength: 0)

        case .frame(let frame, _):
            self.skip(step.count)
            return HTTP2Frame.FramePayload(frame).map {
                (HTTP2Frame(streamID: .init(frame.stream), payload: $0), flowControlledLength: 0)
            }

        case .refused(let error, let header):
            let frame = self.frame(refusedFor: error, header)
            self.skip(step.count)
            return (try frame.get(), flowControlledLength: 0)
        }
    }

    private mutating func frame(
        _ part: IETF.RFC.`9113`.Frame.Part<Range<Int>>,
        _ header: IETF.RFC.`9113`.Frame.Header,
        _ octets: ByteBuffer
    ) throws -> HTTP2Frame? {
        switch part {
        case .data:
            return nil

        case .headers(_, _, _, let completion, _, let padding), .promise(_, _, _, let completion, let padding):
            let unpadded = Int(header.length) - (padding.map { Int($0) + 1 } ?? 0)
            let block = Block(start: part, fields: octets, length: unpadded)
            guard completion == .completed else {
                self.block = block
                return nil
            }
            return try self.frame(block)

        case .continuation(_, _, let completion):
            self.block?.fields.writeImmutableBuffer(octets)
            self.block?.length += octets.readableBytes
            self.block?.continuations += 1
            guard completion == .completed, let block = self.block.take() else { return nil }
            return try self.frame(block)

        case .goaway(let last, let code, _):
            return HTTP2Frame(
                streamID: .rootStream,
                payload: .goAway(
                    lastStreamID: HTTP2StreamID(last),
                    errorCode: HTTP2ErrorCode(code),
                    opaqueData: octets.readableBytes > 0 ? octets : nil
                )
            )

        case .unknown(let kind, _, let stream, _):
            let streamID = HTTP2StreamID(stream)
            return try HTTP2Frame.FramePayload(extension: kind, on: streamID, octets)
                .map { HTTP2Frame(streamID: streamID, payload: $0) }
        }
    }

    private mutating func frame(_ block: Block) throws -> HTTP2Frame? {
        var fields = block.fields
        let headers: HPACKHeaders
        do {
            headers = try self.headerDecoder.decodeHeaders(from: &fields)
        } catch is any NIOHPACKError {
            throw InternalError.codecError(code: .compressionError)
        }
        switch block.start {
        case .headers(let stream, _, let end, _, let priority, let padding):
            let content = HTTP2Frame.FramePayload.Headers(
                headers: headers,
                priorityData: priority.map { HTTP2Frame.StreamPriorityData($0) },
                endStream: end == .ended,
                paddingBytes: padding.map { Int($0) }
            )
            return HTTP2Frame(streamID: HTTP2StreamID(stream), payload: .headers(content))

        case .promise(let stream, let promised, _, _, let padding):
            let content = HTTP2Frame.FramePayload.PushPromise(
                pushedStreamID: HTTP2StreamID(promised),
                headers: headers,
                paddingBytes: padding.map { Int($0) }
            )
            return HTTP2Frame(streamID: HTTP2StreamID(stream), payload: .pushPromise(content))

        case .data, .continuation, .goaway, .unknown:
            return nil
        }
    }
}

extension HTTP2FrameDecoder {

    private func refusal(of header: IETF.RFC.`9113`.Frame.Header) -> (any Swift.Error)? {
        let length = Int(header.length)
        if let block = self.block {
            guard header.kind == .continuation, header.stream == block.start.stream else {
                return InternalError.codecError(code: .protocolError)
            }
            guard block.length + length <= self.headerDecoder.maxHeaderListSize else {
                return NIOHTTP2Errors.excessivelyLargeHeaderBlock()
            }
            guard block.continuations < self.maximumSequentialContinuationFrames else {
                return NIOHTTP2Errors.excessiveContinuationFrames()
            }
            return nil
        }
        guard header.length <= self.cursor.reader.maximum else { return nil }
        switch header.kind {
        case .continuation:
            return InternalError.codecError(code: .protocolError)

        case .headers where length > self.headerDecoder.maxHeaderListSize,
            .promise where length > self.headerDecoder.maxHeaderListSize:
            return NIOHTTP2Errors.excessivelyLargeHeaderBlock()

        case .data where length == 0 && header.flags.contains(.padded),
            .headers where length == 0 && header.flags.contains(.padded),
            .promise where length == 0 && header.flags.contains(.padded):
            return InternalError.codecError(code: .protocolError)

        default:
            return nil
        }
    }

    private func frame(
        refusedFor error: IETF.RFC.`9113`.Frame.Error,
        _ header: IETF.RFC.`9113`.Frame.Header
    ) -> Result<HTTP2Frame, any Swift.Error> {
        switch error.cause {
        case .setting(let setting):
            .success(HTTP2Frame(streamID: .rootStream, payload: .settings(.settings([HTTP2Setting(setting)]))))

        case .increment:
            .success(
                HTTP2Frame(streamID: HTTP2StreamID(header.stream), payload: .windowUpdate(windowSizeIncrement: 0))
            )

        default:
            .failure(InternalError.codecError(code: self.code(of: error, header)))
        }
    }

    private func code(
        of error: IETF.RFC.`9113`.Frame.Error,
        _ header: IETF.RFC.`9113`.Frame.Header
    ) -> HTTP2ErrorCode {
        let length = Int(header.length)
        switch (header.kind, error.cause) {
        case _ where header.length > self.cursor.reader.maximum:
            return HTTP2ErrorCode(error.code)

        case (.headers, .size):
            return .protocolError

        case (.promise, .size), (.promise, .padding):
            return header.flags.contains(.padded) && self.paddingLength >= length ? .protocolError : .frameSizeError

        case (.ping, .identifier) where length < 8:
            return .frameSizeError

        default:
            return HTTP2ErrorCode(error.code)
        }
    }

    private var paddingLength: Int {
        let position = self.buffer.readerIndex + IETF.RFC.`9113`.Frame.Header.count
        return self.buffer.getInteger(at: position, as: UInt8.self).map { Int($0) } ?? 0
    }
}
