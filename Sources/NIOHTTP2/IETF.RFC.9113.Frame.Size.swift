import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Frame.Size {

    init(clamping size: UInt32) {
        self = Self(rawValue: size) ?? .largest
    }
}
