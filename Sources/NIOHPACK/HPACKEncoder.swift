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

import IETF_RFC_7541
import NIOCore

public struct HPACKEncoder {
    public static var defaultDynamicTableSize: Int { HPACKDecoder.maxDynamicTableSize }

    public struct HeaderDefinition: Sendable {
        var name: String
        var value: String
        var indexing: HPACKIndexing
    }

    private enum EncoderState {
        case idle
        case encoding
    }

    private var encoder: IETF.RFC.`7541`.Encoding<HPACKEntry>
    private var maximum: Int

    var headerIndexTable: IndexedHeaderTable {
        get { IndexedHeaderTable(table: self.encoder.table, maxDynamicTableLength: self.maximum) }
        set { self.encoder.table = newValue.table }
    }

    private var state: EncoderState
    private var output: HPACKOutput

    public let useHuffmanEncoding: Bool

    public var dynamicTableSize: Int {
        self.encoder.table.size
    }

    public private(set) var allowedDynamicTableSize: Int {
        get { self.encoder.table.capacity }
        set { self.encoder.resize(to: .init(octets: newValue)) }
    }

    public var maximumDynamicTableSize: Int {
        get { self.maximum }

        @available(
            *,
            deprecated,
            message: "Setting the dynamic table length on the HPACK encoder doesn't have the intended effect.",
            renamed: "setDynamicTableSize(_:)"
        )
        set {
            self.maximum = newValue
            if case .idle = self.state { self.respectMaximum() }
        }
    }

    public mutating func setDynamicTableSize(_ size: Int) throws {
        guard size != self.allowedDynamicTableSize else {
            return
        }

        guard case .idle = self.state else {
            throw NIOHPACKErrors.EncoderAlreadyActive()
        }

        self.maximum = size
        self.allowedDynamicTableSize = size
    }

    private mutating func respectMaximum() {
        guard self.allowedDynamicTableSize > self.maximum else { return }
        self.allowedDynamicTableSize = self.maximum
    }

    public init(
        allocator: ByteBufferAllocator,
        useHuffmanEncoding: Bool = true,
        maxDynamicTableSize: Int = HPACKEncoder.defaultDynamicTableSize
    ) {
        self.encoder = .init(
            capacity: .init(octets: maxDynamicTableSize),
            strings: useHuffmanEncoding ? .huffman : .plain
        )
        self.encoder.table.reserve(octets: maxDynamicTableSize)
        self.maximum = maxDynamicTableSize
        self.useHuffmanEncoding = useHuffmanEncoding
        self.state = .idle

        self.output = HPACKOutput(buffer: allocator.buffer(capacity: 128))
    }

    public mutating func beginEncoding(allocator: ByteBufferAllocator) throws {
        if case .encoding = self.state {
            throw NIOHPACKErrors.EncoderAlreadyActive()
        }

        self.output.buffer.clear()
        self.encoder.signal(into: &self.output)
        self.state = .encoding
    }

    public mutating func endEncoding() throws -> ByteBuffer {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }

        self.state = .idle
        self.respectMaximum()
        return self.output.buffer
    }

    public mutating func encode(headers: HPACKHeaders, to buffer: inout ByteBuffer) throws {
        if case .encoding = self.state {
            throw NIOHPACKErrors.EncoderAlreadyActive()
        }

        swap(&self.output.buffer, &buffer)
        defer { swap(&self.output.buffer, &buffer) }

        self.encoder.signal(into: &self.output)
        for header in headers {
            self.append(HPACKEntry(name: header.name, value: header.value, indexing: header.indexable))
        }
    }

    public mutating func append<S: Sequence>(headers: S) throws where S.Element == (name: String, value: String) {
        try self.append(headers: headers.lazy.map { HeaderDefinition(name: $0.0, value: $0.1, indexing: .indexable) })
    }

    public mutating func append<S: Sequence>(headers: S) throws where S.Element == HeaderDefinition {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }

        for header in headers {
            self.append(HPACKEntry(name: header.name, value: header.value, indexing: header.indexing))
        }
    }

    public mutating func append(headers: HPACKHeaders) throws {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }

        for header in headers {
            self.append(HPACKEntry(name: header.name, value: header.value, indexing: header.indexable))
        }
    }

    public mutating func append(header name: String, value: String) throws {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }
        self.append(HPACKEntry(name: name, value: value))
    }

    private mutating func append(_ entry: HPACKEntry) {
        if entry.indexing == .incremental {
            self.encoder.encode(entry, into: &self.output)
        } else {
            self.encoder.encode(literal: entry, into: &self.output)
        }
    }

    public mutating func appendNonIndexed(header: String, value: String) throws {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }
        self.append(HPACKEntry(name: header, value: value, indexing: .nonIndexable))
    }

    public mutating func appendNeverIndexed(header: String, value: String) throws {
        guard case .encoding = self.state else {
            throw NIOHPACKErrors.EncoderNotStarted()
        }
        self.append(HPACKEntry(name: header, value: value, indexing: .neverIndexed))
    }
}

extension HPACKEncoder: Sendable {}
