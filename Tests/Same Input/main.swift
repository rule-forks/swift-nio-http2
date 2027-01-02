// The equal input of rule-codes-forks F18: `rule codes fork input` builds this program over
// apple/swift-nio-http2 and over this fork, and compares what comes out of both.

Same(
    make: { random in Case(&random) },
    show: { input in input.text },
    causes: Case.causes,
    operations: [
        ("encode blocks", { input in try input.written.encode() }),
        ("encode a block in parts", { input in try input.written.append() }),
        ("decode blocks", { input in try input.read.decode() }),
        ("decode what was encoded", { input in try input.written.exchange() }),
        ("read frames", { input in try input.received.read() }),
        ("write frames", { input in try input.sent.write() }),
        ("hold a conversation", { input in try input.conversation.run() }),
        ("judge a field section", { input in try input.section.judge() }),
    ]
).run()
