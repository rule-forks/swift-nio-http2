import Byte
import NIOCore

struct HTTP2FrameOutput {

    var buffer = ByteBuffer()
}

extension HTTP2FrameOutput: RandomAccessCollection, MutableCollection, RangeReplaceableCollection {

    var startIndex: Int { self.buffer.readerIndex }

    var endIndex: Int { self.buffer.writerIndex }

    subscript(position: Int) -> Byte {
        get {
            guard let octet = self.buffer.getInteger(at: position, as: UInt8.self) else {
                preconditionFailure("\(position) is not a position in the output")
            }
            return Byte(bitPattern: octet)
        }
        set { self.buffer.setInteger(newValue.bitPattern, at: position) }
    }

    mutating func append(_ octet: Byte) {
        self.buffer.writeInteger(octet.bitPattern)
    }

    mutating func append(contentsOf octets: some Swift.Sequence<Byte>) {
        self.buffer.writeBytes(octets.lazy.map(\.bitPattern))
    }

    mutating func replaceSubrange(_ range: Range<Int>, with octets: some Swift.Collection<Byte>) {
        let rest = self.buffer.getSlice(at: range.upperBound, length: self.endIndex - range.upperBound)
        self.buffer.moveWriterIndex(to: range.lowerBound)
        self.append(contentsOf: octets)
        if let rest { self.buffer.writeImmutableBuffer(rest) }
    }
}
