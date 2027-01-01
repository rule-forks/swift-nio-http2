import IETF_RFC
import IETF_RFC_9113

struct HTTP2SettingValues: RandomAccessCollection {

    let settings: HTTP2Settings
}

extension HTTP2SettingValues {

    var startIndex: Int { self.settings.startIndex }

    var endIndex: Int { self.settings.endIndex }

    subscript(position: Int) -> IETF.RFC.`9113`.Setting {
        IETF.RFC.`9113`.Setting(self.settings[position])
    }
}
