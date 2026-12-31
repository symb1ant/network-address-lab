// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI

/// The card shown when the pointer rests on a host in the grid: what the address is used for, as a
/// readable list, in place of a tooltip.
struct HostDetailView: View {
    let map: AddressMap
    let address: IPv4Address
    let isNextFree: Bool
    let warnings: [AddressWarning]
    let hint: String

    private struct Line: Identifiable {
        let symbol: String
        var tint: Color = .secondary
        let title: String
        var detail: String?
        var monospaced = false
        var id: String { symbol + title }
    }

    private var status: HostStatus { map.status(of: address) }
    private var inDHCPRange: Bool { map.plan.isInDHCPRange(address) }

    private var heading: (title: String, symbol: String, style: HostStyle) {
        switch status {
        case .listed(let device, _): (device.name, HostStyle.listed.symbol, .listed)
        case .seen(let device): (device.name, HostStyle.seen.symbol, .seen)
        case .unknown(_, let inRange): ("Unknown device", HostStyle.unknown.symbol, inRange ? .dhcpRange : .unknown)
        case .dhcpRange: ("DHCP range", HostStyle.dhcpRange.symbol, .dhcpRange)
        case .free: (isNextFree ? "Next free address" : "Free",
                     isNextFree ? HostStyle.nextFreeSymbol : HostStyle.free.symbol, .free)
        case .maybeInDHCPRange: ("Nothing seen here", HostStyle.maybeInDHCPRange.symbol, .maybeInDHCPRange)
        }
    }

    private var lines: [Line] {
        var lines: [Line] = []
        func mac(_ mac: MACAddress, _ title: String) {
            lines.append(Line(symbol: "barcode", title: title, detail: mac.description
                + (mac.isLocallyAdministered ? " (private address)" : ""), monospaced: true))
        }
        switch status {
        case .listed(let device, let presence):
            lines.append(Line(symbol: HostStyle.listed.symbol, tint: .blue, title: "On your list"))
            if let deviceMAC = device.mac { mac(deviceMAC, "MAC address") }
            if inDHCPRange {
                lines.append(device.reservedInRouter
                    ? Line(symbol: HostStyle.reservedSymbol, tint: .blue, title: "Reserved in the router",
                           detail: "Inside the DHCP range, but the router always gives it this address.")
                    : Line(symbol: HostStyle.dhcpRange.symbol, tint: .orange, title: "Inside the DHCP range"))
            }
            switch presence {
            case .notScanned:
                lines.append(scanLine)
            case .silent:
                lines.append(Line(symbol: "moon.zzz", title: "Didn’t answer the last scan",
                                  detail: "It may be switched off or asleep."))
            case .answering(let answered):
                if device.mac == nil || device.mac == answered {
                    lines.append(Line(symbol: HostStyle.answeringSymbol, tint: .green, title: "Answered the last scan"))
                } else {
                    lines.append(Line(symbol: HostStyle.answeringSymbol, tint: .orange, title: "Answered as another MAC",
                                      detail: answered.description, monospaced: true))
                }
            }
            if !device.notes.isEmpty {
                lines.append(Line(symbol: "note.text", title: "Notes", detail: device.notes))
            }
        case .seen(let device):
            lines.append(Line(symbol: HostStyle.answeringSymbol, tint: .purple, title: "Your device answered here",
                              detail: device.address.map { "It’s listed at \($0.description)." } ?? "It has no address on your list."))
            if let deviceMAC = device.mac { mac(deviceMAC, "MAC address") }
        case .unknown(let answered, let inRange):
            lines.append(Line(symbol: HostStyle.answeringSymbol, tint: .pink, title: "Answered the last scan",
                              detail: "Not on your list."))
            mac(answered, "MAC address")
            if inRange {
                lines.append(Line(symbol: HostStyle.dhcpRange.symbol, tint: .orange, title: "Inside the DHCP range",
                                  detail: "The router handed out this address."))
            }
        case .dhcpRange:
            lines.append(Line(symbol: HostStyle.dhcpRange.symbol, tint: .orange, title: "Handed out by the router",
                              detail: map.plan.dhcpRange.map { "\($0.first.description) to \($0.last.description)" }))
            lines.append(map.scan == nil ? scanLine : Line(symbol: "moon.zzz", title: "Nothing answered the last scan"))
        case .free:
            lines.append(Line(symbol: "checkmark.circle", tint: .green, title: "Not on your list or in the DHCP range"))
            lines.append(map.scan == nil
                ? Line(symbol: "questionmark.circle", tint: .orange, title: "Not scanned yet",
                       detail: "Something you haven’t listed may still be using it.")
                : Line(symbol: "moon.zzz", title: "Nothing answered the last scan"))
        case .maybeInDHCPRange:
            lines.append(Line(symbol: "questionmark.circle", tint: .secondary, title: "It may be in the router’s DHCP range",
                              detail: "Add the range in Network Settings to see which addresses are free."))
            lines.append(map.scan == nil ? scanLine : Line(symbol: "moon.zzz", title: "Nothing answered the last scan"))
        }
        return lines
    }

    private var scanLine: Line {
        Line(symbol: "questionmark.circle", title: "Not scanned yet")
    }

    var body: some View {
        let heading = heading
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: heading.symbol)
                    .font(.title3)
                    .foregroundStyle(heading.style.foreground)
                    .frame(width: 34, height: 34)
                    .background(heading.style.fill, in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 1) {
                    Text(heading.title).font(.headline)
                    Text(address.description)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 9) {
                ForEach(lines) { line in
                    row(symbol: line.symbol, tint: line.tint, title: line.title, detail: line.detail,
                        monospaced: line.monospaced)
                }
            }
            if !warnings.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(warnings) { warning in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Image(systemName: WarningsView.symbol)
                                .symbolRenderingMode(.multicolor)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(warning.title).fontWeight(.semibold)
                                Text(warning.message).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            Divider()
            Label(hint, systemImage: "cursorarrow.click")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .font(.body)
        .fixedSize(horizontal: false, vertical: true)
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }

    private func row(symbol: String, tint: Color, title: String, detail: String?, monospaced: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail)
                        .font(monospaced ? .body.monospaced() : .body)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
    }
}
