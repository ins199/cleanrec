import AppKit

/// 录制前的 3-2-1 倒计时浮层
@MainActor
final class CountdownController {
    private var window: NSWindow?

    func run(seconds: Int, on screen: NSScreen? = nil) async {
        let screen = screen ?? NSScreen.screens.first ?? NSScreen.main
        guard let screen else { return }

        let size = NSSize(width: 240, height: 240)
        let frame = NSRect(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
        let win = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.level = .screenSaver
        win.ignoresMouseEvents = true
        win.sharingType = .none
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        win.isReleasedWhenClosed = false

        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.cornerRadius = 48
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
        content.layer?.borderWidth = 1
        content.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor

        let label = NSTextField(labelWithString: "\(seconds)")
        label.font = .monospacedDigitSystemFont(ofSize: 132, weight: .bold)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x: 0, y: (size.height - 160) / 2, width: size.width, height: 160)
        content.addSubview(label)

        win.contentView = content
        win.orderFrontRegardless()
        self.window = win

        for remaining in stride(from: seconds, through: 1, by: -1) {
            label.stringValue = "\(remaining)"
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }

        win.orderOut(nil)
        self.window = nil
    }
}
