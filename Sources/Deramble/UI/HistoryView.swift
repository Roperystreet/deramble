import AppKit
import DerambleCore
import SwiftUI

struct HistoryView: View {
    let history: History

    @State private var entries: [HistoryEntry] = []
    @State private var search = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            TextField("Search", text: $search)
                .textFieldStyle(.roundedBorder)
                .padding(12)
            Divider()
            if entries.isEmpty {
                Text(error ?? (search.isEmpty ? "Nothing yet. Your dictations will appear here." : "No matches."))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(entries) { HistoryRow(entry: $0) }
            }
        }
        .frame(minWidth: 480, idealWidth: 560, minHeight: 320, idealHeight: 480)
        .task(id: search) { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .historyChanged)) { _ in Task { await load() } }
    }

    private func load() async {
        do {
            entries = try await history.entries(matching: search)
            error = nil
        } catch {
            entries = []
            self.error = error.localizedDescription
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    @State private var copied = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.text).textSelection(.enabled)
                if entry.raw != entry.text {
                    Text("Heard: \(entry.raw)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Text("\(entry.date.formatted(date: .abbreviated, time: .shortened)) · \(entry.appName)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(copied ? "Copied" : "Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.text, forType: .string)
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            }
        }
        .padding(.vertical, 4)
    }
}

extension Notification.Name {
    static let historyChanged = Notification.Name("historyChanged")
}
