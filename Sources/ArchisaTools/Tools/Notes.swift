import SwiftUI
import AppKit

/// One scratchpad that keeps what you type until you clear it.
@MainActor
final class NotesStore: ObservableObject {
    static let shared = NotesStore()
    @Published var text: String { didSet { UserDefaults.standard.set(text, forKey: "quickNotes") } }
    private init() { text = UserDefaults.standard.string(forKey: "quickNotes") ?? "" }

    var wordCount: Int { text.split { $0.isWhitespace || $0.isNewline }.count }
}

struct NotesView: View {
    @ObservedObject private var notes = NotesStore.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ToolHeader(title: "Quick Notes") {
                Text("\(notes.wordCount) words").font(.app(size: 10)).foregroundStyle(UI.faint)
            }
            Card(padding: 8) {
                ZStack(alignment: .topLeading) {
                    if notes.text.isEmpty {
                        Text("Type anything. It stays here until you clear it.")
                            .font(.app(size: 12)).foregroundStyle(UI.faint)
                            .padding(.leading, 5).padding(.top, 1)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $notes.text)
                        .font(.app(size: 12))
                        .scrollContentBackground(.hidden)
                        .focused($focused)
                }
                .frame(height: 190)
            }
            HStack(spacing: 6) {
                Text("Saved automatically").font(.app(size: 9.5)).foregroundStyle(UI.faint)
                Spacer()
                Button { copyAll() } label: { Label("Copy all", systemImage: "doc.on.doc") }
                    .buttonStyle(PillButton())
                    .disabled(notes.text.isEmpty)
                Button { clear() } label: { Label("Clear", systemImage: "trash") }
                    .buttonStyle(PillButton())
                    .disabled(notes.text.isEmpty)
            }
            .padding(.top, 8)
        }
        .frame(width: UI.width)
        .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { focused = true } }
    }

    private func copyAll() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(notes.text, forType: .string)
        PanelController.shared.showToast(Toast(title: "Copied your notes"), duration: 2)
    }

    private func clear() {
        let old = notes.text
        notes.text = ""
        PanelController.shared.showToast(Toast(title: "Notes cleared", undo: { NotesStore.shared.text = old }), duration: 5)
    }
}
