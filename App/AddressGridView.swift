// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// How each kind of host looks. Every kind has a symbol as well as a colour, so colour is never the
/// only way to tell them apart. Anything that answered the last scan also gets the answering symbol.
enum HostStyle: CaseIterable {
    case listed, seen, unknown, dhcpRange, free, maybeInDHCPRange

    static let answeringSymbol = "dot.radiowaves.left.and.right"
    static let nextFreeSymbol = "arrow.right.circle.fill"
    static let reservedSymbol = "pin.fill"

    var title: String {
        switch self {
        case .listed: "On your list"
        case .seen: "Your device, not at its listed address"
        case .unknown: "Unknown device"
        case .dhcpRange: "DHCP range"
        case .free: "Free"
        case .maybeInDHCPRange: "Nothing seen, may be in DHCP range"
        }
    }

    var symbol: String {
        switch self {
        case .listed: "tag.fill"
        case .seen: "tag"
        case .unknown: "questionmark"
        case .dhcpRange: "arrow.triangle.2.circlepath"
        case .free: "circle.dashed"
        case .maybeInDHCPRange: "ellipsis"
        }
    }

    var fill: Color {
        switch self {
        case .listed: .blue
        case .seen: .purple.opacity(0.35)
        case .unknown: .pink.opacity(0.4)
        case .dhcpRange: .orange.opacity(0.3)
        case .free: .green.opacity(0.18)
        case .maybeInDHCPRange: .gray.opacity(0.18)
        }
    }

    var foreground: Color {
        self == .listed ? .white : .primary
    }
}

/// How one host is drawn and what clicking it does.
private struct Cell {
    let style: HostStyle
    let answering: Bool
    private(set) var detail: String
    /// A listed device inside the DHCP range that the router has been set to always give this address.
    var reserved = false

    init(_ status: HostStatus, isNextFree: Bool, scanned: Bool, inDHCPRange: Bool) {
        switch status {
        case .listed(let device, let presence):
            style = .listed
            reserved = inDHCPRange && device.reservedInRouter
            switch presence {
            case .notScanned:
                answering = false
                detail = device.name
            case .silent:
                answering = false
                detail = "\(device.name), didn’t answer the last scan"
            case .answering(let mac):
                answering = true
                detail = device.mac == nil || device.mac == mac
                    ? "\(device.name), answering"
                    : "\(device.name); answered as \(mac.description), a different MAC address"
            }
            if reserved { detail += ", reserved in the router" }
        case .seen(let device):
            style = .seen
            answering = true
            detail = "\(device.name) answered here, which isn’t its listed address"
        case .unknown(let mac, let inDHCPRange):
            style = inDHCPRange ? .dhcpRange : .unknown
            answering = true
            detail = "Unknown device \(mac.description)" + (inDHCPRange ? " in the DHCP range" : "")
        case .dhcpRange:
            style = .dhcpRange
            answering = false
            detail = scanned ? "DHCP range, not answering" : "DHCP range"
        case .free:
            style = .free
            answering = false
            detail = isNextFree ? "Next free address" : scanned ? "Free" : "Free, not scanned"
        case .maybeInDHCPRange:
            style = .maybeInDHCPRange
            answering = false
            detail = (scanned ? "Nothing seen here" : "Not scanned") + ". It may be in the router’s DHCP range."
        }
    }
}

/// The subnet's 254 hosts, .1 to .254. Clicking a host with a listed device selects it; clicking
/// an unknown device offers to add or link it; clicking any other host starts a new device there.
struct AddressGridView: View {
    let map: AddressMap
    @Binding var selection: Device.ID?
    let onAddAt: (IPv4Address) -> Void
    let onUnknown: (Sighting) -> Void

    private let columns = Array(repeating: GridItem(.flexible(minimum: 27), spacing: 4), count: 16)

    /// The host whose detail card is showing.
    @State private var shown: IPv4Address?
    @State private var hoverTask: Task<Void, Never>?

    /// Shows a host's card after the pointer rests on it, as a tooltip would. Once one card is open,
    /// moving to the next host shows its card straight away.
    private func hover(_ address: IPv4Address, _ inside: Bool) {
        hoverTask?.cancel()
        if inside {
            let delay: Duration = shown == nil ? .milliseconds(400) : .milliseconds(60)
            hoverTask = Task {
                try? await Task.sleep(for: delay)
                if !Task.isCancelled { shown = address }
            }
        } else {
            hoverTask = Task {
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled, shown == address { shown = nil }
            }
        }
    }

    var body: some View {
        let nextFree = map.nextFree
        let scanned = map.scan != nil
        let warnings = Dictionary(grouping: map.warnings, by: \.address)
        ScrollView {
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(map.plan.subnet.hosts, id: \.self) { address in
                    let status = map.status(of: address)
                    let device: Device? = switch status {
                    case .listed(let device, _), .seen(let device): device
                    default: nil
                    }
                    let isNextFree = address == nextFree
                    HostCell(
                        number: map.plan.subnet.hostNumber(of: address) ?? 0,
                        address: address,
                        cell: Cell(status, isNextFree: address == nextFree, scanned: scanned,
                                   inDHCPRange: map.plan.isInDHCPRange(address)),
                        isSelected: device != nil && device?.id == selection,
                        isNextFree: address == nextFree,
                        warnings: warnings[address] ?? [],
                        hint: device != nil ? "Selects the device"
                            : map.answering(address) != nil ? "Adds or links this device" : "Adds a device at this address",
                        showsDetail: Binding(get: { shown == address }, set: { if !$0, shown == address { shown = nil } }),
                        onHover: { hover(address, $0) },
                        detail: {
                            HostDetailView(
                                map: map, address: address, isNextFree: isNextFree, warnings: warnings[address] ?? [],
                                hint: device != nil ? "Click to select this device."
                                    : map.answering(address) != nil ? "Click to add this device to your list, or link it to one."
                                    : "Click to add a device at this address.")
                        }
                    ) {
                        hoverTask?.cancel()
                        shown = nil
                        if let device {
                            selection = device.id
                        } else if let mac = map.answering(address) {
                            onUnknown(Sighting(address: address, mac: mac))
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

private struct HostCell<Detail: View>: View {
    let number: Int
    let address: IPv4Address
    let cell: Cell
    let isSelected: Bool
    let isNextFree: Bool
    let warnings: [AddressWarning]
    let hint: String
    @Binding var showsDetail: Bool
    let onHover: (Bool) -> Void
    @ViewBuilder let detail: () -> Detail
    let action: () -> Void

    private var description: String {
        ([cell.detail] + warnings.map(\.title)).joined(separator: ". ")
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text("\(number)")
                    .font(.system(.callout, design: .rounded).weight(cell.style == .listed ? .bold : .regular))
                    .monospacedDigit()
                HStack(spacing: 2) {
                    Image(systemName: isNextFree ? HostStyle.nextFreeSymbol : cell.style.symbol)
                        .opacity(cell.style == .free && !isNextFree ? 0.45 : 0.9)
                    if cell.reserved {
                        Image(systemName: HostStyle.reservedSymbol)
                    }
                    if cell.answering {
                        Image(systemName: HostStyle.answeringSymbol)
                    }
                }
                .font(.system(size: 8, weight: .semibold))
            }
            .foregroundStyle(cell.style.foreground)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(cell.style.fill, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(isSelected ? Color.primary : isNextFree ? Color.green : .clear, lineWidth: 2)
            }
            .overlay(alignment: .topTrailing) {
                if !warnings.isEmpty {
                    WarningBadge().offset(x: 3, y: -3)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .onHover(perform: onHover)
        .popover(isPresented: $showsDetail, arrowEdge: .bottom, content: detail)
        .accessibilityLabel("\(address.description), \(description)")
        .accessibilityHint(hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Marks a grid cell or list row that has a warning.
struct WarningBadge: View {
    var body: some View {
        Image(systemName: WarningsView.symbol)
            .font(.system(size: 9, weight: .bold))
            // Multicolour gives the system's yellow warning triangle, whatever colour the text around it is.
            .symbolRenderingMode(.multicolor)
            .accessibilityHidden(true)
    }
}

struct LegendView: View {
    let scanned: Bool
    /// Without a DHCP range, nothing is free or in the range: those kinds give way to "may be in
    /// the DHCP range".
    var hasRange = true
    var hasWarnings = false
    var hasReserved = false

    private func shows(_ style: HostStyle) -> Bool {
        switch style {
        case .seen, .unknown: scanned
        case .dhcpRange, .free: hasRange
        case .maybeInDHCPRange: !hasRange
        case .listed: true
        }
    }

    var body: some View {
        // Wraps onto a second line in a narrow window rather than truncating.
        ViewThatFits {
            HStack(spacing: 14) { items }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 14) { styleItems }
                HStack(spacing: 14) { extraItems }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder private var items: some View {
        styleItems
        extraItems
    }

    @ViewBuilder private var styleItems: some View {
        ForEach(HostStyle.allCases, id: \.self) { style in
            if shows(style) {
                Label {
                    Text(style == .free && !scanned ? "Free (not scanned)" : style.title)
                } icon: {
                    swatch(style.symbol, style: style)
                }
            }
        }
    }

    @ViewBuilder private var extraItems: some View {
        if scanned {
            Label {
                Text("Answering")
            } icon: {
                Image(systemName: HostStyle.answeringSymbol).font(.system(size: 10, weight: .semibold))
                    .frame(width: 18, height: 18)
            }
        }
        if hasReserved {
            Label {
                Text("Reserved in router")
            } icon: {
                swatch(HostStyle.reservedSymbol, style: .listed)
            }
        }
        if hasWarnings {
            Label {
                Text("Warning")
            } icon: {
                WarningBadge().frame(width: 18, height: 18)
            }
        }
        if hasRange {
            Label {
                Text("Next free")
            } icon: {
                swatch(HostStyle.nextFreeSymbol, style: .free)
                    .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(.green, lineWidth: 2) }
            }
        }
    }

    private func swatch(_ symbol: String, style: HostStyle) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(style.foreground)
            .frame(width: 18, height: 18)
            .background(style.fill, in: RoundedRectangle(cornerRadius: 4))
    }
}
