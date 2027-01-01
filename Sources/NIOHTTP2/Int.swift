import IETF_RFC
import IETF_RFC_9113

extension Int {

    init(_ size: IETF.RFC.`9113`.Frame.Size) {
        self.init(size.rawValue)
    }

    init(_ padding: IETF.RFC.`9113`.Frame.Padding) {
        self.init(padding.rawValue)
    }
}
