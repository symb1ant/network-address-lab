// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// The saved form of a plan: JSON with a format version, so later versions can read old files.
public enum PlanFile {
    public static let currentVersion = 1

    private struct Envelope: Codable {
        var version: Int
        var plan: NetworkPlan
    }

    private struct VersionOnly: Decodable {
        var version: Int
    }

    public static func encode(_ plan: NetworkPlan) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(Envelope(version: currentVersion, plan: plan))
    }

    public static func decode(_ data: Data) throws -> NetworkPlan {
        let decoder = JSONDecoder()
        let version = try decoder.decode(VersionOnly.self, from: data).version
        guard version <= currentVersion else { throw PlanError.unsupportedFileVersion(version) }
        return try decoder.decode(Envelope.self, from: data).plan
    }
}
