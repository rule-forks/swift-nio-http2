import IETF_RFC
import IETF_RFC_9113

struct HTTP2Exchange: PerStreamData {

    let streamID: HTTP2StreamID

    var inbound: IETF.RFC.`9113`.Message?

    var outbound: IETF.RFC.`9113`.Message?

    var isRefused: Bool
}
