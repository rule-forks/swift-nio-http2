import IETF_RFC
import IETF_RFC_9113

extension HTTP2Frame.FramePayload {

    init?(_ frame: IETF.RFC.`9113`.Frame) {
        switch frame {
        case .priority(let priority):
            self = .priority(HTTP2Frame.StreamPriorityData(priority.priority))

        case .reset(let reset):
            self = .rstStream(HTTP2ErrorCode(reset.code))

        case .settings(.acknowledgement):
            self = .settings(.ack)

        case .settings(.values(let settings)):
            self = .settings(.settings(settings.map { HTTP2Setting($0) }))

        case .ping(let ping):
            self = .ping(
                HTTP2PingData(withInteger: ping.opaque.rawValue),
                ack: ping.acknowledgement == .acknowledged
            )

        case .window(let window):
            self = .windowUpdate(windowSizeIncrement: Int(window.increment.rawValue))

        case .data, .headers, .promise, .goaway, .continuation, .unknown:
            return nil
        }
    }
}
