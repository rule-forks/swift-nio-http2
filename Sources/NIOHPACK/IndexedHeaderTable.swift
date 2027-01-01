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
import Index
import NIOCore

public struct IndexedHeaderTable {
    private(set) var table: IETF.RFC.`7541`.Table.Ring<HPACKEntry>

    public var maxDynamicTableLength: Int {
        didSet {
            if self.dynamicTableAllowedLength > self.maxDynamicTableLength {
                self.dynamicTableAllowedLength = self.maxDynamicTableLength
            }
        }
    }

    private var allocator: ByteBufferAllocator

    init(allocator: ByteBufferAllocator, maxDynamicTableSize: Int = HPACKDecoder.maxDynamicTableSize) {
        self.table = .init(capacity: .init(octets: maxDynamicTableSize))
        self.maxDynamicTableLength = maxDynamicTableSize
        self.allocator = allocator
    }

    init(table: IETF.RFC.`7541`.Table.Ring<HPACKEntry>, maxDynamicTableLength: Int) {
        self.table = table
        self.maxDynamicTableLength = maxDynamicTableLength
        self.allocator = ByteBufferAllocator()
    }
}

extension IndexedHeaderTable: Sendable {}

extension IndexedHeaderTable {

    public func header(at index: Int) throws -> (name: String, value: String) {
        guard index != 0 else { return ("", "") }
        guard let entry = self.table[Index(Ordinal(UInt(index)))] else {
            throw NIOHPACKErrors.InvalidHeaderIndex(
                suppliedIndex: index,
                availableIndex: HPACKEntry.fixed.count + self.table.count
            )
        }

        return (name: entry.name.string, value: entry.value.string)
    }

    @available(*, deprecated, renamed: "header(at:)")
    public func headerViews(at index: Int) throws -> (name: ByteBufferView, value: ByteBufferView) {
        let (name, value) = try self.header(at: index)

        var nameBuffer = self.allocator.buffer(capacity: name.utf8.count)
        var valueBuffer = self.allocator.buffer(capacity: value.utf8.count)
        nameBuffer.writeString(name)
        valueBuffer.writeString(value)

        return (nameBuffer.readableBytesView, valueBuffer.readableBytesView)
    }

    public func firstHeaderMatch(for name: String, value: String?) -> (index: Int, matchesValue: Bool)? {
        guard let match = self.table.match(HPACKEntry(name: name, value: value ?? "")) else { return nil }
        if value != nil, let index = match.field { return (Int(bitPattern: index), true) }
        return (Int(bitPattern: match.name), false)
    }

    public mutating func add(headerNamed name: String, value: String) throws {
        self.table.insert(HPACKEntry(name: name, value: value))
    }

    @available(*, deprecated, renamed: "add(headerNamed:value:)")
    public mutating func add<Name: Collection, Value: Collection>(headerNamed name: Name, value: Value) throws
    where Name.Element == UInt8, Value.Element == UInt8 {
        let nameString = String(decoding: name, as: UTF8.self)
        let valueString = String(decoding: value, as: UTF8.self)

        try self.add(headerNamed: nameString, value: valueString)
    }

    var staticTable: [(String, String)] { StaticHeaderTable.values }

    var dynamicTable: DynamicHeaderTable {
        get { DynamicHeaderTable(table: self.table) }
        set { self.table = newValue.table }
    }

    internal func dumpHeaders() -> String {
        let fixed = StaticHeaderTable.values.enumerated().map { "\($0.offset) - \($0.element.0) : \($0.element.1)\n" }
        let added = self.table.fields.enumerated().map {
            "\($0.offset + fixed.count) - \($0.element.name.string) : \($0.element.value.string)\n"
        }
        return "\(fixed.joined())\n\(added.joined())"
    }

    public var dynamicTableLength: Int {
        self.table.size
    }

    public var dynamicTableAllowedLength: Int {
        get { self.table.capacity }
        set { self.table.resize(to: .init(octets: newValue)) }
    }
}
