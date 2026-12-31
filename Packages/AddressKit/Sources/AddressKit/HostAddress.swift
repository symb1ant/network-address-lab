// SPDX-License-Identifier: GPL-3.0-or-later

/// Placeholder for the address logic: it only holds text and checks nothing.
/// Milestone 1 replaces it with a real IPv4 type.
public struct HostAddress: Hashable, Sendable {
    public let text: String

    public init(_ text: String) {
        self.text = text
    }
}
