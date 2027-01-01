import IETF_RFC
import IETF_RFC_9113

extension HTTP2StreamID {

    init(_ stream: IETF.RFC.`9113`.Stream.ID) {
        self.init(networkID: stream.rawValue)
    }
}
