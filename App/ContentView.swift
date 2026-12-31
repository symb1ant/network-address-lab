// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// Placeholder. Milestone 1 replaces this with the device list and address grid.
struct ContentView: View {
    private let example = HostAddress("192.0.2.1")

    var body: some View {
        VStack(spacing: 8) {
            Text("Network Address Lab")
                .font(.title)
            Text("Nothing here yet. Example address: \(example.text)")
                .foregroundStyle(.secondary)
        }
        .frame(minWidth: 480, maxWidth: .infinity, minHeight: 320, maxHeight: .infinity)
    }
}
