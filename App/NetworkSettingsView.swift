// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AddressScan
import AppKit
import SwiftUI

/// The network and its DHCP range: shown in the window on first launch, filled in from the Mac's own
/// connection, and as a sheet later. The range can be left empty: a Mac can't find it out, and the
/// user may not know it yet.
struct NetworkSettingsView: View {
    let model: AppModel
    /// The current plan, or nil on first launch.
    let plan: NetworkPlan?
    let onDone: () -> Void

    @State private var subnetText = ""
    @State private var firstText = ""
    @State private var lastText = ""
    @State private var chosen: NetworkSuggestion.ID?
    @State private var saveError: String?

    private var isSetup: Bool { plan == nil }
    private var suggestions: [NetworkSuggestion] { model.networkSuggestions }
    private var suggestion: NetworkSuggestion? {
        suggestions.first { $0.id == chosen } ?? suggestions.first
    }

    private var parsed: (subnet: Subnet, range: DHCPRange?)? { try? parse() }

    /// Both range fields empty means the range isn't known; only one filled in is a mistake.
    private func parse() throws -> (subnet: Subnet, range: DHCPRange?) {
        let subnet = try Subnet(subnetText)
        let first = firstText.trimmingCharacters(in: .whitespaces)
        let last = lastText.trimmingCharacters(in: .whitespaces)
        let range: DHCPRange?
        switch (first.isEmpty, last.isEmpty) {
        case (true, true): range = nil
        case (false, false): range = try DHCPRange(first: subnet.parseHost(first), last: subnet.parseHost(last))
        default: throw PlanError.rangeIncomplete
        }
        // Checks the range against the subnet the same way saving will.
        _ = try NetworkPlan(subnet: subnet, dhcpRange: range)
        return (subnet, range)
    }

    private var problem: String? {
        guard !subnetText.isEmpty else { return nil }
        do { _ = try parse(); return nil } catch { return error.localizedDescription }
    }

    /// The router for the network typed in, if the Mac is on it.
    private var router: IPv4Address? {
        (try? Subnet(subnetText)).flatMap(model.router(on:))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if isSetup {
                Text("Network Address Lab").font(.largeTitle.bold())
                found
            } else {
                Text("Network Settings").font(.headline)
            }
            Form {
                TextField("Network", text: $subnetText, prompt: Text("192.0.2.0/24"))
                TextField("DHCP range from", text: $firstText, prompt: Text("100"))
                TextField("to", text: $lastText, prompt: Text("199"))
            }
            .formStyle(.columns)
            VStack(alignment: .leading, spacing: 8) {
                Text("The router gives the addresses in its DHCP range to devices automatically. Look for “DHCP” or "
                    + "“address pool” in its settings. Type a full address or just its last number"
                    + (isSetup ? "." : ", or clear both to say you don’t know the range yet."))
                if let router, let url = URL(string: "http://\(router.description)") {
                    Button("Open Router Page") { NSWorkspace.shared.open(url) }
                        .help("Open \(url.absoluteString) in your browser")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            if let message = saveError ?? problem {
                Text(message).font(.callout).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if isSetup {
                Label("macOS will ask to let the app find devices on your local network. Click Allow.",
                      systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(24)
        .onAppear {
            // Looked up afresh for the router's page: the connection may have changed since launch.
            // This only reads the Mac's own settings.
            if !isSetup { model.findNetworks() }
            fill()
        }
        .onChange(of: suggestions) { fill() }
        .onChange(of: [subnetText, firstText, lastText]) { saveError = nil }
    }

    /// What the Mac says about its network, on first launch.
    @ViewBuilder private var found: some View {
        if let suggestion {
            VStack(alignment: .leading, spacing: 8) {
                if suggestions.count > 1 {
                    Picker("Connection", selection: Binding(get: { suggestion.id }, set: choose)) {
                        ForEach(suggestions) { option in
                            Text("\(option.subnet.description) on \(option.interface)").tag(option.id)
                        }
                    }
                    .fixedSize()
                }
                Text("Your network: \(suggestion.subnet.description)").font(.title3.bold())
                Text(Self.explanation(of: suggestion))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("This Mac isn’t connected to a network. Connect it and try again, or type your network below.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try Again") { model.findNetworks() }
            }
        }
    }

    static func explanation(of suggestion: NetworkSuggestion) -> String {
        let prefix = suggestion.subnet.hostPrefix
        let mac = "This Mac is \(suggestion.address.description) on it, on \(suggestion.interface)."
        return switch suggestion.prefixLength {
        case ..<Subnet.prefixLength:
            "\(mac) Its network is a /\(suggestion.prefixLength), bigger than this app can show yet, so this is "
                + "only the part the Mac is in: \(prefix)1 to \(prefix)254."
        case Subnet.prefixLength:
            "\(mac) That covers every address from \(prefix)1 to \(prefix)254, which is how most home networks are set up."
        default:
            "\(mac) Its network is a /\(suggestion.prefixLength), smaller than a /24, so some of the addresses "
                + "from \(prefix)1 to \(prefix)254 aren’t on it."
        }
    }

    private var buttons: some View {
        HStack {
            if !isSetup {
                Button("Reset Everything…") {
                    onDone()
                    model.fileRequest = .reset
                }
                .help("Delete your list, network settings and last scan, and start again")
            }
            Spacer()
            if isSetup {
                Button("I Don’t Know the Range Yet") { save(withRange: false) }
                    .disabled((try? Subnet(subnetText)) == nil)
                    .help("Carry on without the DHCP range. No address is called free until you add it in Network Settings.")
                Button("Continue") { save(withRange: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(parsed?.range == nil)
            } else {
                Button("Cancel", role: .cancel, action: onDone)
                    .keyboardShortcut(.cancelAction)
                Button("Save") { save(withRange: true) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(parsed == nil)
            }
        }
    }

    private func choose(_ id: NetworkSuggestion.ID) {
        chosen = id
        if let suggestion { subnetText = suggestion.subnet.description }
    }

    private func fill() {
        if let plan {
            guard subnetText.isEmpty else { return }
            subnetText = plan.subnet.description
            firstText = plan.dhcpRange?.first.description ?? ""
            lastText = plan.dhcpRange?.last.description ?? ""
        } else if subnetText.isEmpty, let suggestion {
            subnetText = suggestion.subnet.description
        }
    }

    private func save(withRange: Bool) {
        do {
            if withRange {
                let (subnet, range) = try parse()
                try model.setNetwork(subnet: subnet, dhcpRange: range)
            } else {
                try model.setNetwork(subnet: Subnet(subnetText), dhcpRange: nil)
            }
            onDone()
        } catch {
            saveError = error.localizedDescription
        }
    }
}
