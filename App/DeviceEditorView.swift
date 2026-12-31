// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// Adds or edits one device. Every problem is listed as the user types, and Save waits until there
/// are none.
struct DeviceEditorView: View {
    let model: AppModel
    let plan: NetworkPlan
    let request: EditorRequest
    let onSaved: (Device.ID) -> Void
    let onCancel: () -> Void

    @State private var name = ""
    @State private var addressText = ""
    @State private var macText = ""
    @State private var notes = ""
    @State private var reserved = false
    @State private var saveError: String?

    private var existing: Device? {
        if case .edit(let device) = request { device } else { nil }
    }

    /// The device as typed, or the problems that stop it being saved.
    private var draft: (device: Device, problems: [String]) {
        var problems: [String] = []
        var address: IPv4Address?
        if !addressText.trimmingCharacters(in: .whitespaces).isEmpty {
            do { address = try plan.subnet.parseHost(addressText) } catch { problems.append(error.localizedDescription) }
        }
        var mac: MACAddress?
        if !macText.trimmingCharacters(in: .whitespaces).isEmpty {
            mac = MACAddress(macText)
            if mac == nil { problems.append(PlanError.invalidMAC(macText).localizedDescription) }
        }
        // The mark only means something inside the DHCP range, so it isn't kept for an address outside
        // it. With no range it is kept as it was.
        let device = Device(id: existing?.id ?? UUID(), name: name, address: address, mac: mac, notes: notes,
                            reservedInRouter: plan.keepsReservedMark(reserved, at: address))
        // Don't ask for an address or MAC when one was typed but can't be read: that is already listed.
        let planProblems = plan.problems(with: device).filter { problems.isEmpty || $0 != .noAddressOrMAC }
        return (device, problems + planProblems.map { $0.localizedDescription })
    }

    var body: some View {
        let draft = draft
        VStack(alignment: .leading, spacing: 16) {
            Text(existing == nil ? "Add Device" : "Edit Device").font(.headline)
            Form {
                TextField("Name", text: $name, prompt: Text("Living room speaker"))
                TextField("Address", text: $addressText, prompt: Text("\(plan.subnet.hostPrefix)20, or just 20"))
                TextField("MAC address", text: $macText, prompt: Text("00:00:5e:00:53:01"))
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(2...5)
            }
            .formStyle(.columns)
            if let address = draft.device.address, plan.isInDHCPRange(address) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Reserved in the router", isOn: $reserved)
                    if reserved {
                        Text("The router has been set to always give this device \(address.description), so it won’t be warned about.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        Label("This address is inside the DHCP range, so the router may hand it to another device. "
                            + "If you’ve reserved it for this device in the router, turn on Reserved.",
                              systemImage: "exclamationmark.triangle")
                            .font(.callout)
                            .foregroundStyle(.orange)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if !draft.problems.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(draft.problems, id: \.self) { Text($0) }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if let saveError {
                Text(saveError).font(.callout).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draft.problems.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 440)
        .onAppear(perform: fill)
    }

    private func fill() {
        switch request {
        case .new(let address, let mac):
            addressText = address?.description ?? ""
            macText = mac?.description ?? ""
        case .edit(let device):
            name = device.name
            addressText = device.address?.description ?? ""
            macText = device.mac?.description ?? ""
            notes = device.notes
            reserved = device.reservedInRouter
        }
    }

    /// Reads the fields when Save is pressed, not when the button was drawn: pressing Return can run
    /// an action captured as soon as the button was enabled, which saved only the first letter typed.
    private func save() {
        let draft = draft
        guard draft.problems.isEmpty else { return }
        let device = draft.device
        do {
            if existing == nil { try model.add(device) } else { try model.update(device) }
            onSaved(device.id)
        } catch {
            saveError = error.localizedDescription
        }
    }
}
