import NIOCore
import NIOHPACK

struct Read {
    enum Piece {
        case size(Int)
        case index(Int)
        case literal(prefix: UInt8, bits: Int, index: Int, name: Text, value: Text)
        case raw([UInt8])
    }

    enum Text {
        case plain([UInt8])
        case huffman([UInt8])
    }

    var capacity: Int
    var listSize: Int
    var blocks: [(limit: Int?, pieces: [Piece], cut: Int?)]

    init(_ random: inout Random) {
        capacity = random.chance(60) ? 4_096 : random.pick(Written.sizes)
        listSize = random.chance(80) ? 16_384 : random.number(1...400)
        blocks = (0..<random.number(1...4)).map { _ in
            let limit = random.chance(15) ? random.pick(Written.sizes) : nil
            var pieces: [Piece] = []
            if let limit, random.chance(80) { pieces.append(.size(random.chance(90) ? limit : random.pick(Written.sizes))) }
            while random.chance(10) { pieces.append(.size(random.pick(Written.sizes))) }
            for _ in 0..<random.number(0...8) { pieces.append(Self.piece(&random)) }
            if random.chance(3) { pieces.append(.size(random.pick(Written.sizes))) }
            return (limit, pieces, random.chance(5) ? random.number(1...12) : nil)
        }
        guard random.chance(3) else { return }
        // Octets that are no UTF-8, in a table whose room decides whether the entry is still there.
        let octets = [UInt8](repeating: 0xFF, count: random.number(1...40))
        capacity = random.pick([64, 100, 128])
        blocks = [
            (nil, [.literal(prefix: 0x40, bits: 6, index: 0, name: .plain([0x78]), value: .plain(octets)), .index(62)], nil)
        ]
    }

    private static func piece(_ random: inout Random) -> Piece {
        if random.chance(2) {
            return .raw((0..<random.number(1...12)).map { _ in UInt8(random.number(0...255)) })
        }
        if random.chance(1) {
            return .raw([0x1F] + Array(repeating: 0x80, count: random.number(1...7)) + [0x00, 0x01, 0x61])
        }
        if random.chance(1) {
            let prefix = random.pick([0xFF, 0x7F, 0x3F, 0x1F, 0x0F] as [UInt8])
            let rest = (0..<random.number(1...11)).map { _ in random.pick([0x80, 0xFF, 0x81] as [UInt8]) }
            return .raw([prefix] + rest + [UInt8(random.number(0...127))])
        }
        if random.chance(45) {
            return .index(random.chance(60) ? random.number(1...61) : random.chance(95) ? random.number(62...66) : random.pick([0, 70, 500]))
        }
        let (prefix, bits) = random.pick([(0x40, 6), (0x40, 6), (0x40, 6), (0x00, 4), (0x10, 4)] as [(UInt8, Int)])
        let index = random.chance(50) ? 0 : random.chance(95) ? random.number(1...63) : random.number(64...90)
        return .literal(prefix: prefix, bits: bits, index: index, name: text(&random, isName: true), value: text(&random, isName: false))
    }

    private static func text(_ random: inout Random, isName: Bool) -> Text {
        let field = Field(&random)
        var octets = Array((isName ? field.name : field.value).utf8)
        if random.chance(3) { octets.append(random.pick([0xE9, 0xFF, 0xC3, 0x80] as [UInt8])) }
        guard random.chance(50) else { return .plain(octets) }
        guard random.chance(96) else { return .huffman((0..<random.number(0...8)).map { _ in UInt8(random.number(0...255)) }) }
        return .huffman(coded(String(decoding: octets, as: UTF8.self)))
    }

    private static func coded(_ text: String) -> [UInt8] {
        var encoder = HPACKEncoder(allocator: ByteBufferAllocator())
        var buffer = ByteBuffer()
        try? encoder.encode(headers: [":path": text], to: &buffer)
        var octets = Array(buffer.readableBytesView)
        guard octets.count > 1, octets[0] & 0xC0 == 0x40 else { return [] }
        octets.removeFirst()
        let first = octets.removeFirst()
        if first == 0xFF {
            while octets.removeFirst() & 0x80 != 0 {}
        }
        return octets
    }

    private static func integer(_ value: Int, prefix: UInt8, bits: Int) -> [UInt8] {
        let full = 1 << bits - 1
        guard value >= full else { return [prefix | UInt8(value)] }
        var octets = [prefix | UInt8(full)]
        var rest = value - full
        while rest >= 128 {
            octets.append(UInt8(rest & 127) | 128)
            rest >>= 7
        }
        return octets + [UInt8(rest)]
    }

    static func octets(_ text: Text) -> [UInt8] {
        switch text {
        case .plain(let octets): integer(octets.count, prefix: 0, bits: 7) + octets
        case .huffman(let octets): integer(octets.count, prefix: 0x80, bits: 7) + octets
        }
    }

    static func octets(_ piece: Piece) -> [UInt8] {
        switch piece {
        case .size(let size): integer(size, prefix: 0x20, bits: 5)
        case .index(let index): integer(index, prefix: 0x80, bits: 7)
        case .literal(let prefix, let bits, let index, let name, let value):
            integer(index, prefix: prefix, bits: bits) + (index == 0 ? octets(name) : []) + octets(value)
        case .raw(let octets): octets
        }
    }

    func buffer(_ block: (limit: Int?, pieces: [Piece], cut: Int?)) -> ByteBuffer {
        let octets = block.pieces.flatMap(Self.octets)
        return ByteBuffer(bytes: octets.dropLast(block.cut ?? 0))
    }

    var text: String {
        "capacity \(capacity) list \(listSize) "
            + blocks.map { "limit \($0.limit.map(String.init) ?? "-") \(hex(buffer($0)))" }.joined(separator: " | ")
    }

    static func text(_ headers: HPACKHeaders, of decoder: HPACKDecoder) -> String {
        headers.map { "\(Array($0.name.utf8)) \(Array($0.value.utf8)) \($0.indexable)" }.joined(separator: ",")
            + " \(decoder.allowedDynamicTableLength) \(decoder.maxDynamicTableLength)"
    }

    func decode() throws -> String {
        var decoder = HPACKDecoder(
            allocator: ByteBufferAllocator(),
            maxDynamicTableSize: capacity,
            maxHeaderListSize: listSize
        )
        var given: [String] = []
        for block in blocks {
            if let limit = block.limit { decoder.maxDynamicTableLength = limit }
            var buffer = buffer(block)
            let start = buffer.readerIndex
            do {
                given.append(Self.text(try decoder.decodeHeaders(from: &buffer), of: decoder) + " left \(buffer.readableBytes)")
            } catch {
                throw Refusal(given: given + ["start \(buffer.readerIndex == start)"], error: error)
            }
        }
        return given.joined(separator: "\n")
    }
}
