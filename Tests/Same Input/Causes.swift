// The differences that the README lists, each as a change that takes its cause out of an input.

extension Case {
    static var causes: [(name: String, without: (Case) -> Case)] {
        [
            (
                "an empty field name written",
                { input in input.written { $0.name = $0.name.isEmpty ? "x" : $0.name } }
            ),
            (
                "a name that is equal but for more than the case of its letters",
                { input in
                    input.written { field in
                        if !Field.names.contains(field.name.lowercased()) && !field.name.isEmpty { field.name = "y" }
                    }
                }
            ),
            (
                "values of the same text in other octets",
                { input in input.written { $0.value = $0.value.replacing("cafe\u{301}", with: "cafe") } }
            ),
            (
                "a table size signalled twice",
                { input in
                    var input = input
                    for index in input.written.blocks.indices {
                        input.written.blocks[index].sizes = Array(input.written.blocks[index].sizes.suffix(1))
                    }
                    return input
                }
            ),
            (
                "a missing update after the limit of the table was lowered",
                { input in
                    var input = input
                    for index in input.read.blocks.indices {
                        guard let limit = input.read.blocks[index].limit else { continue }
                        input.read.blocks[index].pieces.removeAll { if case .size = $0 { true } else { false } }
                        input.read.blocks[index].pieces.insert(.size(limit), at: 0)
                        input.read.blocks[index].cut = nil
                    }
                    return input
                }
            ),
            (
                "an integer in more octets than it needs",
                { input in
                    var input = input
                    for index in input.read.blocks.indices {
                        input.read.blocks[index].pieces.removeAll { if case .raw = $0 { true } else { false } }
                    }
                    return input
                }
            ),
            (
                "octets that are not UTF-8 in the table",
                { input in
                    var input = input
                    for index in input.read.blocks.indices {
                        input.read.blocks[index].pieces = input.read.blocks[index].pieces.map { $0.readable }
                    }
                    return input
                }
            ),
        ]
    }

    private func written(_ change: (inout Field) -> Void) -> Case {
        var input = self
        for block in input.written.blocks.indices {
            for field in input.written.blocks[block].fields.indices {
                change(&input.written.blocks[block].fields[field])
            }
        }
        return input
    }
}

extension Read.Piece {
    var readable: Self {
        guard case .literal(let prefix, let bits, let index, let name, let value) = self else { return self }
        return .literal(prefix: prefix, bits: bits, index: index, name: name.readable, value: value.readable)
    }
}

extension Read.Text {
    var readable: Self {
        switch self {
        case .plain(let octets): String(validating: octets, as: UTF8.self) == nil ? .plain([0x61]) : self
        case .huffman: self
        }
    }
}
