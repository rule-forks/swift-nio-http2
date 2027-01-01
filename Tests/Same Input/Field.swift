import NIOHPACK

struct Field {
    static let names = [
        ":authority", ":method", ":path", ":scheme", ":status", "accept-encoding", "cache-control", "content-type", "cookie", "date",
        "x", "x-request-id", "x-a-name-of-more-than-fifteen-octets",
    ]
    static let values = [
        "", "GET", "POST", "/", "/index.html", "http", "https", "200", "404", "gzip, deflate", "no-cache", "a", "www.example.com",
        "a value of more than fifteen octets", "Mon, 21 Oct 2013 20:13:21 GMT", "caf\u{e9}", "\u{0}\u{1}\u{7f}~^|", "\u{1f600}",
    ]

    var name: String
    var value: String
    var indexing: HPACKIndexing

    init(_ random: inout Random) {
        name = random.chance(3) ? "" : random.pick(Self.names)
        if random.chance(5) { name = name.uppercased() }
        if random.chance(3) { name = random.pick(["x@", "x`", "x\u{e9}", "x\u{c9}", "x_", "x\u{7f}"]) }
        value = random.chance(4) ? "cafe\u{301}" : random.pick(Self.values)
        if random.chance(10) { value = String(repeating: value, count: random.number(2...40)) }
        indexing = random.chance(70) ? .indexable : random.pick([.nonIndexable, .neverIndexed])
    }

    var text: String { "\(String(reflecting: name)): \(String(reflecting: value)) \(indexing)" }
}
