// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import AddressScan
import Foundation
import Observation

enum FileRequest {
    case importDevices, exportDevices, reset
}

/// Where a scan is up to.
enum ScanState: Equatable {
    case idle
    case scanning(progress: Double)
    /// macOS refused the probes. The last good scan, if any, is kept and still shown.
    case blocked(ProbeCounts)
    case failed(String)
}

/// Holds the plan and the last scan, and saves each after every change. A change is written to disk
/// before it is shown, so what is on screen is always what is saved.
@MainActor @Observable
final class AppModel {
    typealias ScanFunction = @Sendable (Subnet, @escaping @Sendable (Double) -> Void) async throws -> ScanResult
    /// Works out which networks the Mac is on, from its own settings only.
    typealias NetworkLookup = @Sendable () -> [NetworkSuggestion]

    /// Nil until the user has entered a network.
    private(set) var plan: NetworkPlan?
    /// The last scan that wasn't blocked. It may be of another network, if the user changed it since.
    private(set) var lastScan: ScanResult?
    private(set) var scanState: ScanState = .idle
    /// The networks the Mac is on, best first, as of the last `findNetworks()`. Looked up when there
    /// is no plan, and when Network Settings opens.
    private(set) var networkSuggestions: [NetworkSuggestion] = []
    /// Something the user should be told about loading, such as an unreadable file that was set aside.
    var notice: String?
    /// Set by the File menu; the window shows the matching file dialog and clears it.
    var fileRequest: FileRequest?
    let fileURL: URL
    var scanFileURL: URL { fileURL.deletingLastPathComponent().appending(path: "last-scan.json") }

    private let runScan: ScanFunction
    private let lookUpNetworks: NetworkLookup
    /// How long to wait before trying a blocked scan once more.
    private let blockedRetryDelay: Duration
    private var scanTask: Task<Void, Never>?

    /// Application Support, unless the app was launched with `-DataFile <path>` (for testing with
    /// made-up data: `open "Network Address Lab.app" --args -DataFile /path/to/network.json`).
    /// The last scan is saved next to it.
    static var defaultFileURL: URL {
        if let path = UserDefaults.standard.string(forKey: "DataFile"), !path.isEmpty {
            return URL(filePath: path, directoryHint: .notDirectory)
        }
        return URL.applicationSupportDirectory.appending(path: "Network Address Lab/network.json", directoryHint: .notDirectory)
    }

    init(fileURL: URL = AppModel.defaultFileURL, scan: @escaping ScanFunction = { try await Scanner.scan($0, progress: $1) },
         findNetworks: @escaping NetworkLookup = { NetworkSuggestion.current() },
         blockedRetryDelay: Duration = .seconds(2)) {
        self.fileURL = fileURL
        self.runScan = scan
        self.lookUpNetworks = findNetworks
        self.blockedRetryDelay = blockedRetryDelay
        load()
        loadScan()
        if plan == nil { self.findNetworks() }
    }

    /// Looks again at the Mac's connections. This never asks for local network access.
    func findNetworks() {
        networkSuggestions = lookUpNetworks()
    }

    /// The router of the Mac's connection to `subnet`, if the last lookup found one.
    func router(on subnet: Subnet) -> IPv4Address? {
        networkSuggestions.first { $0.subnet == subnet }?.router
    }

    /// The plan seen through the last scan. Nil until a network has been entered.
    var map: AddressMap? {
        plan.map { AddressMap(plan: $0, scan: lastScan) }
    }

    // MARK: Loading and saving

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

    /// An unreadable last scan is simply ignored: the next scan replaces it.
    private func loadScan() {
        guard let data = try? Data(contentsOf: scanFileURL) else { return }
        lastScan = try? ScanFile.decode(data)
    }

    private func commit(_ newPlan: NetworkPlan) throws {
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PlanFile.encode(newPlan).write(to: fileURL, options: .atomic)
        plan = newPlan
    }

    /// Starts again from nothing: the list, the network settings and the last scan go. The files are
    /// moved to the Trash rather than deleted, so a reset made by mistake can still be undone. (Tests
    /// delete them instead.)
    func reset(movingToTrash: Bool = true) throws {
        scanTask?.cancel()
        for url in [fileURL, scanFileURL] where FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            if movingToTrash, (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { continue }
            // Not wanted, or the volume has no Trash.
            try FileManager.default.removeItem(at: url)
        }
        plan = nil
        lastScan = nil
        scanState = .idle
        notice = nil
        findNetworks()
    }

    // MARK: Changing the plan

    /// A nil range means the user doesn't know it yet.
    func setNetwork(subnet: Subnet, dhcpRange: DHCPRange?) throws {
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

    /// Ties a listed device to a MAC seen in a scan, replacing the MAC it had: private MACs change.
    func link(_ deviceID: Device.ID, to mac: MACAddress) throws {
        guard var device = plan?.devices.first(where: { $0.id == deviceID }) else { throw PlanError.unknownDevice }
        device.mac = mac
        try update(device)
    }

    /// Replaces the list with the one an import preview worked out. Refused if the list has changed
    /// since the preview, which would make the preview wrong.
    func applyImport(_ preview: ImportPreview) throws {
        guard plan == preview.base else {
            throw CSVImportError(row: nil, "The list changed after the file was read. Import the file again to see what it would change now.")
        }
        try commit(preview.result)
    }

    // MARK: Scanning

    var isScanning: Bool { scanTask != nil }

    func startScan() {
        guard let subnet = plan?.subnet, scanTask == nil else { return }
        scanState = .scanning(progress: 0)
        scanTask = Task {
            defer { scanTask = nil }
            do {
                let progress: @Sendable (Double) -> Void = { fraction in
                    Task { @MainActor [weak self] in self?.showProgress(fraction) }
                }
                var result = try await runScan(subnet, progress)
                // While macOS is still checking whether the app may use the local network (on the
                // first scan, or the first after the app has been updated), sends fail as if blocked.
                // So a blocked scan is tried once more before the user is told.
                if result.isBlocked {
                    scanState = .scanning(progress: 0)
                    try await Task.sleep(for: blockedRetryDelay)
                    result = try await runScan(subnet, progress)
                }
                try finish(result)
            } catch is CancellationError {
                scanState = .idle
            } catch {
                scanState = .failed(error.localizedDescription)
            }
        }
    }

    func cancelScan() {
        scanTask?.cancel()
    }

    private func showProgress(_ fraction: Double) {
        if case .scanning = scanState { scanState = .scanning(progress: fraction) }
    }

    /// A blocked scan is reported, never saved: it would make every address look free.
    private func finish(_ result: ScanResult) throws {
        if result.isBlocked {
            scanState = .blocked(result.probes)
            return
        }
        try FileManager.default.createDirectory(at: scanFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try ScanFile.encode(result).write(to: scanFileURL, options: .atomic)
        lastScan = result
        scanState = .idle
    }
}
