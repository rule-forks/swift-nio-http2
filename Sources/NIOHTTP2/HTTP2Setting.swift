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

public struct HTTP2Setting: Sendable {
    public var parameter: HTTP2SettingsParameter

    internal var _value: UInt32

    public init(parameter: HTTP2SettingsParameter, value: Int) {
        self.parameter = parameter
        self._value = UInt32(value)
    }
}

extension HTTP2Setting: Equatable {
    public static func == (lhs: HTTP2Setting, rhs: HTTP2Setting) -> Bool {
        lhs.parameter == rhs.parameter && lhs._value == rhs._value
    }
}

extension HTTP2Setting: Hashable {
    public func hash(into hasher: inout Hasher) {
        hasher.combine(self.parameter)
        hasher.combine(self._value)
    }
}

extension HTTP2Setting {

    public var value: Int {
        get {
            Int(self._value)
        }
        set {
            self._value = UInt32(newValue)
        }
    }
}

extension HTTP2Setting {

    init(_ setting: IETF.RFC.`9113`.Setting) {
        self.init(parameter: HTTP2SettingsParameter(setting.identifier), value: Int(setting.value))
    }
}
