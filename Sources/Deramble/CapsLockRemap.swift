import Foundation
import DerambleCore

/// Turns Caps Lock into F18 while it is the hold key. The change lasts until it is undone or the Mac restarts.
enum CapsLockRemap {
    static func set(enabled: Bool) {
        guard let output = hidutil(["property", "--get", "UserKeyMapping"]),
            let current = CapsLockMapping.parse(output)
        else { return }
        let wanted = enabled ? CapsLockMapping.adding(to: current) : CapsLockMapping.removing(from: current)
        guard wanted != current else { return }
        _ = hidutil(["property", "--set", CapsLockMapping.argument(for: wanted)])
    }

    private static func hidutil(_ arguments: [String]) -> String? {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/hidutil")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
