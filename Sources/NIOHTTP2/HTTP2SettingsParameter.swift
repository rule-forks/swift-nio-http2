import IETF_RFC
import IETF_RFC_9113

extension HTTP2SettingsParameter {

    init(_ identifier: IETF.RFC.`9113`.Setting.Identifier) {
        self.init(fromPayload: identifier.rawValue)
    }
}
