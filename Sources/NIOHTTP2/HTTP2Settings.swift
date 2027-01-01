// ===----------------------------------------------------------------------===//
//
// This source file is part of the SwiftNIO open source project
//
// Copyright (c) 2017-2018 Apple Inc. and the SwiftNIO project authors
// Licensed under Apache License v2.0
//
// See LICENSE.txt for license information
// See CONTRIBUTORS.txt for the list of SwiftNIO project authors
//
// SPDX-License-Identifier: Apache-2.0
//
// ===----------------------------------------------------------------------===//

// Changed by rule.codes.

import IETF_RFC
import IETF_RFC_9113
import NIOCore

public typealias HTTP2Settings = [HTTP2Setting]

public struct HTTP2SettingsParameter: Sendable {
    internal let networkRepresentation: UInt16

    public init(extensionSetting: Int) {
        self.networkRepresentation = UInt16(extensionSetting)
    }

    internal init(fromNetwork value: Int32) {
        self.networkRepresentation = UInt16(value)
    }

    internal init(fromPayload value: UInt16) {
        self.networkRepresentation = value
    }
}

extension HTTP2SettingsParameter: Equatable {}

extension HTTP2SettingsParameter: Hashable {}

extension HTTP2SettingsParameter {

    public static let headerTableSize = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.headerTableSize)

    public static let enablePush = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.enablePush)

    public static let maxConcurrentStreams = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.maximumConcurrentStreams)

    public static let initialWindowSize = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.initialWindowSize)

    public static let maxFrameSize = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.maximumFrameSize)

    public static let maxHeaderListSize = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.maximumHeaderListSize)

    public static let enableConnectProtocol = HTTP2SettingsParameter(IETF.RFC.`9113`.Setting.Identifier.enableConnectProtocol)
}
