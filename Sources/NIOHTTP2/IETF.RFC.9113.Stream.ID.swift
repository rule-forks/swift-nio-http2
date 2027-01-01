import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Stream.ID {

    init(_ stream: HTTP2StreamID) {
        self = Self(rawValue: UInt32(stream)) ?? .largest
    }
}
