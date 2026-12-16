import AppKit

// `Deramble --transcribe file.wav` runs the speech engine alone, for checking it without the microphone.
if let flag = CommandLine.arguments.firstIndex(of: "--transcribe"), CommandLine.arguments.count > flag + 1 {
    let arguments = CommandLine.arguments[(flag + 1)...]
    Task.detached {
        do {
            try await TranscribeCommand.run(arguments)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
}

// `Deramble --check-cleanup evals/public/cases.json` scores the cleanup rules.
if let flag = CommandLine.arguments.firstIndex(of: "--check-cleanup"), CommandLine.arguments.count > flag + 1 {
    let url = URL(filePath: CommandLine.arguments[flag + 1])
    let engine: CleanupEngine =
        if CommandLine.arguments.contains("--claude") { .claude }
        else if CommandLine.arguments.contains("--light") { .light }
        else { .full }
    Task.detached {
        do { try await CheckCleanupCommand.run(url, engine: engine) } catch { print(error.localizedDescription) }
        exit(0)
    }
    dispatchMain()
}

// `Deramble --suggest-words notes.txt` lists the words it would suggest. `--suggest-words claude` reads Claude chats.
if let flag = CommandLine.arguments.firstIndex(of: "--suggest-words"), CommandLine.arguments.count > flag + 1 {
    let path = CommandLine.arguments[flag + 1]
    let text = path == "claude" ? WordFinder.claudeChats() : WordFinder.text(in: [URL(filePath: path)])
    for suggestion in WordFinder.suggestions(from: text) { print("\(suggestion.count)\t\(suggestion.word)") }
    exit(0)
}

if CommandLine.arguments.contains("--check-microphone") {
    Task.detached {
        do { try await CheckMicrophoneCommand.run() } catch { print(error.localizedDescription) }
        exit(0)
    }
    dispatchMain()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
