import IETF_RFC_7541

struct HPACKEntry: IETF.RFC.`7541`.Entry, Sendable {

    let name: HPACKText

    let value: HPACKText

    let indexing: IETF.RFC.`7541`.Field.Indexing
}

extension HPACKEntry {

    init(name: String, value: String, indexing: HPACKIndexing = .indexable) {
        self.name = HPACKText(name)
        self.value = HPACKText(value)
        self.indexing =
            switch indexing {
            case .indexable: .incremental
            case .nonIndexable: .without
            case .neverIndexed: .never
            }
    }

    var header: HPACKHeader {
        let indexing: HPACKIndexing =
            switch self.indexing {
            case .incremental: .indexable
            case .without: .nonIndexable
            case .never: .neverIndexed
            }
        return HPACKHeader(name: self.name.string, value: self.value.string, indexing: indexing)
    }

    func isNamed(as other: HPACKEntry) -> Bool {
        self.name.isEqualIgnoringCase(to: other.name)
    }
}

extension HPACKEntry {

    static let fixed: [HPACKEntry] = StaticHeaderTable.values.dropFirst().map { HPACKEntry(name: $0.0, value: $0.1) }
}
