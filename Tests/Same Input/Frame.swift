struct Frame {
    static let preface = Array("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n".utf8)
    static let request: [UInt8] = [0x82, 0x86, 0x84, 0x41, 0x01, 0x61]
    static let response: [UInt8] = [0x88]
    static let fields: [[UInt8]] = [
        request, response, [0x8B], [0x90], [0x0F, 0x0D, 0x01, 0x33], [0x00, 0x01, 0x78, 0x01, 0x79], [0x40, 0x01, 0x78, 0x01, 0x79], [0xBE],
        [0x80], [0xFF, 0x7F], [], [0x00, 0x05, 0x78],
    ]

    var kind: UInt8
    var flags: UInt8 = 0
    var stream: UInt32
    var payload: [UInt8] = []
    var length: Int?

    var octets: [UInt8] {
        let length = length ?? payload.count
        return [UInt8(length >> 16 & 0xFF), UInt8(length >> 8 & 0xFF), UInt8(length & 0xFF), kind, flags] + Self.word(stream) + payload
    }

    var text: String {
        let head = "\(kind)/\(flags)/\(stream)"
        let size = length.map { " length \($0)" } ?? ""
        return payload.count > 64 ? "\(head)\(size) \(payload.count) octets" : "\(head)\(size) \(payload)"
    }

    static func word(_ value: UInt32) -> [UInt8] {
        [UInt8(value >> 24), UInt8(value >> 16 & 0xFF), UInt8(value >> 8 & 0xFF), UInt8(value & 0xFF)]
    }

    static func setting(_ identifier: UInt16, _ value: UInt32) -> [UInt8] {
        [UInt8(identifier >> 8), UInt8(identifier & 0xFF)] + word(value)
    }

    static func octets(_ random: inout Random, _ count: ClosedRange<Int>) -> [UInt8] {
        (0..<random.number(count)).map { _ in UInt8(random.number(0...255)) }
    }

    /// How many octets stand before the field block: the priority of HEADERS, the promised stream of PUSH_PROMISE.
    var fixed: Int { kind == 1 ? (flags & 0x20 == 0 ? 0 : 5) : kind == 5 ? 4 : 0 }

    var isPadded: Bool { flags & 0x08 != 0 && [0, 1, 5].contains(kind) }

    /// Gives HEADERS and PUSH_PROMISE a stream, and the priority or the promised stream that must stand in them.
    mutating func complete() {
        guard [1, 5].contains(kind), length == nil else { return }
        let padding = isPadded ? payload.first.map { Int($0) + 1 } ?? 0 : 0
        guard padding <= payload.count, !isPadded || padding > 0 else { return }
        if stream & 0x7FFF_FFFF == 0 { stream = 1 }
        let start = isPadded ? 1 : 0
        if payload.count - padding < fixed {
            payload = (isPadded ? [0] : []) + Self.word(2) + [0].prefix(fixed - 4)
        } else if kind == 5, payload[start] & 0x7F == 0, payload[(start + 1)..<(start + 4)].allSatisfy({ $0 == 0 }) {
            payload[start + 3] = 2
        }
    }

    var turnsPushOn: Bool {
        kind == 4 && flags & 1 == 0 && stride(from: 0, to: payload.count - 5, by: 6).contains { payload[$0..<($0 + 6)] == [0, 2, 0, 0, 0, 1] }
    }

    private mutating func pad(_ random: inout Random) {
        flags |= 0x08
        let count = random.chance(30) ? 0 : random.number(1...20)
        payload = [UInt8(count)] + payload + Array(repeating: 0, count: count)
        if random.chance(4) { payload[0] = UInt8(random.number(0...255)) }
        if random.chance(3) { payload = [] }
    }

    static func some(_ random: inout Random, isServer: Bool, stream: inout UInt32) -> [Frame] {
        switch random.number(0...99) {
        case 0..<28: [data(&random)]
        case 28..<55: block(&random, isServer: isServer, stream: &stream)
        case 55..<60: [Frame(kind: 2, stream: id(&random), payload: fixed(&random, word(id(&random) | (random.chance(50) ? 0x8000_0000 : 0)) + [16]))]
        case 60..<64: [Frame(kind: 3, stream: id(&random), payload: fixed(&random, word(UInt32(random.number(0...15)))))]
        case 64..<70: [settings(&random)]
        case 70..<75: [Frame(kind: 6, flags: random.chance(40) ? 1 : 0, stream: root(&random), payload: fixed(&random, octets(&random, 8...8)))]
        case 75..<78: [Frame(kind: 7, stream: root(&random), payload: fixed(&random, word(id(&random)) + word(UInt32(random.number(0...14)))) + octets(&random, 0...5))]
        case 78..<86: [Frame(kind: 8, stream: id(&random), payload: fixed(&random, word(random.pick([0, 1, 1000, 0x8000_0001, 0x7FFF_FFFF, 0x8000_0000]))))]
        case 86..<88: [Frame(kind: 9, flags: 4, stream: id(&random), payload: [0x82])]
        case 88..<92: [extensionFrame(&random)]
        case 92..<95: [Frame(kind: UInt8(random.number(11...255)), flags: UInt8(random.number(0...255)), stream: id(&random), payload: octets(&random, 0...30))]
        case 95..<97: [Frame(kind: UInt8(random.number(0...12)), flags: UInt8(random.number(0...255)), stream: id(&random), payload: octets(&random, 0...30))]
        default: [Frame(kind: UInt8(random.number(0...12)), flags: 0, stream: id(&random), payload: Array(repeating: 0, count: random.pick([16_384, 16_385, 20_000])))]
        }
    }

    private static func id(_ random: inout Random) -> UInt32 {
        random.chance(75) ? 1 : random.pick([0, 2, 3, 5, 0x8000_0001, 0x7FFF_FFFF])
    }

    private static func root(_ random: inout Random) -> UInt32 { random.chance(93) ? 0 : 1 }

    private static func fixed(_ random: inout Random, _ payload: [UInt8]) -> [UInt8] {
        random.chance(93) ? payload : random.chance(50) ? payload + [0] : Array(payload.dropLast(random.number(1...4)))
    }

    private static func data(_ random: inout Random) -> Frame {
        var frame = Frame(kind: 0, flags: random.chance(10) ? 1 : 0, stream: id(&random), payload: octets(&random, 0...60))
        if random.chance(5) { frame.payload = Array(repeating: 7, count: random.number(1_000...16_384)) }
        if random.chance(30) { frame.pad(&random) }
        return frame
    }

    private static func settings(_ random: inout Random) -> Frame {
        if random.chance(25) { return Frame(kind: 4, flags: 1, stream: root(&random), payload: random.chance(90) ? [] : [0]) }
        let values: [UInt32] = [0, 1, 2, 100, 16_383, 16_384, 65_535, 0xFF_FFFF, 0x100_0000, 0x7FFF_FFFF, 0x8000_0000]
        let usual: [UInt16: UInt32] = [1: 4_096, 2: 0, 3: 100, 4: 65_535, 5: 16_384, 6: 20_000]
        let payload = (0..<random.number(0...4)).flatMap { _ in
            let identifier = UInt16(random.number(1...9))
            return setting(identifier, random.chance(70) ? usual[identifier] ?? 1 : random.pick(values))
        }
        return Frame(kind: 4, stream: root(&random), payload: random.chance(95) ? payload : payload + [0])
    }

    private static func extensionFrame(_ random: inout Random) -> Frame {
        let origin: [UInt8] = random.chance(30) ? [] : Array("a.example".utf8)
        let size = random.chance(90) ? origin.count : 300
        let text = [UInt8(size >> 8), UInt8(size & 0xFF)] + origin
        return random.chance(50)
            ? Frame(kind: 10, stream: random.pick([0, 1]), payload: fixed(&random, text + octets(&random, 0...6)))
            : Frame(kind: 12, stream: random.pick([0, 0, 1]), payload: fixed(&random, text + (random.chance(50) ? text : [])))
    }

    private static func block(_ random: inout Random, isServer: Bool, stream: inout UInt32) -> [Frame] {
        var fields = isServer ? request : response
        if random.chance(30) { fields += random.pick(Self.fields) }
        if random.chance(10) { fields = random.pick(Self.fields) }
        var first = Frame(kind: 1, flags: random.chance(15) ? 1 : 0, stream: 1)
        if isServer, random.chance(85) {
            first.stream = stream
            stream += 2
        } else if random.chance(20) {
            first.stream = id(&random)
        }
        if random.chance(isServer ? 3 : 35) {
            first.kind = 5
            first.flags = 0
            fields = word(random.chance(85) ? UInt32(random.number(1...4)) * 2 : id(&random)) + request
        } else if random.chance(20) {
            first.flags |= 0x20
            fields = word(random.pick([0, 3, 0x8000_0003])) + [UInt8(random.number(0...255))] + fields
        }
        return cut(&random, first, fields)
    }

    private static func cut(_ random: inout Random, _ first: Frame, _ fields: [UInt8]) -> [Frame] {
        var first = first
        guard random.chance(40) else {
            first.flags |= 4
            first.payload = random.chance(97) ? fields : Array(fields.prefix(random.number(0...4)))
            if random.chance(25) { first.pad(&random) }
            return [first]
        }
        var rest = fields[...]
        let least = random.chance(95) ? first.fixed : 0
        first.payload = Array(rest.prefix(random.number(least...max(least, fields.count))))
        rest = rest.dropFirst(first.payload.count)
        if random.chance(20) { first.pad(&random) }
        var frames = [first]
        for _ in 0..<(random.chance(95) ? random.number(0...3) : random.number(4...8)) {
            let part = rest.prefix(random.number(0...4))
            rest = rest.dropFirst(part.count)
            frames.append(Frame(kind: 9, stream: first.stream, payload: Array(part)))
        }
        frames.append(Frame(kind: 9, flags: 4, stream: first.stream, payload: Array(rest)))
        if random.chance(3) { frames[frames.count - 1].stream = 7 }
        if random.chance(3) { frames.insert(Frame(kind: 6, stream: 0, payload: Array(repeating: 1, count: 8)), at: 1) }
        if random.chance(8) {
            let size = random.pick([9_000, 16_300, 16_384, 16_385, 30_000])
            frames[frames.count - 1].payload = Array(repeating: 0x90, count: size)
        }
        return frames
    }
}
