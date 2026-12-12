import SwiftUI
import Muse360Core

struct ReportIssueSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    let entry: LibraryEntry

    @State private var kind = "video"
    @State private var message = ""
    @State private var submitting = false

    private let kinds = [
        ("video", "Video Quality / Corruption"),
        ("audio", "Audio Sync / Missing Track"),
        ("subtitles", "Subtitles Missing / Out of Sync"),
        ("wrong", "Wrong Movie or Episode"),
        ("other", "Other"),
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("Title") {
                    Text(entry.title).font(.headline)
                }
                Section("Issue Type") {
                    Picker("Kind", selection: $kind) {
                        ForEach(kinds, id: \.0) { item in
                            Text(item.1).tag(item.0)
                        }
                    }
                }
                Section("Details") {
                    TextEditor(text: $message)
                        .frame(minHeight: 110)
                }
            }
            .navigationTitle("Report Media Issue")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Submit") {
                        Task {
                            submitting = true
                            defer { submitting = false }
                            await appState.reportIssue(workId: entry.id, kind: kind, message: message)
                            dismiss()
                        }
                    }
                    .disabled(message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || submitting)
                }
            }
        }
    }
}
