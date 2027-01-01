import IETF_RFC
import IETF_RFC_9113

extension HTTP2Frame.StreamPriorityData {

    init(_ priority: IETF.RFC.`9113`.Stream.Priority) {
        self.init(
            exclusive: priority.exclusivity == .exclusive,
            dependency: HTTP2StreamID(priority.dependency),
            weight: priority.weight.rawValue
        )
    }
}
