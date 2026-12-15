import AppKit
import SwiftUI

@MainActor
final class PillModel: ObservableObject {
    enum State: Equatable {
        case recording
        case transcribing
        case message(String)
    }
    @Published var state = State.recording
    @Published var level: Float = 0
}

/// The small floating pill near the bottom of the screen. Never takes focus or clicks.
@MainActor
final class PillWindow {
    let model = PillModel()
    private let panel: NSPanel
    private var hideTimer: Task<Void, Never>?

    init() {
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 60),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: PillView(model: model))
    }

    var isVisible: Bool { panel.isVisible }

    func show(_ state: PillModel.State, for duration: Duration? = nil) {
        hideTimer?.cancel()
        if state == .recording { model.level = 0 }
        model.state = state
        if let frame = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.minY + 24))
        }
        panel.orderFrontRegardless()
        if let duration {
            hideTimer = Task {
                guard (try? await Task.sleep(for: duration)) != nil else { return }
                hide()
            }
        }
    }

    func hide() {
        hideTimer?.cancel()
        panel.orderOut(nil)
    }
}

struct PillView: View {
    @ObservedObject var model: PillModel

    var body: some View {
        content
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 36)
            .background(Capsule().fill(.black.opacity(0.85)))
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .recording:
            HStack(spacing: 10) {
                Circle().fill(.red).frame(width: 8, height: 8)
                LevelMeter(level: model.level)
            }
            .accessibilityLabel("Recording")
        case .transcribing:
            ProgressView().controlSize(.small).environment(\.colorScheme, .dark).brightness(0.4)
                .accessibilityLabel("Transcribing")
        case .message(let text):
            Text(text).lineLimit(1)
        }
    }
}

struct LevelMeter: View {
    let level: Float
    private static let shape: [CGFloat] = [0.35, 0.6, 0.85, 1, 0.75, 1, 0.85, 0.6, 0.35]

    var body: some View {
        // Speech sits roughly between -50 and -15 dB.
        let decibels = 20 * log10(max(level, 0.000_01))
        let loudness = CGFloat(min(max((decibels + 50) / 35, 0), 1))
        HStack(spacing: 3) {
            ForEach(Self.shape.indices, id: \.self) { index in
                Capsule().frame(width: 3, height: 3 + 17 * loudness * Self.shape[index])
            }
        }
        .frame(height: 20)
        .animation(.linear(duration: 0.08), value: loudness)
    }
}
