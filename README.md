# swift-nio-http2

A fork of [apple/swift-nio-http2](https://github.com/apple/swift-nio-http2) 1.47.0: its API over rule.codes' packages. Not affiliated with apple.

The original is the work of apple, under the Apache 2.0 licence, and is available at the link above. Its code in this fork keeps that licence and its notice (`LICENSE-APACHE` and `NOTICE`). rule.codes' own code is under the AGPL 3.0 only, so the package as a whole is under the AGPL 3.0 (`LICENSE`), or under the [commercial licence](https://rule.codes/licence), which is not on sale yet.

This fork is in preparation. It stands on [rule-forks/swift-nio](https://github.com/rule-forks/swift-nio), and its header compression is rule.codes'. Its frames and connection rules are still Apple's code, as the list below says, and rule.codes' [IETF RFC 9113](https://github.com/rule-codes/ietf-rfc-9113) takes their place step by step.

| Apple's name | What gives it here |
|---|---|
| `HPACKEncoder` | `Encoding` of rule.codes' [IETF RFC 7541](https://github.com/rule-codes/ietf-rfc-7541), which holds the table and writes into the `ByteBuffer` |
| `HPACKDecoder` | `Decoding` of the same package; its errors are given as Apple's |
| `IndexedHeaderTable` | `Table.Ring` of the same package |
| `HPACKHeaders`, `HPACKIndexing`, the errors | Apple's code, see below |
| `NIOHTTP2` | Apple's code, see below |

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

The `package:` names stay. Where another dependency still takes an original, the root package also sets a mirror, for the address as that dependency writes it. swift-nio needs one too, since its types stand in this API:

```sh
swift package config set-mirror --original https://github.com/apple/swift-nio-http2 --mirror https://github.com/rule-forks/swift-nio-http2
swift package config set-mirror --original https://github.com/apple/swift-nio-http2.git --mirror https://github.com/rule-forks/swift-nio-http2
swift package config set-mirror --original https://github.com/apple/swift-nio --mirror https://github.com/rule-forks/swift-nio
swift package config set-mirror --original https://github.com/apple/swift-nio.git --mirror https://github.com/rule-forks/swift-nio
```

## What differs from swift-nio-http2

Header compression follows RFC 7541 where Apple's differs. Apple's encoder writes the index 0 for an empty field name and leaves the name out, so the block cannot be read. Its encoder and decoder compare values as text and names with half of their bits, so they can send one field in the place of another. Its decoder counts a value that is not UTF-8 by its repaired text, so its table can lose step with the sender's.

After `maxDynamicTableLength` of an `HPACKDecoder` was lowered below the size of its table, a block that does not begin with a table size update is refused with `InvalidDynamicTableSize` (RFC 7541 4.2, RFC 9113 4.3.1). Apple's decoder shrinks the table by itself and reads on.

- compile `Tests/NIOHPACKTests/IntegerCodingTests.swift`: it tests only Apple's internal functions for the integers of RFC 7541 5.1, which are gone, with values up to 64 bits; rule.codes' integers end at 2147483647, and its own tests cover them

The test of equal input in `Tests/Same Input` gives both packages the same fields, table sizes and blocks. Each difference it finds comes from one of these causes:

- input `an empty field name written`: it is written as an empty string, where Apple's writes a block that cannot be read (RFC 7541 6.1, 6.2)
- input `a name that is equal but for more than the case of its letters`: two names are one only when their octets are, apart from the case of letters, where Apple's also takes `@` for a backtick and any character beyond ASCII for any other
- input `values of the same text in other octets`: a value is compared by its octets, where Apple's takes two Unicode spellings of one text for the same value (RFC 7541 1.3)
- input `a table size signalled twice`: two equal sizes are signalled once (RFC 7541 4.2)
- input `a missing update after the limit of the table was lowered`: the block is refused (RFC 7541 4.2)
- input `an integer in more octets than it needs`: an integer of more than six octets is refused (RFC 7541 5.1)
- input `octets that are not UTF-8 in the table`: an entry counts the octets that were sent (RFC 7541 4.1)
- input `another message`: a block that both refuse is reported with another error

## What is kept from swift-nio-http2 1.47.0

- `Sources/NIOHPACK/HPACKHeader.swift`: Apple's header list type and `HPACKIndexing`, which users of the API hold
- `Sources/NIOHPACK/HPACKErrors.swift`: the names of Apple's errors
- `Sources/NIOHTTP2`: the frames, stream states and flow control, until `ietf-rfc-9113` reads a frame in parts and gives the rules of a connection without sending by itself; and NIO's handlers, stream channels and pipeline helpers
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

