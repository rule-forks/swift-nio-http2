import IETF_RFC
import IETF_RFC_9113

extension IETF.RFC.`9113`.Frame.Kind {

    static var alternativeService: Self { Self(rawValue: 0xA) }

    static var origin: Self { Self(rawValue: 0xC) }
}
