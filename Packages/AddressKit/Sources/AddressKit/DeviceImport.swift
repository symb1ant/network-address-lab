// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// What importing a file would do to the list, worked out before anything changes.
///
/// Importing merges: each row updates the listed device with the same MAC address (or, for a row
/// with no MAC, the device at the same address that has no MAC either), or else adds a new device.
/// Devices on the list that the file doesn't mention are kept.
public struct ImportPreview: Hashable, Sendable {
    public struct Addition: Hashable, Sendable {
        public let device: Device
        public let row: Int
    }

    public struct Change: Hashable, Sendable {
        public let before: Device
        public let after: Device
        public let row: Int
    }

    /// The list the preview was worked out from. Importing is refused if the list has changed since.
    public let base: NetworkPlan
    /// The list as it will be after importing.
    public let result: NetworkPlan
    public let added: [Addition]
    public let changed: [Change]
    public let unchanged: Int
    public let ignoredColumns: [String]

    public var changesAnything: Bool { !added.isEmpty || !changed.isEmpty }

    /// Works out what importing `csv` into `plan` would do. Throws, naming the row, if a row can't be
    /// read or would break the list's rules, such as two devices with one address.
    public init(csv: String, into plan: NetworkPlan) throws(CSVImportError) {
        let contents = try DeviceCSV.read(csv, subnet: plan.subnet)

        var added: [Addition] = []
        var changed: [Change] = []
        var unchanged = 0
        var matched: [Device.ID: Int] = [:]   // listed device → the row that matched it
        var incoming: [(row: Int, device: Device)] = []

        for row in contents.rows {
            let existing = row.mac.flatMap { mac in plan.devices.first { $0.mac == mac } }
                ?? (row.mac == nil ? row.address.flatMap { address in
                    plan.devices.first { $0.address == address && $0.mac == nil }
                } : nil)
            if let existing {
                if let earlier = matched[existing.id] {
                    throw CSVImportError(row: row.row, "It is the same device as row \(earlier) (\(existing.name)).")
                }
                matched[existing.id] = row.row
                let updated = Device(id: existing.id, name: row.name, address: row.address, mac: row.mac, notes: row.notes,
                                     reservedInRouter: row.reserved ?? existing.reservedInRouter)
                if updated == existing {
                    unchanged += 1
                } else {
                    changed.append(Change(before: existing, after: updated, row: row.row))
                }
                incoming.append((row.row, updated))
            } else {
                let device = Device(name: row.name, address: row.address, mac: row.mac, notes: row.notes,
                                    reservedInRouter: row.reserved ?? false)
                added.append(Addition(device: device, row: row.row))
                incoming.append((row.row, device))
            }
        }

        // Build the new list: kept devices first, then the file's rows in order, so a clash is
        // reported against the row that causes it.
        var result: NetworkPlan
        do {
            result = try NetworkPlan(subnet: plan.subnet, dhcpRange: plan.dhcpRange,
                                     devices: plan.devices.filter { matched[$0.id] == nil })
        } catch {
            throw CSVImportError(row: nil, error.localizedDescription)
        }
        for (row, device) in incoming {
            do {
                try result.add(device)
            } catch {
                throw CSVImportError(row: row, error.localizedDescription)
            }
        }

        self.base = plan
        self.result = result
        self.added = added
        self.changed = changed
        self.unchanged = unchanged
        self.ignoredColumns = contents.ignoredColumns
    }
}
