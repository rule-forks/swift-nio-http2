import IETF_RFC_7541

struct DynamicHeaderTable {

    var table: IETF.RFC.`7541`.Table.Ring<HPACKEntry>
}

extension DynamicHeaderTable {

    mutating func clear() {
        let capacity = self.table.capacity
        self.table.resize(to: 0)
        self.table.resize(to: .init(octets: capacity))
    }

    func findExistingHeader(named name: String, value: String?) -> (index: Int, containsValue: Bool)? {
        let entry = HPACKEntry(name: name, value: value ?? "")
        let fields = self.table.fields
        if value != nil, let index = fields.firstIndex(where: { $0.isNamed(as: entry) && $0.value == entry.value }) {
            return (index, true)
        }
        return fields.firstIndex { $0.isNamed(as: entry) }.map { ($0, false) }
    }
}
