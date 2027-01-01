import Byte
import IETF_RFC_7541
import NIOCore

extension ByteBuffer {

    @discardableResult
    mutating func writeHuffmanEncoded(bytes: String.UTF8View) -> Int {
        var encoder = IETF.RFC.`7541`.Encoding<HPACKEntry>(strings: .huffman)
        var block: [Byte] = []
        encoder.encode(HPACKEntry(name: ":path", value: String(bytes), indexing: .nonIndexable), into: &block)
        let string = block.dropFirst()
        let isShort = string.first.map { $0.bitPattern != 0xFF } ?? true
        let coded = isShort ? string.dropFirst() : string.dropFirst().drop { $0.bitPattern & 0x80 != 0 }.dropFirst()
        return self.writeBytes(coded.lazy.map(\.bitPattern))
    }

    func getHuffmanEncodedString(at index: Int, length: Int) throws -> String {
        guard let bytes = self.getBytes(at: index, length: length) else { throw NIOHPACKErrors.InsufficientInput() }
        do throws(IETF.RFC.`7541`.Error) {
            let octets = bytes.map { Byte(bitPattern: $0) }
            return try HPACKText(IETF.RFC.`7541`.Literal(octets.span, isCoded: true)).string
        } catch {
            throw HuffmanDecodeError.InvalidState()
        }
    }
}
