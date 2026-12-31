// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The warnings under the scan banner, each with what can be done about it. Collapsible, so a
/// long list doesn't crowd out the grid.
struct WarningsView: View {
    let map: AddressMap
    let onSelect: (Device) -> Void
    let onEdit: (Device) -> Void
    /// Saves a corrected device. Returns an error message if it couldn't be saved.
    let onFix: (Device) -> String?

    @State private var expanded = true
    @State private var fixError: String?

    static let symbol = "exclamationmark.triangle.fill"

    var body: some View {
        let warnings = map.warnings
        if !warnings.isEmpty {
            DisclosureGroup(isExpanded: $expanded) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(warnings) { warning in
                            row(warning)
                        }
                        if let fixError {
                            Text(fixError).font(.callout).foregroundStyle(.red)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 150)
            } label: {
                Label(warnings.count == 1 ? "1 warning" : "\(warnings.count) warnings", systemImage: Self.symbol)
                    .foregroundStyle(.orange)
                    .font(.callout.weight(.semibold))
            }
            .padding(10)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func row(_ warning: AddressWarning) -> some View {
        let text = VStack(alignment: .leading, spacing: 2) {
            Text(warning.title).fontWeight(.medium)
            Text(warning.message)
                .foregroundStyle(.secondary)
                .lineLimit(3)
        }
        .font(.callout)
        let buttons = HStack(spacing: 6) {
            ForEach(quickFixes(for: warning)) { fix in
                Button(fix.label) { fixError = onFix(fix.device) }
                    .help(fix.help)
            }
            Button("Edit…") { onEdit(warning.device) }
        }
        .fixedSize()
        // Buttons beside the message when there's room, under it when the window is narrow, so the
        // buttons never set the window's smallest width.
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                text.frame(minWidth: 260, alignment: .leading)
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 6) {
                text.frame(maxWidth: .infinity, alignment: .leading)
                buttons
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { onSelect(warning.device) }
    }

    private struct QuickFix: Identifiable {
        let label: String
        let help: String
        let device: Device
        var id: String { label }
    }

    /// The one-click corrections for a warning, where there are obvious ones.
    private func quickFixes(for warning: AddressWarning) -> [QuickFix] {
        let device = warning.device
        switch warning {
        case .inDHCPRange(_, let address):
            var reserved = device
            reserved.reservedInRouter = true
            var fixes = [QuickFix(label: "Mark as Reserved",
                                  help: "Say that the router has been set to always give \(device.name) \(address)",
                                  device: reserved)]
            if let free = map.nextFree {
                var moved = device
                moved.address = free
                fixes.append(QuickFix(label: "Move to \(free)",
                                      help: "Change \(device.name)’s listed address from \(address) to the next free address, \(free)",
                                      device: moved))
            }
            return fixes
        case .moved(_, _, let addresses):
            guard addresses.count == 1, let address = addresses.first, map.plan.device(at: address) == nil else { return [] }
            var moved = device
            moved.address = address
            moved.reservedInRouter = map.plan.keepsReservedMark(device.reservedInRouter, at: address)
            return [QuickFix(label: "Use \(address)", help: "Change \(device.name)’s listed address to \(address), where it answered",
                             device: moved)]
        case .wrongMAC:
            // Either the MAC on the list is wrong or another device has taken the address: the user
            // has to say which, in the editor.
            return []
        }
    }
}
