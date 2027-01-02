import IETF_RFC
import IETF_RFC_9110
import IETF_RFC_9113
import NIOHPACK

extension HPACKHeaders {

    func validateRequestBlock(supportsExtendedConnect: Bool) throws {
        try self.validate(as: .request, supportsExtendedConnect: supportsExtendedConnect)
    }

    func validateResponseBlock(isSent: Bool = false) throws {
        try self.validate(as: .response, isSent: isSent)
    }

    func validateTrailersBlock() throws {
        try self.validate(as: .trailers)
    }

    private func validate(
        as kind: IETF.RFC.`9113`.Field.Section.Kind,
        supportsExtendedConnect: Bool = false,
        isSent: Bool = false
    ) throws {
        var check = IETF.RFC.`9113`.Field.Section.Check(kind)
        var isMisplaced = false
        for (name, value, _) in self {
            let pseudo: IETF.RFC.`9113`.Field.Pseudo?
            do throws(IETF.RFC.`9113`.Error) {
                pseudo = try check.read(name: name, value: value)
            } catch .invalid(.status, _) where isSent && Self.isValidPseudoHeaderValue(value) {
                continue
            } catch .misplaced {
                isMisplaced = true
                continue
            } catch .te where kind != .request {
                continue
            } catch {
                throw self.error(error, name: name, value: value)
            }
            if pseudo == .protocol, !supportsExtendedConnect { throw NIOHTTP2Errors.unsupportedPseudoHeader(name) }
            if kind == .request, name == "te", value != "trailers" { throw NIOHTTP2Errors.forbiddenHeaderField(name: name, value: value) }
        }
        guard !isMisplaced else { throw NIOHTTP2Errors.invalidPseudoHeaders(self) }
        do throws(IETF.RFC.`9113`.Error) {
            try check.finish()
        } catch {
            throw self.error(error, name: ":path", value: "")
        }
    }

    private func error(_ error: IETF.RFC.`9113`.Error, name: String, value: String) -> any Swift.Error {
        switch error {
        case .undefined where Self.isToken(name.dropFirst()): NIOHTTP2Errors.unknownPseudoHeader(name)
        case .undefined, .uppercase, .name: NIOHTTP2Errors.invalidHTTP2HeaderFieldName(name)
        case .late: NIOHTTP2Errors.pseudoHeaderAfterRegularHeader(name)
        case .repeated: NIOHTTP2Errors.duplicatePseudoHeader(name)
        case .misplaced, .missing: NIOHTTP2Errors.invalidPseudoHeaders(self)
        case .invalid(.path, value: ""): NIOHTTP2Errors.emptyPathHeader()
        case .invalid: NIOHTTP2Errors.invalidPseudoHeaderValue(name: name, value: value)
        case .value: NIOHTTP2Errors.invalidHTTP2HeaderFieldValue(name: name, value: value)
        case .connection, .te: NIOHTTP2Errors.forbiddenHeaderField(name: name, value: value)
        case .contentLength, .host, .switchingProtocols, .target: error
        }
    }

    private static func isToken(_ name: Substring) -> Bool {
        !name.isEmpty && name.utf8.allSatisfy { IETF.RFC.`9110`.Token.isTchar($0) && !(0x41...0x5A).contains($0) }
    }
}
