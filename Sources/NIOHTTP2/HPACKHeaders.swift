import Cardinal
import IETF_RFC
import IETF_RFC_9110
import NIOHPACK

extension HPACKHeaders {

    var method: IETF.RFC.`9110`.Method {
        self.first(name: ":method").flatMap { IETF.RFC.`9110`.Method($0) } ?? .get
    }

    var status: IETF.RFC.`9110`.Status {
        let text = self.first(name: ":status") ?? ""
        guard text.utf8.count == 3, let code = UInt16(text) else { return text.utf8.first == UInt8(ascii: "1") ? .continue : .ok }
        return IETF.RFC.`9110`.Status(Int(code))
    }

    func contentLength() throws -> IETF.RFC.`9110`.Content.Length? {
        var values = self.values(forHeader: "content-length", canonicalForm: true).makeIterator()
        guard let first = values.next() else { return nil }
        while let next = values.next() {
            guard next == first else { throw NIOHTTP2Errors.contentLengthHeadersMismatch() }
        }
        do {
            let length = try IETF.RFC.`9110`.Content.Length([IETF.RFC.`9110`.Field.Value(unchecked: String(first))])
            guard let length, UInt(length.count) <= Int.max, !first.utf8.contains(UInt8(ascii: ",")) else {
                throw NIOHTTP2Errors.contentLengthHeaderMalformedValue()
            }
            return length
        } catch IETF.RFC.`9110`.Content.Length.Error.invalid where Int(first).map({ $0 < 0 }) ?? false {
            throw NIOHTTP2Errors.contentLengthHeaderNegative()
        } catch {
            throw NIOHTTP2Errors.contentLengthHeaderMalformedValue()
        }
    }
}
