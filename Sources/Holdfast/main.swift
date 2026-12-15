import AppKit

// `Holdfast --transcribe file.wav` runs the speech engine alone, for checking it without the microphone.
if let flag = CommandLine.arguments.firstIndex(of: "--transcribe"), CommandLine.arguments.count > flag + 1 {
    let url = URL(filePath: CommandLine.arguments[flag + 1])
    Task.detached {
        do {
            try await TranscribeCommand.run(url)
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
    dispatchMain()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
