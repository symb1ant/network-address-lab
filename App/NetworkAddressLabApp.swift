// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct NetworkAddressLabApp: App {
    var body: some Scene {
        // `Window`, not `WindowGroup`: the app has exactly one window.
        Window("Network Address Lab", id: "main") {
            ContentView()
        }
        .defaultSize(width: 900, height: 600)
    }
}
