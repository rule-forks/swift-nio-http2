import Byte
import Cardinal
import Index

extension Index<Byte>.Count {

    init(octets: Int) {
        self.init(Cardinal(UInt(octets)))
    }
}
