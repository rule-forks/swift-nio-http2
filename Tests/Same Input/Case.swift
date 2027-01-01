struct Case {
    var written: Written
    var read: Read

    init(_ random: inout Random) {
        written = Written(&random)
        read = Read(&random)
    }

    var text: String {
        "written \(written.text); read \(read.text)"
    }
}
