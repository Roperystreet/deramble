import AppKit
import DerambleCore
import SwiftUI
import UniformTypeIdentifiers

/// Suggests names and terms from the user's own writing. Nothing is added until they say so.
struct WordsSettings: View {
    @State private var pasted = ""
    @State private var suggestions: [VocabularyLearner.Suggestion]?
    @State private var chosen: Set<String> = []
    @State private var result: String?
    @State private var isReading = false
    @State private var known = WordFinder.vocabulary.count

    var body: some View {
        Form {
            if let suggestions, !suggestions.isEmpty {
                Section {
                    ForEach(suggestions) { suggestion in
                        Toggle(isOn: binding(for: suggestion.word)) {
                            LabeledContent(suggestion.word, value: suggestion.count == 1 ? "once" : "\(suggestion.count) times")
                        }
                        .toggleStyle(.checkbox)
                    }
                } header: {
                    Text("Untick anything you don't want")
                }
                Section {
                    HStack {
                        Button("Cancel") { self.suggestions = nil }
                        Spacer()
                        Button("Add \(chosen.count) Words", action: add)
                            .buttonStyle(.borderedProminent).disabled(chosen.isEmpty)
                    }
                }
            } else {
                Section {
                    LabeledContent {
                        Button("Open Dictionary") {
                            NSWorkspace.shared.activateFileViewerSelecting([AppPaths.support.appending(path: PersonalFiles.dictionaryName)])
                        }
                    } label: {
                        Text("\(known) words in your dictionary")
                        Text("Deramble listens out for these, and leans towards them when it isn't sure.")
                    }
                }
                Section {
                    TextEditor(text: $pasted)
                        .font(.body).frame(height: 70)
                        .accessibilityLabel("Text to learn from")
                    HStack {
                        if isReading { ProgressView().controlSize(.small) } else if let result { Text(result).foregroundStyle(.secondary) }
                        Spacer()
                        if WordFinder.hasClaudeChats { Button("Use My Claude Chats", action: useClaudeChats) }
                        Button("Choose Files…", action: chooseFiles)
                        Button("Find Words") { find(in: pasted) }.disabled(pasted.isEmpty)
                    }
                    .disabled(isReading)
                } header: {
                    Text("Learn from your writing")
                } footer: {
                    Text("Paste some messages or choose text files, and Deramble suggests names and terms to add. It reads them on this Mac and keeps only the words you approve.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func binding(for word: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(word) }, set: { if $0 { chosen.insert(word) } else { chosen.remove(word) } })
    }

    private func find(in text: String) {
        let found = WordFinder.suggestions(from: text)
        chosen = Set(found.map(\.word))
        suggestions = found
        result = found.isEmpty ? "No new words found" : nil
    }

    private func useClaudeChats() {
        read { WordFinder.claudeChats() }
    }

    private func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.text, .json]
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        read { WordFinder.text(in: urls) }
    }

    private func read(_ text: @escaping @Sendable () -> String) {
        isReading = true
        Task {
            let text = await Task.detached(operation: text).value
            isReading = false
            find(in: text)
        }
    }

    private func add() {
        let words = (suggestions ?? []).map(\.word).filter(chosen.contains)
        do {
            var files = PersonalFiles()
            try files.addVocabulary(words)
            known = files.dictionary.vocabulary.count
            result = "Added \(words.count)"
            pasted = ""
        } catch {
            result = "dictionary.json has a mistake in it, so nothing was added"
        }
        suggestions = nil
    }
}

enum WordFinder {
    private static let chats = URL.homeDirectory.appending(path: ".claude/projects", directoryHint: .isDirectory)

    static var hasClaudeChats: Bool { FileManager.default.fileExists(atPath: chats.path) }

    static var vocabulary: [String] {
        var files = PersonalFiles()
        files.reload()
        return files.dictionary.vocabulary
    }

    @MainActor static func suggestions(from text: String) -> [VocabularyLearner.Suggestion] {
        // macOS's plain word list is quick to check and has few modern names in it, which is what makes it useful here.
        let list = (try? String(contentsOfFile: "/usr/share/dict/words", encoding: .utf8)) ?? ""
        let everyday = Set(list.split(separator: "\n").map { $0.lowercased() })
        return VocabularyLearner.suggestions(from: text, known: Set(vocabulary)) { word in
            let lower = word.lowercased()
            if everyday.contains(lower) || isSpelledRight(lower) { return .everyday }
            if word != lower { return isSpelledRight(word) ? .name : .unknown }
            return isTypo(word) ? .everyday : .unknown
        }
    }

    @MainActor private static func isSpelledRight(_ word: String) -> Bool {
        ["en_GB", "en_US"].contains { language in
            NSSpellChecker.shared.checkSpelling(
                of: word, startingAt: 0, language: language, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil
            ).location == NSNotFound
        }
    }

    /// One letter missing, added or swapped in a longish word.
    @MainActor private static func isTypo(_ word: String) -> Bool {
        guard word.count >= 6 else { return false }
        let guesses = NSSpellChecker.shared.guesses(
            forWordRange: NSRange(location: 0, length: word.utf16.count), in: word, language: "en_GB", inSpellDocumentWithTag: 0) ?? []
        return guesses.prefix(3).contains { guess in
            !guess.contains(where: { $0 == " " || $0 == "-" }) && Array(guess.lowercased()).difference(from: Array(word)).count <= 2
        }
    }

    static func claudeChats() -> String {
        let files = FileManager.default.enumerator(at: chats, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
        return text(in: files.filter { $0.pathExtension == "jsonl" })
    }

    static func text(in files: [URL]) -> String {
        files.compactMap { file in
            guard let contents = try? String(contentsOf: file, encoding: .utf8) else { return nil }
            return file.pathExtension == "jsonl" ? VocabularyLearner.messages(inClaudeChat: contents) : contents
        }.joined(separator: "\n")
    }
}
