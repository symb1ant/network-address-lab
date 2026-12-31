// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Testing

@Test func hostAddressKeepsItsText() {
    #expect(HostAddress("192.0.2.1").text == "192.0.2.1")
}
