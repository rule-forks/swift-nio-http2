import Byte
import IETF_RFC_7541

struct HPACKText: IETF.RFC.`7541`.Text, Sendable {

    let string: String

    let count: Int

    init(_ string: String) {
        self.string = string
        self.count = string.utf8.count
    }

    init(_ literal: borrowing IETF.RFC.`7541`.Literal) throws(IETF.RFC.`7541`.Error) {
        var count = 0
        self.string = try String(
            unsafeUninitializedCapacity: literal.capacity
        ) { (units: UnsafeMutableBufferPointer<UInt8>) throws(IETF.RFC.`7541`.Error) -> Int in
            let octets = UnsafeMutableRawBufferPointer(units).bindMemory(to: Byte.self)
            var output = OutputSpan(buffer: octets, initializedCount: 0)
            try literal.write(into: &output)
            count = output.finalize(for: octets)
            return count
        }
        self.count = count
    }
}

extension HPACKText {

    func octets<Result, Failure: Swift.Error>(
        _ body: (borrowing Span<Byte>) throws(Failure) -> Result
    ) throws(Failure) -> Result {
        try self.string.utf8.span.bytes(body)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.compare(rhs) { Self.areEqual($0, $1) }
    }

    func isEqualIgnoringCase(to other: Self) -> Bool {
        self.compare(other) { mine, theirs in
            Self.areEqual(mine, theirs)
                || zip(mine, theirs).allSatisfy { mine, theirs in
                    mine == theirs || (mine ^ theirs == 0x20 && UInt8(ascii: "a")...UInt8(ascii: "z") ~= mine | 0x20)
                }
        }
    }

    private func compare(_ other: Self, _ body: (UnsafeRawBufferPointer, UnsafeRawBufferPointer) -> Bool) -> Bool {
        guard self.count == other.count else { return false }
        return self.string.utf8.span.withUnsafeBytes { mine in
            other.string.utf8.span.withUnsafeBytes { theirs in body(mine, theirs) }
        }
    }

    private static func areEqual(_ lhs: UnsafeRawBufferPointer, _ rhs: UnsafeRawBufferPointer) -> Bool {
        var position = 0
        while position + 8 <= lhs.count {
            guard
                lhs.loadUnaligned(fromByteOffset: position, as: UInt64.self)
                    == rhs.loadUnaligned(fromByteOffset: position, as: UInt64.self)
            else { return false }
            position += 8
        }
        while position < lhs.count {
            guard lhs[position] == rhs[position] else { return false }
            position += 1
        }
        return true
    }
}
