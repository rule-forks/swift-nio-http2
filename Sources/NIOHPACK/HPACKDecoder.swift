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

import Byte
import IETF_RFC_7541
import Index
import NIOCore

public struct HPACKDecoder: Sendable {

    private var decoder: IETF.RFC.`7541`.Decoding<HPACKEntry>

    public init(allocator: ByteBufferAllocator, maxDynamicTableSize: Int = HPACKDecoder.maxDynamicTableSize) {
        self.init(
            allocator: allocator,
            maxDynamicTableSize: maxDynamicTableSize,
            maxHeaderListSize: HPACKDecoder.defaultMaxHeaderListSize
        )
    }

    public init(allocator: ByteBufferAllocator, maxDynamicTableSize: Int, maxHeaderListSize: Int) {
        precondition(maxHeaderListSize > 0, "Max header list size must be positive!")
        self.decoder = .init(limit: .init(octets: maxDynamicTableSize), listLimit: .init(octets: maxHeaderListSize))
        self.decoder.table.reserve(octets: maxDynamicTableSize)
    }
}

extension HPACKDecoder {
    public static var maxDynamicTableSize: Int {
        4096
    }

    public static var defaultMaxHeaderListSize: Int {
        1 << 14
    }

    var headerTable: IndexedHeaderTable {
        get { IndexedHeaderTable(table: self.decoder.table, maxDynamicTableLength: self.decoder.limit) }
        set { self.decoder.table = newValue.table }
    }

    var dynamicTableLength: Int {
        self.decoder.table.size
    }

    public private(set) var allowedDynamicTableLength: Int {
        get { min(self.decoder.table.capacity, self.decoder.limit) }
        set { self.decoder.table.resize(to: .init(octets: newValue)) }
    }

    public var maxHeaderListSize: Int {
        get { self.decoder.listLimit }
        set { self.decoder.resize(listLimit: .init(octets: max(newValue, 0))) }
    }

    public var maxDynamicTableLength: Int {
        get { self.decoder.limit }
        set { self.decoder.resize(limit: .init(octets: newValue)) }
    }

    public mutating func decodeHeaders(from buffer: inout ByteBuffer) throws -> HPACKHeaders {
        defer { self.decoder.restart() }
        let headers = try buffer.withUnsafeReadableBytes { bytes in
            try self.decodeHeaders(from: bytes.bindMemory(to: Byte.self).span)
        }
        buffer.moveReaderIndex(to: buffer.writerIndex)
        return HPACKHeaders(headers: headers)
    }

    private mutating func decodeHeaders(from block: Span<Byte>) throws -> [HPACKHeader] {
        var headers: [HPACKHeader] = []
        headers.reserveCapacity(16)

        var tableSizeUpdates = 0
        var position = 0

        while let step = try self.step(from: block.extracting(droppingFirst: position)) {
            position += Int(clamping: step.count)
            switch step {
            case .sizeUpdate:
                tableSizeUpdates += 1
                guard tableSizeUpdates <= 2 else {
                    throw NIOHPACKErrors.IllegalDynamicTableSizeChange()
                }

            case .field(let entry, _):
                guard entry.name.count > 0 else {
                    throw NIOHPACKErrors.EmptyLiteralHeaderFieldName()
                }
                guard !self.decoder.isOverListLimit else {
                    throw NIOHPACKErrors.MaxHeaderListSizeViolation()
                }
                headers.append(entry.header)
            }
        }

        return headers
    }

    private mutating func step(from block: Span<Byte>) throws -> IETF.RFC.`7541`.Decoding<HPACKEntry>.Step? {
        do throws(IETF.RFC.`7541`.Error) {
            return try self.decoder.decode(from: block)
        } catch {
            switch error {
            case .truncated:
                throw NIOHPACKErrors.InsufficientInput()

            case .string(let length, let left):
                throw NIOHPACKErrors.StringLengthBeyondPayloadSize(length: length, available: left)

            case .integer:
                throw NIOHPACKErrors.UnrepresentableInteger()

            case .index(.zero):
                throw NIOHPACKErrors.ZeroHeaderIndex()

            case .index(let index):
                throw NIOHPACKErrors.InvalidHeaderIndex(
                    suppliedIndex: Int(bitPattern: index),
                    availableIndex: HPACKEntry.fixed.count + self.decoder.table.count
                )

            case .padding, .endOfString:
                throw HuffmanDecodeError.InvalidState()

            case .capacity(let capacity):
                throw NIOHPACKErrors.InvalidDynamicTableSize(
                    requestedSize: capacity,
                    allowedSize: self.decoder.limit
                )

            case .missingSizeUpdate:
                throw NIOHPACKErrors.InvalidDynamicTableSize(
                    requestedSize: self.decoder.table.capacity,
                    allowedSize: self.decoder.limit
                )

            case .lateSizeUpdate:
                throw NIOHPACKErrors.IllegalDynamicTableSizeChange()

            case .listSize:
                throw NIOHPACKErrors.MaxHeaderListSizeViolation()
            }
        }
    }
}
