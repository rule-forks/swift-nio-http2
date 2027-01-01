import Cardinal
import IETF_RFC_7541
import Index

extension IETF.RFC.`7541`.Table.Ring {

    mutating func reserve(octets: Int) {
        self.reserve(.init(Cardinal(UInt(octets / 64))))
    }
}
