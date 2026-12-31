// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import Foundation
import Observation

/// Holds the plan and saves it after every change. A change is written to disk before it is shown,
/// so what is on screen is always what is saved.
@MainActor @Observable
final class AppModel {
    /// Nil until the user has entered a network.
    private(set) var plan: NetworkPlan?
    /// Something the user should be told about loading, such as an unreadable file that was set aside.
    var notice: String?
    let fileURL: URL

    /// Application Support, unless the app was launched with `-DataFile <path>` (for testing with
    /// made-up data: `open "Network Address Lab.app" --args -DataFile /path/to/network.json`).
    static var defaultFileURL: URL {
        if let path = UserDefaults.standard.string(forKey: "DataFile"), !path.isEmpty {
            return URL(filePath: path, directoryHint: .notDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: "Network Address Lab/network.json", directoryHint: .notDirectory)
    }

    init(fileURL: URL = AppModel.defaultFileURL) {
        self.fileURL = fileURL
        load()
    }

    private func load() {
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch CocoaError.fileReadNoSuchFile {
            return
        } catch {
            notice = "The saved list couldn’t be opened: \(error.localizedDescription)"
            return
        }
        do {
            plan = try PlanFile.decode(data)
        } catch {
            // Keep the unreadable file rather than overwrite it with an empty list.
            let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
                .replacingOccurrences(of: ":", with: "")
            let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
            let reason = (error as? LocalizedError)?.errorDescription ?? "It isn’t in the expected format."
            if (try? FileManager.default.moveItem(at: fileURL, to: aside)) != nil {
                notice = "The saved list couldn’t be read. \(reason) It was kept as “\(aside.lastPathComponent)” "
                    + "in \(aside.deletingLastPathComponent().path(percentEncoded: false)), and a new list started."
            } else {
                notice = "The saved list couldn’t be read. \(reason)"
            }
        }
    }

    private func commit(_ newPlan: NetworkPlan) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PlanFile.encode(newPlan).write(to: fileURL, options: .atomic)
        plan = newPlan
    }

    func setNetwork(subnet: Subnet, dhcpRange: DHCPRange) throws {
        var newPlan: NetworkPlan
        if let plan {
            newPlan = plan
            try newPlan.setNetwork(subnet: subnet, dhcpRange: dhcpRange)
        } else {
            newPlan = try NetworkPlan(subnet: subnet, dhcpRange: dhcpRange)
        }
        try commit(newPlan)
    }

    func add(_ device: Device) throws {
        guard var newPlan = plan else { return }
        try newPlan.add(device)
        try commit(newPlan)
    }

    func update(_ device: Device) throws {
        guard var newPlan = plan else { return }
        try newPlan.update(device)
        try commit(newPlan)
    }

    func removeDevice(id: Device.ID) throws {
        guard var newPlan = plan else { return }
        newPlan.removeDevice(id: id)
        try commit(newPlan)
    }
}
