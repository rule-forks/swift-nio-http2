struct Case {
    var written: Written
    var read: Read
    var received: Received
    var sent: Sent

    init(_ random: inout Random) {
        written = Written(&random)
        read = Read(&random)
        received = Received(&random)
        sent = Sent(&random)
    }

    var text: String {
        "received \(received.text); sent \(sent.text); written \(written.text); read \(read.text)"
    }
}
