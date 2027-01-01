import IETF_RFC_7541

enum StaticHeaderTable {
}

extension StaticHeaderTable {

    static let values: [(String, String)] =
        [("", "")]
        + IETF.RFC.`7541`.Table.Static.fields.map { field in
            (
                String(decoding: field.name.lazy.map(\.bitPattern), as: UTF8.self),
                String(decoding: field.value.lazy.map(\.bitPattern), as: UTF8.self)
            )
        }

    static var count: Int { self.values.count }
}
