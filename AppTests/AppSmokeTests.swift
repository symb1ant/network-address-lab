// SPDX-License-Identifier: GPL-3.0-or-later
import Testing
@testable import NetworkAddressLab

@MainActor
struct AppSmokeTests {
    @Test func contentViewBuilds() {
        _ = ContentView().body
    }
}
