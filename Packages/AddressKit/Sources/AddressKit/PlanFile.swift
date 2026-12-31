// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// Something saved as JSON with a format version: `{"version": 1, "<fileKey>": {...}}`. The version
/// lets later versions of the app read old files and refuse newer ones.
public protocol VersionedFileContent: Codable {
    static var fileKey: String { get }
    static var currentFileVersion: Int { get }
}

public enum VersionedFile<Content: VersionedFileContent> {
    private struct Key: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { nil }
    }

    private struct Envelope: Codable {
        var version: Int
        var content: Content

        init(version: Int, content: Content) {
            self.version = version
            self.content = content
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: Key.self)
            version = try container.decode(Int.self, forKey: Key("version"))
            content = try container.decode(Content.self, forKey: Key(Content.fileKey))
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(version, forKey: Key("version"))
            try container.encode(content, forKey: Key(Content.fileKey))
        }
    }

    private struct VersionOnly: Decodable {
        var version: Int
    }

    public static func encode(_ content: Content) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(Envelope(version: Content.currentFileVersion, content: content))
    }

    public static func decode(_ data: Data) throws -> Content {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let version = try decoder.decode(VersionOnly.self, from: data).version
        guard version <= Content.currentFileVersion else { throw PlanError.unsupportedFileVersion(version) }
        return try decoder.decode(Envelope.self, from: data).content
    }
}

extension NetworkPlan: VersionedFileContent {
    public static let fileKey = "plan"
    /// 2 since version 0.2, when the DHCP range became optional: version 0.1 can't read a plan
    /// without one. Version 1 files always have a range, and still load.
    public static let currentFileVersion = 2
}

extension ScanResult: VersionedFileContent {
    public static let fileKey = "scan"
    public static let currentFileVersion = 1
}

/// The saved plan, in `network.json`.
public typealias PlanFile = VersionedFile<NetworkPlan>
/// The last scan that wasn't blocked, in `last-scan.json`.
public typealias ScanFile = VersionedFile<ScanResult>
