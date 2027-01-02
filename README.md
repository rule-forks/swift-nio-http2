# swift-nio-http2

A fork of [apple/swift-nio-http2](https://github.com/apple/swift-nio-http2) 1.47.0: its API over rule.codes' packages. Not affiliated with apple.

The original is the work of apple, under the Apache 2.0 licence, and is available at the link above. Its code in this fork keeps that licence and its notice (`LICENSE-APACHE` and `NOTICE`). rule.codes' own code is under the AGPL 3.0 only, so the package as a whole is under the AGPL 3.0 (`LICENSE`), or under the [commercial licence](https://rule.codes/licence), which is not on sale yet.

It stands on [rule-forks/swift-nio](https://github.com/rule-forks/swift-nio). Its header compression, its frames and the rules of a connection, its streams and its messages are rule.codes'. What gives and takes frames in NIO's pipeline is Apple's code, as the list of kept parts says.

| Apple's name | What gives it here |
|---|---|
| `HPACKEncoder` | `Encoding` of rule.codes' [IETF RFC 7541](https://github.com/rule-codes/ietf-rfc-7541), which holds the table and writes into the `ByteBuffer` |
| `HPACKDecoder` | `Decoding` of the same package; its errors are given as Apple's |
| `IndexedHeaderTable` | `Table.Ring` of the same package |
| `HPACKHeaders`, `HPACKIndexing`, the errors | Apple's code, see below |
| the frames that `NIOHTTP2Handler` reads | `Frame.Reader.Cursor` of rule.codes' [IETF RFC 9113](https://github.com/rule-codes/ietf-rfc-9113), which gives the octets of DATA on as they arrive, as slices of the `ByteBuffer` received |
| the frames that `NIOHTTP2Handler` writes | `Frame.Writer` of the same package, which writes into the handler's `ByteBuffer`; the payload of DATA stays a buffer of its own |
| the rules of a connection and its streams: which frame may come when, settings, flow control, GOAWAY | `Connection.State` of the same package, behind the internal type `HTTP2ConnectionStateMachine` |
| the rules of a message: its fields, the order of its parts, its `content-length` | `Field.Section.Check` and `Message` of the same package; their errors are given as Apple's |
| `HTTP2ErrorCode`, `HTTP2SettingsParameter` | Apple's types; their numbers come from the same package |
| the rest of `NIOHTTP2` | Apple's code, see below |

This package declares version 27 for each Apple platform, because the packages below it do. A package that uses it on Apple's platforms must declare them too, or SwiftPM refuses the build:

```swift
platforms: [.macOS(.v27), .iOS(.v27), .tvOS(.v27), .watchOS(.v27), .visionOS(.v27)],
```

## Use it in place of the original

```swift
// The original
.package(url: "https://github.com/apple/swift-nio-http2", from: "1.47.0")
.product(name: "NIOHTTP2", package: "swift-nio-http2")

// This fork
.package(url: "https://github.com/rule-forks/swift-nio-http2", branch: "main")
.product(name: "NIOHTTP2", package: "swift-nio-http2")
```

The `package:` names stay.

## Beside a package that takes the originals

Where another dependency still takes an original, the root package also sets a mirror for it, for the address as that dependency writes it. swift-nio needs one too, since its types stand in this API, and so do swift-collections and swift-system, whose forks lie beneath that of swift-nio. Without those SwiftPM stops with "Couldn't check out revision".

```sh
swift package config set-mirror --original https://github.com/apple/swift-nio-http2 --mirror https://github.com/rule-forks/swift-nio-http2
swift package config set-mirror --original https://github.com/apple/swift-nio-http2.git --mirror https://github.com/rule-forks/swift-nio-http2
swift package config set-mirror --original https://github.com/apple/swift-nio --mirror https://github.com/rule-forks/swift-nio
swift package config set-mirror --original https://github.com/apple/swift-nio.git --mirror https://github.com/rule-forks/swift-nio
swift package config set-mirror --original https://github.com/apple/swift-collections --mirror https://github.com/rule-forks/swift-collections
swift package config set-mirror --original https://github.com/apple/swift-collections.git --mirror https://github.com/rule-forks/swift-collections
swift package config set-mirror --original https://github.com/apple/swift-system --mirror https://github.com/rule-forks/swift-system
swift package config set-mirror --original https://github.com/apple/swift-system.git --mirror https://github.com/rule-forks/swift-system
rm -rf .build Package.resolved
swift package resolve
```

## What differs from swift-nio-http2

Header compression follows RFC 7541 where Apple's differs. Apple's encoder writes the index 0 for an empty field name and leaves the name out, so the block cannot be read. Its encoder and decoder compare values as text and names with half of their bits, so they can send one field in the place of another. Its decoder counts a value that is not UTF-8 by its repaired text, so its table can lose step with the sender's.

After `maxDynamicTableLength` of an `HPACKDecoder` was lowered below the size of its table, a block that does not begin with a table size update is refused with `InvalidDynamicTableSize` (RFC 7541 4.2, RFC 9113 4.3.1). Apple's decoder shrinks the table by itself and reads on.

Frames follow RFC 9113 where Apple's differ. A wrong connection preface is refused at its first wrong octet, where Apple's waits for 24 octets. After a frame that ends the connection, that whole frame is passed over; Apple's reads the payload of some of these frames as if it were the next frames. A CONTINUATION frame over the maximum frame size is refused with FRAME_SIZE_ERROR, as every other frame is. The stream of a HEADERS or PUSH_PROMISE frame, the priority and the promised stream must stand in that frame and are judged there, where Apple's also takes them from the CONTINUATION frames that follow.

SETTINGS, PING and GOAWAY are always sent on stream 0, and a PRIORITY or RST_STREAM frame for stream 0 is not sent: the write fails with `UnableToSerializeFrame`. Apple's sends these frames as the caller wrote them, and the peer must then end the connection.

A connection follows RFC 9113 where Apple's differs. A request or DATA that is refused before it is sent uses no stream number and nothing of the window. Frames in flight after a reset are dropped, where Apple's ends the connection for some. A stream over a limit that the peer has not acknowledged yet is refused with REFUSED_STREAM.

A message follows RFC 9113 too. A value that begins or ends with a space or a tab, a `content-length` with a sign, a received status that is not three digits, and an informational response that ends the stream are malformed.

- compile `Tests/NIOHPACKTests/IntegerCodingTests.swift`: it tests only Apple's internal functions for the integers of RFC 7541 5.1, which are gone, with values up to 64 bits; rule.codes' integers end at 2147483647, and its own tests cover them

The test of equal input in `Tests/Same Input` gives both packages the same fields, table sizes and blocks. Each difference it finds comes from one of these causes:

- input `an empty field name written`: it is written as an empty string, where Apple's writes a block that cannot be read (RFC 7541 6.1, 6.2)
- input `a name that is equal but for more than the case of its letters`: two names are one only when their octets are, apart from the case of letters, where Apple's also takes `@` for a backtick and any character beyond ASCII for any other
- input `values of the same text in other octets`: a value is compared by its octets, where Apple's takes two Unicode spellings of one text for the same value (RFC 7541 1.3)
- input `a table size signalled twice`: two equal sizes are signalled once (RFC 7541 4.2)
- input `a missing update after the limit of the table was lowered`: the block is refused (RFC 7541 4.2)
- input `an integer in more octets than it needs`: an integer of more than six octets is refused (RFC 7541 5.1)
- input `octets that are not UTF-8 in the table`: an entry counts the octets that were sent (RFC 7541 4.1)
- input `octets after a connection error`: the frame that ended the connection is passed over as a whole (RFC 9113 5.4.1)
- input `a wrong preface in parts`: it is refused at its first wrong octet (RFC 9113 3.4)
- input `a CONTINUATION frame over the maximum size`: it is refused with FRAME_SIZE_ERROR (RFC 9113 4.2)
- input `what stands before a field block in several frames`: it is judged in its own frame (RFC 9113 6.2, 6.6)
- input `a frame of the connection written on a stream`: it is sent on stream 0 (RFC 9113 6.5, 6.7, 6.8)
- input `a PRIORITY or RST_STREAM frame written on stream 0`: it is not sent (RFC 9113 6.3, 6.4)
- input `another message`: a block that both refuse is reported with another error

## What is kept from swift-nio-http2 1.47.0

- `Sources/NIOHPACK/HPACKHeader.swift`: Apple's header list type and `HPACKIndexing`, which users of the API hold
- `Sources/NIOHPACK/HPACKErrors.swift` and `Sources/NIOHPACK/HuffmanDecodeError.swift`: the names of Apple's errors
- `Sources/NIOHTTP2/HTTP2Frame.swift`, `Sources/NIOHTTP2/HTTP2PingData.swift`, `Sources/NIOHTTP2/HTTP2StreamID.swift` and `Sources/NIOHTTP2/HTTP2Setting.swift`: Apple's types of a frame, the octets of a PING, a stream's number and a setting, which users of the API hold
- `Sources/NIOHTTP2/HTTP2ErrorCode.swift` and `Sources/NIOHTTP2/HTTP2Settings.swift`: Apple's types of an error code and a setting's name, which users of the API hold; the numbers are rule.codes'
- `Sources/NIOHTTP2/HTTP2ExtensionFrames.swift`: the payload of ALTSVC (RFC 7838) and ORIGIN (RFC 8336) frames, for which rule.codes has no package; the code is Apple's in another form
- `Sources/NIOHTTP2/StreamMap.swift`: a table of values that stays sorted by stream, in which the buffer of outbound DATA finds all streams after a given one; rule.codes has no table that stays sorted by its key. The code is Apple's in another form
- `Sources/NIOHTTP2/HTTP2ChannelHandler.swift`, `Sources/NIOHTTP2/HTTP2PipelineHelpers.swift`, `Sources/NIOHTTP2/HTTP2UserEvents.swift`, `Sources/NIOHTTP2/InboundEventBuffer.swift` and `Sources/NIOHTTP2/NIOHTTP2FrameDelegate.swift`: how NIO's pipeline gives and takes frames and events, which is NIO's own API
- `Sources/NIOHTTP2/HTTP2ChannelHandler+InboundStreamMultiplexer.swift`, `Sources/NIOHTTP2/HTTP2ChannelHandler+InlineStreamMultiplexer.swift`, `Sources/NIOHTTP2/HTTP2CommonInboundStreamMultiplexer.swift`, `Sources/NIOHTTP2/HTTP2StreamMultiplexer.swift`, `Sources/NIOHTTP2/HTTP2StreamChannel+OutboundStreamMultiplexer.swift`, `Sources/NIOHTTP2/HTTP2StreamChannel.swift`, `Sources/NIOHTTP2/MultiplexerAbstractChannel.swift`, `Sources/NIOHTTP2/StreamChannelList.swift` and `Sources/NIOHTTP2/HTTP2StreamDelegate.swift`: a NIO `Channel` for each stream and the handlers that share a connection among them; rule.codes' streams are no NIO channels
- `Sources/NIOHTTP2/Frame Buffers/ConcurrentStreamBuffer.swift`, `Sources/NIOHTTP2/Frame Buffers/ControlFrameBuffer.swift`, `Sources/NIOHTTP2/Frame Buffers/OutboundFlowControlBuffer.swift` and `Sources/NIOHTTP2/Frame Buffers/OutboundFrameBuffer.swift`: which outbound frame waits, with the promise of its write; rule.codes' `Connection` holds no promises of NIO
- `Sources/NIOHTTP2/StreamChannelFlowController.swift` and `Sources/NIOHTTP2/WatermarkedFlowController.swift`: when a channel is writable, by NIO's high and low marks
- `Sources/NIOHTTP2/InboundWindowManager.swift`: when a WINDOW_UPDATE is sent, which RFC 9113 leaves to the receiver, and rule.codes' `Connection` to its caller
- `Sources/NIOHTTP2/HTTP2ToHTTP1Codec.swift` and `Sources/NIOHTTP2/HTTP2Stream.swift`: the change between header blocks and NIO's types of HTTP/1, which rule.codes does not hold
- `Sources/NIOHTTP2/NIOHTTP2ServerConnectionManagementHandler.swift`, `Sources/NIOHTTP2/NIOHTTP2ServerConnectionManagementHandler+StateMachine.swift` and `Sources/NIOHTTP2/Timer.swift`: when a server closes an idle or old connection, which is NIO's configuration over NIO's event loop
- `Sources/NIOHTTP2/DOSHeuristics.swift` and `Sources/NIOHTTP2/GlitchesMonitor.swift`: NIO's configuration against floods, as are the limits on header lists and CONTINUATION frames. It counts events over a sliding window; rule.codes' `throttle` gives places back one by one, which Apple's tests refuse, and its `Connection` counts other kinds of frame, over fixed periods
- `Sources/NIOHTTP2/HTTP2Error.swift`, `Sources/NIOHTTP2/Error+Any.swift`, `Sources/NIOHTTP2/NIOHTTP2StreamState.swift`, `Sources/NIOHTTP2/HTTP2ConnectionStateChange.swift` and `Sources/NIOHTTP2/StateMachineResult.swift`: the names of Apple's errors, of its stream states and of what its handler is told
- `Sources/NIOHTTP2/UnsafeTransfer.swift`: a box that Apple's handlers use to pass a value between closures of one event loop
- `Sources/NIOHTTP2/Docs.docc`: Apple's articles on the API
- `Sources/NIOHTTP2Server`: Apple's example server
- `Sources/NIOHTTP2PerformanceTester`: Apple's load for measuring speed

## Notice

The sources that come from apple/swift-nio-http2 stay under the Apache License 2.0 (`LICENSE-APACHE`, `NOTICE`). What rule.codes wrote is under the AGPL 3.0 only (`LICENSE`) or the commercial licence (`LICENSE-COMMERCIAL.md`).

---

The original's README follows.

# SwiftNIO HTTP/2

This project contains HTTP/2 support for Swift projects using [SwiftNIO](https://github.com/apple/swift-nio). To get started, check the [API docs](https://swiftpackageindex.com/apple/swift-nio-http2/main/documentation/niohttp2).

## Building

`swift-nio-http2` is a SwiftPM project and can be built and tested very simply:

```bash
$ swift build
$ swift test
```

## Versions

Just like the rest of the SwiftNIO family, swift-nio-http2 follows [SemVer 2.0.0](https://semver.org/#semantic-versioning-200) with a separate document
declaring [SwiftNIO's Public API](https://github.com/apple/swift-nio/blob/main/docs/public-api.md).

### `swift-nio-http2` 1.x

`swift-nio-http2` versions 1.x are a pure-Swift implementation of the HTTP/2 protocol for SwiftNIO. It's part of the SwiftNIO 2 family of repositories and does not have any dependencies besides [`swift-nio`](https://github.com/apple/swift-nio) and Swift 5. As the latest version, it lives on the [`main`](https://github.com/apple/swift-nio-http2) branch.

To depend on `swift-nio-http2`, put the following in the `dependencies` of your `Package.swift`:

    .package(url: "https://github.com/apple/swift-nio-http2.git", from: "1.19.2"),

The minimum Swift version supported for SwiftNIO HTTP/2 releases are detailed below:

SwiftNIO HTTP/2     | Minimum Swift Version
--------------------|----------------------
`1.0.0 ..< 1.18.0`  | 5.0
`1.18.0 ..< 1.21.0` | 5.2
`1.21.0 ..< 1.23.0` | 5.4
`1.24.0 ..< 1.27.0` | 5.5.2
`1.27.0 ..< 1.29.0` | 5.6
`1.29.0 ..< 1.31.0` | 5.7
`1.31.0 ..< 1.37.0` | 5.8
`1.37.0 ..< 1.39.0` | 5.9
`1.39.0 ..< 1.43.0` | 6.0
`1.43.0 ..< 1.47.0` | 6.1
`1.47.0 ..<`        | 6.2

### `swift-nio-http2` 0.x

The legacy `swift-nio-http` 0.x is part of the SwiftNIO 1 family of repositories and works on Swift 4.1 and newer but requires [nghttp2](https://nghttp2.org) to be installed on your system. The source code can be found on the [`nghttp2-support-branch`](https://github.com/apple/swift-nio-http2/tree/nghttp2-support-branch).

## Developing SwiftNIO HTTP/2

For the most part, SwiftNIO development is as straightforward as any other SwiftPM project. With that said, we do have a few processes that are worth understanding before you contribute. For details, please see [`CONTRIBUTING.md`](/CONTRIBUTING.md) in this repository.
