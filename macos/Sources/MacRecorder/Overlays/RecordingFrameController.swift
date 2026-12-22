import AppKit

/// 录制中在屏幕上标出选区范围的高亮边框（点击穿透、不会被录进去）
@MainActor
final class RecordingFrameController {
    private var panel: NSPanel?

    var windowNumber: Int? { panel?.windowNumber }

    func show(rect: NSRect) {
        hide()
        guard rect.width >= 4, rect.height >= 4 else { return }

        let win = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        win.level = .floating
        win.isOpaque = false
        win.backgroundColor = .clear
        win.hasShadow = false
        win.ignoresMouseEvents = true
        win.hidesOnDeactivate = false
        win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        win.sharingType = .none
        win.isReleasedWhenClosed = false

        let view = RecordingFrameView(frame: NSRect(origin: .zero, size: rect.size))
        view.autoresizingMask = [.width, .height]
        win.contentView = view
        win.orderFrontRegardless()
        panel = win
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

final class RecordingFrameView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let border = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
        border.lineWidth = 3
        NSColor.systemRed.withAlphaComponent(0.95).setStroke()
        border.stroke()

        // 四角把手（视觉锚点）
        let corner: CGFloat = 12
        NSColor.systemRed.setFill()
        let corners = [
            NSRect(x: 0, y: 0, width: corner, height: corner),
            NSRect(x: bounds.width - corner, y: 0, width: corner, height: corner),
            NSRect(x: 0, y: bounds.height - corner, width: corner, height: corner),
            NSRect(x: bounds.width - corner, y: bounds.height - corner, width: corner, height: corner)
        ]
        for r in corners {
            NSBezierPath(rect: r).fill()
        }
    }
}
