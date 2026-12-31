// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

/// A problem with an imported file. `row` counts as a spreadsheet does: the header is row 1.
public struct CSVImportError: Error, Hashable, Sendable, LocalizedError {
    public let row: Int?
    public let reason: String

    public init(row: Int?, _ reason: String) {
        self.row = row
        self.reason = reason
    }

    public var errorDescription: String? {
        row.map { "Row \($0): \(reason)" } ?? reason
    }
}

/// The device list as CSV: a header row of `name,address,mac,notes,reserved`, then one device per
/// row. `reserved` is "yes" for a device reserved in the router, and empty otherwise.
/// Fields are quoted as RFC 4180 says, so names and notes may hold commas, quotes and line breaks.
public enum DeviceCSV {
    public static let columns = ["name", "address", "mac", "notes", "reserved"]

    // MARK: Writing

    public static func export(_ plan: NetworkPlan) -> String {
        var lines = [columns.joined(separator: ",")]
        for device in plan.sortedDevices {
            lines.append([device.name, device.address?.description ?? "", device.mac?.description ?? "", device.notes,
                          device.reservedInRouter ? "yes" : ""]
                .map(quoted).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    private static func quoted(_ field: String) -> String {
        // A leading =, +, - or @ would make a spreadsheet run the field as a formula; quoting alone
        // doesn't stop that, so such fields get a leading apostrophe, which spreadsheets hide.
        var field = field
        if let first = field.first, "=+-@".contains(first) { field = "'" + field }
        // Checked as Unicode scalars: as Characters, "\r\n" is one character and wouldn't match "\n".
        let needsQuotes = field.unicodeScalars.contains { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" }
        guard needsQuotes || field != field.trimmingCharacters(in: .whitespaces) else {
            return field
        }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Reading

    /// One device read from a file, with the row it came from.
    public struct Row: Hashable, Sendable {
        public let row: Int
        public let name: String
        public let address: IPv4Address?
        public let mac: MACAddress?
        public let notes: String
        /// Nil when the file has no `reserved` column, so importing leaves the mark as it was.
        public let reserved: Bool?
    }

    /// What a file holds: its devices, and any columns it had that aren't used.
    public struct Contents: Hashable, Sendable {
        public let rows: [Row]
        public let ignoredColumns: [String]
    }

    /// Reads a file. The header names the columns, in any order and any case; `name` is required,
    /// the others optional. Blank lines are skipped. Addresses may be full or just their last part.
    public static func read(_ text: String, subnet: Subnet) throws(CSVImportError) -> Contents {
        let records = try records(in: text)
        guard let header = records.first else { throw CSVImportError(row: nil, "The file is empty.") }
        let names = header.fields.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        var index: [String: Int] = [:]
        for (position, name) in names.enumerated() where columns.contains(name) {
            guard index[name] == nil else { throw CSVImportError(row: 1, "The column “\(name)” appears twice.") }
            index[name] = position
        }
        guard index["name"] != nil else {
            throw CSVImportError(row: 1, "The first row must name the columns, including “name”. "
                + "Expected: \(columns.joined(separator: ", ")).")
        }
        let ignored = names.filter { !$0.isEmpty && !columns.contains($0) }

        var rows: [Row] = []
        for record in records.dropFirst() {
            let fields = record.fields
            if fields.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) { continue }
            guard fields.count <= names.count else {
                throw CSVImportError(row: record.row, "It has \(fields.count) fields, but the header names \(names.count) columns.")
            }
            func field(_ column: String) -> String {
                guard let position = index[column], position < fields.count else { return "" }
                var value = fields[position].trimmingCharacters(in: .whitespaces)
                // Undo the apostrophe `export` adds in front of formula characters.
                if value.count > 1, value.first == "'", let second = value.dropFirst().first, "=+-@".contains(second) {
                    value.removeFirst()
                }
                return value
            }
            let name = field("name")
            guard !name.isEmpty else { throw CSVImportError(row: record.row, "The device has no name.") }
            var address: IPv4Address?
            if !field("address").isEmpty {
                do {
                    address = try subnet.parseHost(field("address"))
                } catch {
                    throw CSVImportError(row: record.row, error.localizedDescription)
                }
            }
            var mac: MACAddress?
            if !field("mac").isEmpty {
                guard let parsed = MACAddress(field("mac")) else {
                    throw CSVImportError(row: record.row, PlanError.invalidMAC(field("mac")).localizedDescription)
                }
                mac = parsed
            }
            guard address != nil || mac != nil else {
                throw CSVImportError(row: record.row, "\(name) has neither an address nor a MAC address.")
            }
            var reserved: Bool?
            if index["reserved"] != nil {
                switch field("reserved").lowercased() {
                case "", "no", "n", "false", "0": reserved = false
                case "yes", "y", "true", "1": reserved = true
                default:
                    throw CSVImportError(row: record.row, "“\(field("reserved"))” in the reserved column should be yes, no or empty.")
                }
            }
            rows.append(Row(row: record.row, name: name, address: address, mac: mac, notes: field("notes"), reserved: reserved))
        }
        return Contents(rows: rows, ignoredColumns: ignored)
    }

    struct Record {
        let row: Int
        let fields: [String]
    }

    /// Splits text into records of fields. Accepts \n, \r\n or \r line ends and a leading byte-order mark.
    static func records(in text: String) throws(CSVImportError) -> [Record] {
        var records: [Record] = []
        var fields: [String] = []
        var field = ""
        var inQuotes = false
        var fieldWasQuoted = false
        var row = 1
        var characters = Array(text.unicodeScalars.map(Character.init))
        if characters.first == "\u{FEFF}" { characters.removeFirst() }

        var position = 0
        func endRecord() {
            fields.append(field)
            records.append(Record(row: row, fields: fields))
            row += 1
            fields = []
            field = ""
            fieldWasQuoted = false
        }
        while position < characters.count {
            let character = characters[position]
            position += 1
            if inQuotes {
                if character == "\"" {
                    if position < characters.count, characters[position] == "\"" {
                        field.append("\"")
                        position += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
                continue
            }
            switch character {
            case "\"":
                guard field.trimmingCharacters(in: .whitespaces).isEmpty, !fieldWasQuoted else {
                    throw CSVImportError(row: row, "A quote mark appears in the middle of a field. Put the whole field in quotes, and double any quote mark inside it.")
                }
                field = ""
                inQuotes = true
                fieldWasQuoted = true
            case ",":
                fields.append(field)
                field = ""
                fieldWasQuoted = false
            case "\r", "\n":
                if character == "\r", position < characters.count, characters[position] == "\n" { position += 1 }
                endRecord()
            default:
                if fieldWasQuoted, !character.isWhitespace {
                    throw CSVImportError(row: row, "Text follows a closing quote mark. Double any quote mark inside a quoted field.")
                }
                field.append(character)
            }
        }
        if inQuotes { throw CSVImportError(row: row, "A quoted field is never closed.") }
        if !field.isEmpty || !fields.isEmpty || fieldWasQuoted { endRecord() }
        return records
    }
}
