// The differences that the README lists, each as a change that takes its cause out of an input.

extension Case {
    static var causes: [(name: String, without: (Case) -> Case)] {
        [
            (
                "an empty field name written",
                { input in
                    input.written { $0.name = $0.name.isEmpty ? "x" : $0.name }
                        .conversation { $0.changeFields { ($0.isEmpty ? "x" : $0, $1) } }
                        .section { section in
                            for index in section.fields.indices where section.fields[index].name.isEmpty { section.fields[index].name = "x" }
                        }
                }
            ),
            (
                "a name that is equal but for more than the case of its letters",
                { input in
                    input.written { field in
                        if !Field.names.contains(field.name.lowercased()) && !field.name.isEmpty { field.name = "y" }
                    }
                    .section { section in
                        for index in section.fields.indices where section.fields[index].name == "x\u{e9}" { section.fields[index].name = "xx(y" }
                    }
                }
            ),
            (
                "values of the same text in other octets",
                { input in input.written { $0.value = $0.value.replacing("cafe\u{301}", with: "cafe") } }
            ),
            (
                "a table size signalled twice",
                { input in
                    var input = input
                    for index in input.written.blocks.indices {
                        input.written.blocks[index].sizes = Array(input.written.blocks[index].sizes.suffix(1))
                    }
                    return input
                }
            ),
            (
                "a missing update after the limit of the table was lowered",
                { input in
                    var input = input.conversation { $0.leaveOut(.headerTableSize) }
                    for index in input.read.blocks.indices {
                        guard let limit = input.read.blocks[index].limit else { continue }
                        input.read.blocks[index].pieces.removeAll { if case .size = $0 { true } else { false } }
                        input.read.blocks[index].pieces.insert(.size(limit), at: 0)
                        input.read.blocks[index].cut = nil
                    }
                    return input
                }
            ),
            (
                "an integer in more octets than it needs",
                { input in
                    var input = input
                    for index in input.read.blocks.indices {
                        input.read.blocks[index].pieces.removeAll { if case .raw = $0 { true } else { false } }
                    }
                    return input
                }
            ),
            (
                "octets that are not UTF-8 in the table",
                { input in
                    var input = input
                    for index in input.read.blocks.indices {
                        input.read.blocks[index].pieces = input.read.blocks[index].pieces.map { $0.readable }
                    }
                    return input
                }
            ),
            (
                "octets after a connection error",
                { input in
                    var input = input
                    input.received.endsAtAnError = true
                    input.conversation.endsAtAnError = true
                    return input
                }
            ),
            (
                "a wrong preface in parts",
                { input in
                    var input = input
                    input.received.keepsThePrefaceWhole = true
                    return input
                }
            ),
            (
                "a CONTINUATION frame over the maximum size",
                { input in
                    input.received { if $0.kind == 9 { $0.payload = Array($0.payload.prefix(16_384)) } }
                }
            ),
            (
                "what stands before a field block in several frames",
                { input in input.received { if $0.flags & 4 == 0 { $0.complete() } } }
            ),
            (
                "a frame of the connection written on a stream",
                { input in
                    var input = input
                    for index in input.sent.frames.indices {
                        switch input.sent.frames[index].payload {
                        case .ping, .settings, .goAway: input.sent.frames[index].stream = 0
                        default: break
                        }
                    }
                    return input
                }
            ),
            (
                "a PRIORITY or RST_STREAM frame written on stream 0",
                { input in
                    var input = input
                    input.sent.frames.removeAll { frame in
                        switch frame.payload {
                        case .priority, .rstStream: frame.stream == 0
                        default: false
                        }
                    }
                    return input
                }
            ),
            (
                "a request that is not sent",
                { input in
                    var input = input.conversation { $0.sendEachRequest() }
                    input.sent.sendEachRequest()
                    return input
                }
            ),
            (
                "octets of DATA that is not sent",
                { input in
                    var input = input.conversation { $0.emptyData() }
                    input.sent.emptyData()
                    return input
                }
            ),
            ("an informational response that ends, or 101", { input in input.conversation { $0.answerWithFinalStatuses() } }),
            (
                "a stream over a limit that is not acknowledged yet",
                { input in input.conversation { $0.settlesSettings = true } }
            ),
            (
                "a frame on a stream that was passed over",
                { input in
                    var input = input.conversation { $0.leaveOutPassedStreams() }
                    input.received.leaveOutPassedStreams()
                    return input
                }
            ),
            ("a response that has no content", { input in input.conversation { $0.answerWithContent() } }),
            ("an informational response on a promised stream", { input in input.conversation { $0.answerPromisesOnce() } }),
            (
                "a promise of a malformed request",
                { input in
                    var input = input.section { $0.askInPlaceOfPromising() }
                    if !input.received.isServer { input.received.promiseRequests() }
                    return input
                }
            ),
            (
                "a promise on a stream that takes none",
                { input in
                    var input = input.conversation { conversation in
                        conversation.steps.removeAll { step in
                            guard case .insert(to: .client, let frame) = step else { return false }
                            return frame.kind == 5 && frame.promised == frame.stream
                        }
                    }
                    if !input.received.isServer { input.received.promiseOnOpenStreams() }
                    return input
                }
            ),
            (
                "a second block of a request on a stream that was reset",
                { input in
                    var input = input.conversation { $0.sendOneBlockOnAStream() }
                    guard input.received.isServer else { return input }
                    var opened: Set<UInt32> = []
                    input.received.frames.removeAll { $0.kind == 1 && !opened.insert($0.stream & 0x7FFF_FFFF).inserted }
                    return input
                }
            ),
            ("what follows a request that a GOAWAY refuses", { input in input.conversation { $0.makeLateRequestsAlone() } }),
            ("a content-length with a plus sign", { input in input.conversation { $0.changeFields { ($0, $1 == "+3" ? "3" : $1) } } }),
            (
                "a value that begins or ends with a space or a tab",
                { input in
                    input.conversation { $0.changeFields { ($0, $0.hasPrefix(":") ? $1 : $1.withoutBlankEnds) } }
                        .section { $0.changeValues(where: { !$0.hasPrefix(":") }, \.withoutBlankEnds) }
                }
            ),
            (
                "a status received that is not three digits",
                { input in
                    input.conversation { $0.changeFields { ($0, $0 == ":status" ? $1.asStatus : $1) } }
                        .section { section in
                            if section.kind == .response { section.changeValues(where: { $0 == ":status" }, \.asStatus) }
                        }
                }
            ),
            (
                "an empty path of a scheme that is not http",
                { input in
                    input.section { section in
                        if section.isRequest { section.changeValues(where: { $0 == ":path" }) { $0.isEmpty ? "/" : $0 } }
                    }
                }
            ),
            ("the error for a section with several faults", { input in input.section { $0.namesErrors = false } }),
            (
                "the extended CONNECT turned off",
                { input in
                    var input = input.conversation { $0.leaveOut(.enableConnectProtocol) { $0 == 0 } }
                    for index in input.sent.frames.indices {
                        guard case .settings(.settings(let settings)) = input.sent.frames[index].payload else { continue }
                        let kept = settings.filter { $0.parameter != .enableConnectProtocol || $0.value != 0 }
                        input.sent.frames[index].payload = .settings(.settings(kept))
                    }
                    return input
                }
            ),
            (
                "a GOAWAY that is not sent",
                { input in
                    var input = input
                    for index in input.sent.frames.indices {
                        guard case .goAway(let last, let code, let data) = input.sent.frames[index].payload else { continue }
                        let isSent = last == .maxID || last == 0 || input.sent.isServer
                        input.sent.frames[index].payload = .goAway(lastStreamID: isSent ? last : 0, errorCode: code, opaqueData: data)
                    }
                    return input
                }
            ),
            (
                "a server that turns push on",
                { input in
                    var input = input.conversation { conversation in
                        conversation.steps.removeAll { step in
                            guard case .insert(to: .client, let frame) = step else { return false }
                            return frame.turnsPushOn
                        }
                    }
                    if !input.received.isServer { input.received.frames.removeAll(where: \.turnsPushOn) }
                    if input.sent.isServer {
                        input.sent.frames.removeAll { frame in
                            guard case .settings(.settings(let settings)) = frame.payload else { return false }
                            return settings.contains { $0.parameter == .enablePush && $0.value != 0 }
                        }
                    }
                    return input
                }
            ),
        ]
    }

    private func received(_ change: (inout Frame) -> Void) -> Case {
        var input = self
        for index in input.received.frames.indices { change(&input.received.frames[index]) }
        return input
    }

    private func written(_ change: (inout Field) -> Void) -> Case {
        var input = self
        for block in input.written.blocks.indices {
            for field in input.written.blocks[block].fields.indices {
                change(&input.written.blocks[block].fields[field])
            }
        }
        return input
    }
}

extension Read.Piece {
    var readable: Self {
        guard case .literal(let prefix, let bits, let index, let name, let value) = self else { return self }
        return .literal(prefix: prefix, bits: bits, index: index, name: name.readable, value: value.readable)
    }
}

extension Read.Text {
    var readable: Self {
        switch self {
        case .plain(let octets): String(validating: octets, as: UTF8.self) == nil ? .plain([0x61]) : self
        case .huffman: self
        }
    }
}
