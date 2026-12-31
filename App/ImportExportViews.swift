// SPDX-License-Identifier: GPL-3.0-or-later
import AddressKit
import SwiftUI
import UniformTypeIdentifiers

/// The device list as a CSV file, for the export dialog.
struct DeviceCSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]

    let text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

enum DeviceFile {
    static let defaultName = "Network Address Lab devices.csv"

    /// Reads an imported file's text: UTF-8, or Windows Latin 1 as older spreadsheets save it.
    static func text(at url: URL) throws -> String {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1252) { return text }
        throw CSVImportError(row: nil, "The file isn’t text that Network Address Lab can read. Save it as CSV (UTF-8).")
    }
}

/// Shows what an import would change, and changes nothing until Import is clicked.
struct ImportPreviewView: View {
    let preview: ImportPreview
    let fileName: String
    let onImport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Import “\(fileName)”").font(.headline)
            Text(summary)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if preview.changesAnything {
                List {
                    if !preview.added.isEmpty {
                        Section("To add") {
                            ForEach(preview.added, id: \.row) { addition in
                                DeviceLine(device: addition.device, row: addition.row)
                            }
                        }
                    }
                    if !preview.changed.isEmpty {
                        Section("To change") {
                            ForEach(preview.changed, id: \.row) { change in
                                ChangeLine(change: change)
                            }
                        }
                    }
                }
                .frame(minHeight: 220)
            }
            if !preview.ignoredColumns.isEmpty {
                Text("Ignored columns: \(preview.ignoredColumns.joined(separator: ", ")).")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Import", action: onImport)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!preview.changesAnything)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var summary: String {
        func count(_ number: Int, _ one: String) -> String { number == 1 ? "1 \(one)" : "\(number) \(one)s" }
        guard preview.changesAnything else {
            return "Nothing to import: every device in the file is already on your list, unchanged."
        }
        var parts: [String] = []
        if !preview.added.isEmpty { parts.append("\(count(preview.added.count, "device")) to add") }
        if !preview.changed.isEmpty { parts.append("\(count(preview.changed.count, "device")) to change") }
        if preview.unchanged > 0 { parts.append("\(preview.unchanged) already up to date") }
        return parts.joined(separator: ", ") + ". Devices on your list that aren’t in the file are kept. Nothing changes until you click Import."
    }
}

private struct DeviceLine: View {
    let device: Device
    let row: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(device.name).fontWeight(.medium)
                Spacer()
                Text("row \(row)").font(.caption).foregroundStyle(.secondary)
            }
            Text([device.address?.description, device.mac?.description].compactMap(\.self).joined(separator: " · "))
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}

private struct ChangeLine: View {
    let change: ImportPreview.Change

    private var differences: [String] {
        let before = change.before, after = change.after
        var lines: [String] = []
        func describe(_ label: String, _ old: String, _ new: String) {
            if old != new { lines.append("\(label): \(old.isEmpty ? "none" : old) → \(new.isEmpty ? "none" : new)") }
        }
        describe("Name", before.name, after.name)
        describe("Address", before.address?.description ?? "", after.address?.description ?? "")
        describe("MAC", before.mac?.description ?? "", after.mac?.description ?? "")
        describe("Notes", before.notes, after.notes)
        describe("Reserved in router", before.reservedInRouter ? "yes" : "", after.reservedInRouter ? "yes" : "")
        return lines
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(change.before.name).fontWeight(.medium)
                Spacer()
                Text("row \(change.row)").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(differences, id: \.self) { line in
                Text(line).font(.callout).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}
