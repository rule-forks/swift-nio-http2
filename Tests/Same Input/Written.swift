import NIOCore
import NIOHPACK

struct Written {
    var isHuffman: Bool
    var capacity: Int
    var blocks: [(sizes: [Int], fields: [Field])]

    static let sizes = [0, 1, 32, 33, 64, 100, 127, 128, 200, 1_000, 4_095, 4_096, 5_000, 65_536]

    init(_ random: inout Random) {
        isHuffman = random.chance(60)
        capacity = random.chance(50) ? 4_096 : random.pick(Self.sizes)
        blocks = (0..<random.number(1...5)).map { _ in
            let sizes = random.chance(30) ? (0..<random.number(1...4)).map { _ in random.pick(Self.sizes) } : []
            return (sizes, (0..<random.number(0...8)).map { _ in Field(&random) })
        }
    }

    var text: String {
        "huffman \(isHuffman) capacity \(capacity) "
            + blocks.map { "sizes \($0.sizes) [\($0.fields.map(\.text).joined(separator: ", "))]" }.joined(separator: " | ")
    }

    private func encoder() -> HPACKEncoder {
        HPACKEncoder(allocator: ByteBufferAllocator(), useHuffmanEncoding: isHuffman, maxDynamicTableSize: capacity)
    }

    private func state(_ encoder: HPACKEncoder) -> String {
        "\(encoder.dynamicTableSize) \(encoder.allowedDynamicTableSize) \(encoder.maximumDynamicTableSize)"
    }

    private func headers(_ fields: [Field]) -> HPACKHeaders {
        var headers = HPACKHeaders()
        for field in fields {
            headers.add(name: field.name, value: field.value, indexing: field.indexing)
        }
        return headers
    }

    func encode() throws -> String {
        var encoder = encoder()
        return try blocks.map { block in
            for size in block.sizes { try encoder.setDynamicTableSize(size) }
            var buffer = ByteBuffer()
            buffer.writeString("b")
            try encoder.encode(headers: headers(block.fields), to: &buffer)
            return "\(hex(buffer)) \(state(encoder))"
        }.joined(separator: "\n")
    }

    func append() throws -> String {
        var encoder = encoder()
        return try blocks.map { block in
            for size in block.sizes { try encoder.setDynamicTableSize(size) }
            try encoder.beginEncoding(allocator: ByteBufferAllocator())
            for field in block.fields {
                switch field.indexing {
                case .indexable: try encoder.append(header: field.name, value: field.value)
                case .nonIndexable: try encoder.appendNonIndexed(header: field.name, value: field.value)
                case .neverIndexed: try encoder.appendNeverIndexed(header: field.name, value: field.value)
                }
            }
            try encoder.append(headers: headers(block.fields))
            try encoder.append(headers: block.fields.map { ($0.name, $0.value) })
            return "\(hex(try encoder.endEncoding())) \(state(encoder))"
        }.joined(separator: "\n")
    }

    func exchange() throws -> String {
        var encoder = encoder()
        var decoder = HPACKDecoder(
            allocator: ByteBufferAllocator(),
            maxDynamicTableSize: capacity,
            maxHeaderListSize: 100_000
        )
        return try blocks.map { block in
            for size in block.sizes {
                try encoder.setDynamicTableSize(size)
                decoder.maxDynamicTableLength = size
            }
            var buffer = ByteBuffer()
            try encoder.encode(headers: headers(block.fields), to: &buffer)
            return Read.text(try decoder.decodeHeaders(from: &buffer), of: decoder)
        }.joined(separator: "\n")
    }
}

func hex(_ buffer: ByteBuffer) -> String {
    buffer.readableBytesView.map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
}
