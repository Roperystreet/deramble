import AppKit
import DerambleCore
import DerambleLocalModel
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings()
    private lazy var dictation = DictationController(settings: settings)
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var historyWindow: NSWindow?
    private var repasteShortcut: GlobalShortcut?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Deramble")
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        settings.onKeyChange = { [weak self] in self?.dictation.keySettingsChanged() }
        settings.onRetentionChange = { [weak self] in self?.dictation.applyRetention() }
        repasteShortcut = GlobalShortcut { [weak self] in self?.dictation.repasteLast() }
        dictation.prepareStorage()
        // Reading the keychain can make macOS ask for permission, so only do it when the key is needed.
        if settings.engine == .claude { Task { await settings.loadAPIKey() } }
        dictation.onNeedsPermission = { [weak self] in self?.showOnboarding() }
        dictation.startListening()
        if !Permissions.allGranted { showOnboarding() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        dictation.stopListening()
    }

    /// Opening the app again, from Finder say, is the only way in if the menu bar icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if Permissions.allGranted { showSettings() } else { showOnboarding() }
        return false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: dictation.statusLine, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if settings.cleanup, settings.engine == .onDevice, !GemmaModel.isDownloaded {
            menu.addItem(item("Download the cleanup model…", #selector(showSettings)))
        } else if settings.cleanup, let problem = dictation.cleanupProblem {
            menu.addItem(item("Last dictation wasn't cleaned up: \(problem)", #selector(showSettings)))
        }
        menu.addItem(.separator())
        if !Permissions.allGranted || !dictation.isListening {
            menu.addItem(item("Set up permissions…", #selector(showOnboarding)))
        }
        let repaste = item("Re-paste Last", #selector(repasteLast), key: "v")
        repaste.keyEquivalentModifierMask = [.control, .option]
        if !dictation.canRepaste { repaste.action = nil }
        menu.addItem(repaste)
        menu.addItem(item("History…", #selector(showHistory)))
        menu.addItem(item("Open Dictionary", #selector(openDictionary)))
        for name in dictation.unreadableFiles {
            menu.addItem(item("⚠︎ Fix the mistake in \(name)…", #selector(openDictionary)))
        }
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit Deramble", action: #selector(NSApplication.terminate), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    @objc private func repasteLast() { dictation.repasteLast() }

    /// Shows the folder holding the dictionary and snippets in Finder.
    @objc private func openDictionary() {
        NSWorkspace.shared.activateFileViewerSelecting([AppPaths.support.appending(path: PersonalFiles.dictionaryName)])
    }

    @objc private func showHistory() {
        present(&historyWindow, title: "Deramble History", resizable: true) { HistoryView(history: dictation.history) }
    }

    @objc private func showSettings() {
        present(&settingsWindow, title: "Deramble Settings") {
            SettingsView(settings: settings) { [dictation] in try await dictation.deleteHistory() }
        }
    }

    @objc private func showOnboarding() {
        present(&onboardingWindow, title: "Deramble") {
            OnboardingView(keyLabel: settings.holdKey.label) { [weak self] in self?.dictation.startListening() }
        }
    }

    private func present(
        _ window: inout NSWindow?, title: String, resizable: Bool = false, @ViewBuilder content: () -> some View
    ) {
        if window?.isVisible != true {
            // Rebuilt each time, so a closed window costs no memory.
            let new = NSWindow(contentViewController: NSHostingController(rootView: content()))
            new.title = title
            new.styleMask = resizable ? [.titled, .closable, .resizable] : [.titled, .closable]
            new.isReleasedWhenClosed = false
            new.center()
            window = new
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
