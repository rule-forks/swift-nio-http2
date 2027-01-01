import IETF_RFC
import IETF_RFC_9113

extension UInt32 {

    init(_ size: IETF.RFC.`9113`.Frame.Size) {
        self = size.rawValue
    }
}
