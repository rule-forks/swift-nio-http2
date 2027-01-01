import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Error.Code {

    init(_ code: HTTP2ErrorCode) {
        self.init(rawValue: UInt32(http2ErrorCode: code))
    }
}
