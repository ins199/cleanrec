import AppKit
import SwiftUI

@MainActor
final class KeystrokeState: ObservableObject {
    @Published var text: String = ""
}

/// 屏幕下方显示最近按下的按键（需要「辅助功能」权限）
@MainActor
final class KeystrokesController {
    private var window: NSPanel?
    private let state = KeystrokeState()
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var hideTask: Task<Void, Never>?

    func start() {
        guard window == nil else { return }
        guard Permissions.hasAccessibility else {
            Permissions.requestAccessibility()
            return
        }
        showWindow()

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
            return event
        }
    }

    func stop() {
        if let m = globalMonitor { NSEvent.removeMonitor(m) }
        if let m = localMonitor { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
        hideTask?.cancel()
        hideTask = nil
        state.text = ""
        window?.orderOut(nil)
        window = nil
    }

    private func handle(_ event: NSEvent) {
        let text = Self.displayString(for: event)
        guard !text.isEmpty else { return }
        state.text = text
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            self?.state.text = ""
        }
    }

    private static func displayString(for event: NSEvent) -> String {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }

        let special: [UInt16: String] = [
            36: "↩", 48: "⇥", 49: "空格", 51: "⌫", 53: "⎋", 117: "⌦",
            123: "←", 124: "→", 125: "↓", 126: "↑",
            115: "↖", 119: "↘", 116: "⇞", 121: "⇟", 76: "⌤"
        ]
        if let s = special[event.keyCode] {
            parts.append(s)
        } else if let chars = event.charactersIgnoringModifiers, !chars.isEmpty {
            parts.append(chars.uppercased())
        } else {
            return ""
        }
        return parts.joined(separator: " ")
    }

    private func showWindow() {
        let size = NSSize(width: 360, height: 56)
        let frame: NSRect
        if let screen = NSScreen.screens.first ?? NSScreen.main {
            frame = NSRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.minY + 90,
                width: size.width,
                height: size.height
            )
        } else {
            frame = NSRect(x: 200, y: 90, width: size.width, height: size.height)
        }

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: KeystrokeOverlayView(state: state))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.orderFrontRegardless()
        window = panel
    }
}

struct KeystrokeOverlayView: View {
    @ObservedObject var state: KeystrokeState

    var body: some View {
        ZStack {
            if !state.text.isEmpty {
                Text(state.text)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.black.opacity(0.78))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.15), lineWidth: 1)
                    )
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(width: 360, height: 56)
        .animation(.easeOut(duration: 0.15), value: state.text)
    }
}
