import Byte
import IETF_RFC_7541
import NIOCore

struct HPACKOutput: IETF.RFC.`7541`.Output, Sendable {

    var buffer: ByteBuffer
}

extension HPACKOutput {

    mutating func append<Failure: Swift.Error>(
        addingCapacity capacity: Int,
        initializingWith initializer: (inout OutputSpan<Byte>) throws(Failure) -> Void
    ) throws(Failure) {
        try self.buffer.writeWithUnsafeMutableBytes(
            minimumWritableBytes: capacity
        ) { (writable: UnsafeMutableRawBufferPointer) throws(Failure) -> Int in
            let octets = writable.bindMemory(to: Byte.self)
            var output = OutputSpan(buffer: octets, initializedCount: 0)
            try initializer(&output)
            return output.finalize(for: octets)
        }
    }
}
