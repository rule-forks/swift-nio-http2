import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Stream.Priority {

    init(_ priority: HTTP2Frame.StreamPriorityData) {
        self.init(
            dependency: IETF.RFC.`9113`.Stream.ID(priority.dependency),
            weight: Weight(rawValue: priority.weight),
            exclusivity: priority.exclusive ? .exclusive : .shared
        )
    }
}
