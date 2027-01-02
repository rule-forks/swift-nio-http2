struct Case {
    var written: Written
    var read: Read
    var received: Received
    var sent: Sent
    var conversation: Conversation
    var section: Section

    init(_ random: inout Random) {
        written = Written(&random)
        read = Read(&random)
        received = Received(&random)
        sent = Sent(&random)
        conversation = Conversation(&random)
        section = Section(&random)
    }

    var text: String {
        "section \(section.text); conversation \(conversation.text); received \(received.text); sent \(sent.text); written \(written.text); read \(read.text)"
    }
}
