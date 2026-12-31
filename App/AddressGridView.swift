// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// How each kind of host looks. Every kind has a symbol as well as a colour, so colour is never the
/// only way to tell them apart.
enum HostStyle {
    case listed, dhcpRange, free

    init(_ status: HostStatus) {
        switch status {
        case .listed: self = .listed
        case .dhcpRange: self = .dhcpRange
        case .free: self = .free
        }
    }

    var title: String {
        switch self {
        case .listed: "On your list"
        case .dhcpRange: "DHCP range"
        case .free: "Free (not scanned)"
        }
    }

    var symbol: String {
        switch self {
        case .listed: "tag.fill"
        case .dhcpRange: "arrow.triangle.2.circlepath"
        case .free: "circle.dashed"
        }
    }

    var fill: Color {
        switch self {
        case .listed: .blue
        case .dhcpRange: .orange.opacity(0.3)
        case .free: .green.opacity(0.18)
        }
    }

    var foreground: Color {
        self == .listed ? .white : .primary
    }
}

/// The subnet's 254 hosts, .1 to .254. Clicking a listed host selects its device; clicking any
/// other host starts a new device at that address.
struct AddressGridView: View {
    let plan: NetworkPlan
    @Binding var selection: Device.ID?
    let onAddAt: (IPv4Address) -> Void

    private let columns = Array(repeating: GridItem(.flexible(minimum: 30), spacing: 4), count: 16)

    var body: some View {
        let nextFree = plan.nextFree
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(plan.subnet.hosts, id: \.self) { address in
                    let status = plan.status(of: address)
                    HostCell(
                        number: plan.subnet.hostNumber(of: address) ?? 0,
                        address: address,
                        status: status,
                        isSelected: { if case .listed(let device) = status { device.id == selection } else { false } }(),
                        isNextFree: address == nextFree
                    ) {
                        if case .listed(let device) = status {
                            selection = device.id
                        } else {
                            onAddAt(address)
                        }
                    }
                }
            }
            .padding(2)
        }
    }
}

private struct HostCell: View {
    let number: Int
    let address: IPv4Address
    let status: HostStatus
    let isSelected: Bool
    let isNextFree: Bool
    let action: () -> Void

    private var style: HostStyle { HostStyle(status) }

    private var detail: String {
        switch status {
        case .listed(let device): device.name
        case .dhcpRange: "DHCP range"
        case .free: isNextFree ? "Next free address" : "Free, not scanned"
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(number)")
                    .font(.system(.callout, design: .rounded).weight(style == .listed ? .bold : .regular))
                    .monospacedDigit()
                Image(systemName: isNextFree ? "arrow.right.circle.fill" : style.symbol)
                    .font(.system(size: 8))
                    .opacity(style == .free && !isNextFree ? 0.45 : 0.9)
            }
            .foregroundStyle(style.foreground)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(style.fill, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isSelected ? Color.primary : isNextFree ? Color.green : .clear, lineWidth: 2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .help("\(address.description): \(detail)")
        .accessibilityLabel("\(address.description), \(detail)")
        .accessibilityHint(style == .listed ? "Selects the device" : "Adds a device at this address")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct LegendView: View {
    var body: some View {
        HStack(spacing: 16) {
            ForEach([HostStyle.listed, .dhcpRange, .free], id: \.self) { style in
                Label {
                    Text(style.title)
                } icon: {
                    Image(systemName: style.symbol)
                        .font(.system(size: 9))
                        .foregroundStyle(style.foreground)
                        .frame(width: 18, height: 18)
                        .background(style.fill, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            Label {
                Text("Next free")
            } icon: {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 9))
                    .frame(width: 18, height: 18)
                    .background(HostStyle.free.fill, in: RoundedRectangle(cornerRadius: 4))
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.green, lineWidth: 2) }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}
