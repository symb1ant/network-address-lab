// SPDX-License-Identifier: GPL-3.0-or-later
import SwiftUI

@main
struct NetworkAddressLabApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        // `Window`, not `WindowGroup`: the app has exactly one window.
        Window("Network Address Lab", id: "main") {
            ContentView(model: model)
        }
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandGroup(replacing: .importExport) {
                Button("Import Devices…") { model.fileRequest = .importDevices }
                    .keyboardShortcut("i", modifiers: [.command, .shift])
                    .disabled(model.plan == nil)
                Button("Export Devices…") { model.fileRequest = .exportDevices }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(model.plan == nil)
                Divider()
                Button("Reset Everything…") { model.fileRequest = .reset }
                    .disabled(model.plan == nil)
            }
        }
    }
}
