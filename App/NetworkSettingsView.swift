// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The network and its DHCP range: shown in the window on first launch, and as a sheet later.
struct NetworkSettingsView: View {
    let model: AppModel
    /// The current plan, or nil on first launch.
    let plan: NetworkPlan?
    let onDone: () -> Void

    @State private var subnetText = ""
    @State private var firstText = ""
    @State private var lastText = ""
    @State private var saveError: String?

    private var parsed: (subnet: Subnet, range: DHCPRange)? { try? parse() }

    private func parse() throws -> (subnet: Subnet, range: DHCPRange) {
        let subnet = try Subnet(subnetText)
        let range = try DHCPRange(first: subnet.parseHost(firstText), last: subnet.parseHost(lastText))
        // Checks the range against the subnet the same way saving will.
        _ = try NetworkPlan(subnet: subnet, dhcpRange: range)
        return (subnet, range)
    }

    private var problem: String? {
        guard !subnetText.isEmpty, !firstText.isEmpty, !lastText.isEmpty else { return nil }
        do { _ = try parse(); return nil } catch { return error.localizedDescription }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if plan == nil {
                Text("Network Address Lab").font(.largeTitle.bold())
                Text("Enter your network and the range of addresses your router hands out by itself (its DHCP range). "
                    + "You can find both in your router’s settings.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Network Settings").font(.headline)
            }
            Form {
                TextField("Network", text: $subnetText, prompt: Text("192.0.2.0/24"))
                TextField("DHCP range from", text: $firstText, prompt: Text("100"))
                TextField("to", text: $lastText, prompt: Text("199"))
            }
            .formStyle(.columns)
            Text("Only /24 networks are supported for now. For the range, type a full address or just its last number.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let message = saveError ?? problem {
                Text(message).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if plan != nil {
                    Button("Reset Everything…") {
                        onDone()
                        model.fileRequest = .reset
                    }
                    .help("Delete your list, network settings and last scan, and start again")
                }
                Spacer()
                if plan != nil {
                    Button("Cancel", role: .cancel, action: onDone)
                        .keyboardShortcut(.cancelAction)
                }
                Button(plan == nil ? "Continue" : "Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(parsed == nil)
            }
        }
        .padding(24)
        .onAppear {
            guard let plan else { return }
            subnetText = plan.subnet.description
            firstText = plan.dhcpRange.first.description
            lastText = plan.dhcpRange.last.description
        }
        .onChange(of: [subnetText, firstText, lastText]) { saveError = nil }
    }

    private func save() {
        do {
            let (subnet, range) = try parse()
            try model.setNetwork(subnet: subnet, dhcpRange: range)
            onDone()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
