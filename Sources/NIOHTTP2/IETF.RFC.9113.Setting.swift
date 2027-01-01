import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Setting {

    init(_ setting: HTTP2Setting) {
        self.init(identifier: Identifier(rawValue: setting.parameter.networkRepresentation), value: setting._value)
    }
}
