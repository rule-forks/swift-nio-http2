// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2020-2021 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes.

import NIOCore

private let binarySearchThreshold = 200

struct StreamMap<Element: PerStreamData> {
    private var serverInitiated: CircularBuffer<Element>
    private var clientInitiated: CircularBuffer<Element>

    init() {
        self.serverInitiated = CircularBuffer(initialCapacity: 16)
        self.clientInitiated = CircularBuffer(initialCapacity: 16)
    }
}

extension StreamMap: Sendable where Element: Sendable {}

extension CircularBuffer where Element: PerStreamData {
    fileprivate mutating func mutatingForEach(_ body: (inout Element) throws -> Void) rethrows {
        var index = self.startIndex
        let endIndex = self.endIndex
        while index != endIndex {
            try self.modify(index, body)
            self.formIndex(after: &index)
        }
    }

    fileprivate func findIndexForStreamID(_ streamID: HTTP2StreamID) -> Index? {
        self.count < binarySearchThreshold
            ? self.linearScanForStreamID(streamID) : self.binarySearchForStreamID(streamID)
    }

    private func linearScanForStreamID(_ streamID: HTTP2StreamID) -> Index? {
        var index = self.startIndex

        while index < self.endIndex {
            let currentStreamID = self[index].streamID
            if currentStreamID == streamID {
                return index
            }
            if currentStreamID > streamID {
                return nil
            }
            self.formIndex(after: &index)
        }

        return nil
    }

    @inline(never)
    private func binarySearchForStreamID(_ streamID: HTTP2StreamID) -> Index? {
        var left = self.startIndex
        var right = self.endIndex

        while left != right {
            let pivot = self.index(left, offsetBy: self.distance(from: left, to: right) / 2)
            let currentStreamID = self[pivot].streamID
            if currentStreamID > streamID {
                right = pivot
            } else if currentStreamID == streamID {
                return pivot
            } else {
                left = self.index(after: pivot)
            }
        }

        return nil
    }

    fileprivate func findIndexForFirstStreamIDLargerThan(_ streamID: HTTP2StreamID) -> Index {
        self.count < binarySearchThreshold
            ? self.linearScanForFirstStreamIDLargerThan(streamID) : self.binarySearchForFirstStreamIDLargerThan(streamID)
    }

    private func linearScanForFirstStreamIDLargerThan(_ streamID: HTTP2StreamID) -> Index {
        var index = self.startIndex

        while index < self.endIndex {
            let currentStreamID = self[index].streamID
            if currentStreamID > streamID {
                return index
            }
            self.formIndex(after: &index)
        }

        return self.endIndex
    }

    @inline(never)
    private func binarySearchForFirstStreamIDLargerThan(_ streamID: HTTP2StreamID) -> Index {
        var left = self.startIndex
        var right = self.endIndex

        while left != right {
            let pivot = self.index(left, offsetBy: self.distance(from: left, to: right) / 2)
            let currentStreamID = self[pivot].streamID
            if currentStreamID > streamID {
                right = pivot
            } else if currentStreamID == streamID {
                return self.index(after: pivot)
            } else {
                left = self.index(after: pivot)
            }
        }

        return left
    }
}

protocol PerStreamData {
    var streamID: HTTP2StreamID { get }
}

extension StreamMap {

    func contains(streamID: HTTP2StreamID) -> Bool {
        let buffer = streamID.mayBeInitiatedBy(.client) ? self.clientInitiated : self.serverInitiated
        return buffer.findIndexForStreamID(streamID) != nil
    }

    mutating func modify<ReturnType>(
        streamID: HTTP2StreamID,
        _ body: (inout Element) throws -> ReturnType
    ) rethrows -> ReturnType? {
        guard streamID.mayBeInitiatedBy(.client) else {
            guard let index = self.serverInitiated.findIndexForStreamID(streamID) else { return nil }
            return try self.serverInitiated.modify(index, body)
        }
        guard let index = self.clientInitiated.findIndexForStreamID(streamID) else { return nil }
        return try self.clientInitiated.modify(index, body)
    }

    subscript(streamID: HTTP2StreamID) -> Element? {
        let buffer = streamID.mayBeInitiatedBy(.client) ? self.clientInitiated : self.serverInitiated
        return buffer.findIndexForStreamID(streamID).map { buffer[$0] }
    }

    mutating func update(_ element: Element) {
        self.modify(streamID: element.streamID) { $0 = element }
    }

    func count(initiatedBy role: HTTP2ConnectionStateMachine.ConnectionRole) -> Int {
        switch role {
        case .client:
            return self.clientInitiated.count

        case .server:
            return self.serverInitiated.count
        }
    }

    mutating func insert(_ element: Element) {
        let streamID = element.streamID

        if streamID.mayBeInitiatedBy(.client) {
            assert((self.clientInitiated.last?.streamID ?? 0) < streamID)
            self.clientInitiated.append(element)
        } else {
            assert((self.serverInitiated.last?.streamID ?? 0) < streamID)
            self.serverInitiated.append(element)
        }
    }

    mutating func mutatingForEachValue(_ body: (inout Element) throws -> Void) rethrows {
        try self.clientInitiated.mutatingForEach(body)
        try self.serverInitiated.mutatingForEach(body)
    }

    func forEachValue(_ body: (Element) throws -> Void) rethrows {
        try self.clientInitiated.forEach(body)
        try self.serverInitiated.forEach(body)
    }

    @discardableResult
    mutating func removeValue(forStreamID streamID: HTTP2StreamID) -> Element? {
        if streamID.mayBeInitiatedBy(.client), let index = self.clientInitiated.findIndexForStreamID(streamID) {
            return self.clientInitiated.remove(at: index)
        } else if streamID.mayBeInitiatedBy(.server), let index = self.serverInitiated.findIndexForStreamID(streamID) {
            return self.serverInitiated.remove(at: index)
        } else {
            return nil
        }
    }

    func elements(initiatedBy: HTTP2ConnectionStateMachine.ConnectionRole) -> CircularBuffer<Element>.Iterator {
        switch initiatedBy {
        case .client:
            return self.clientInitiated.makeIterator()

        case .server:
            return self.serverInitiated.makeIterator()
        }
    }

    mutating func dropDataWithStreamIDGreaterThan(
        _ streamID: HTTP2StreamID,
        initiatedBy role: HTTP2ConnectionStateMachine.ConnectionRole,
        _ block: (CircularBuffer<Element>.SubSequence) -> Void
    ) {
        switch role {
        case .client:
            let index = self.clientInitiated.findIndexForFirstStreamIDLargerThan(streamID)
            block(self.clientInitiated[index...])
            self.clientInitiated.removeSubrange(index...)

        case .server:
            let index = self.serverInitiated.findIndexForFirstStreamIDLargerThan(streamID)
            block(self.serverInitiated[index...])
            self.serverInitiated.removeSubrange(index...)
        }
    }
}
