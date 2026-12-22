import AppKit

/// 可接受键盘事件的无边框浮层窗口
final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// 全屏选区：每个屏幕盖一层暗色浮层，拖拽框选，Esc 取消
@MainActor
final class AreaSelectionController {
    private var windows: [NSWindow] = []
    private var continuation: CheckedContinuation<AreaSelection?, Never>?
    private var keyMonitor: Any?

    func run() async -> AreaSelection? {
        await withCheckedContinuation { (cont: CheckedContinuation<AreaSelection?, Never>) in
            continuation = cont
            present()
        }
    }

    private func present() {
        NSApp.activate(ignoringOtherApps: true)

        for screen in NSScreen.screens {
            let win = OverlayWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.hasShadow = false
            win.level = .screenSaver
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            win.ignoresMouseEvents = false
            win.isReleasedWhenClosed = false

            let view = SelectionView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.autoresizingMask = [.width, .height]
            view.onComplete = { [weak self] rect in
                self?.didSelect(rect: rect, on: screen)
            }
            view.onCancel = { [weak self] in
                self?.finish(nil)
            }
            win.contentView = view
            win.orderFrontRegardless()
            windows.append(win)
        }

        if let first = windows.first {
            first.makeKey()
            first.makeFirstResponder(first.contentView)
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Esc
                self?.finish(nil)
                return nil
            }
            return event
        }
    }

    private func didSelect(rect: NSRect, on screen: NSScreen) {
        guard let displayID = screen.displayID else {
            finish(nil)
            return
        }
        guard rect.width >= 16, rect.height >= 16 else {
            finish(nil)
            return
        }
        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        // AppKit 全局坐标（左下原点）→ Quartz 全局坐标（左上原点）
        let qx = screen.frame.origin.x + rect.minX
        let qy = (mainHeight - screen.frame.maxY) + rect.minY
        let bounds = CGDisplayBounds(displayID)
        let localRect = CGRect(
            x: qx - bounds.minX,
            y: qy - bounds.minY,
            width: rect.width,
            height: rect.height
        )
        let appKitRect = NSRect(
            x: screen.frame.origin.x + rect.minX,
            y: screen.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
        let selection = AreaSelection(
            displayID: displayID,
            rectInDisplayPoints: localRect,
            pixelScale: screen.backingScaleFactor,
            appKitGlobalRect: appKitRect
        )
        finish(selection)
    }

    private func finish(_ result: AreaSelection?) {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        keyMonitor = nil
        for win in windows {
            win.orderOut(nil)
        }
        windows.removeAll()
        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }
}

final class SelectionView: NSView {
    var onComplete: ((NSRect) -> Void)?
    var onCancel: (() -> Void)?

    private var startPoint: NSPoint?
    private var selectionRect: NSRect = .zero

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        startPoint = convert(event.locationInWindow, from: nil)
        selectionRect = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = startPoint else { return }
        let p = convert(event.locationInWindow, from: nil)
        selectionRect = NSRect(
            x: min(start.x, p.x),
            y: min(start.y, p.y),
            width: abs(p.x - start.x),
            height: abs(p.y - start.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard let start = startPoint else { return }
        let p = convert(event.locationInWindow, from: nil)
        let rect = NSRect(
            x: min(start.x, p.x),
            y: min(start.y, p.y),
            width: abs(p.x - start.x),
            height: abs(p.y - start.y)
        )
        startPoint = nil
        if rect.width < 16 || rect.height < 16 {
            onCancel?()
        } else {
            onComplete?(rect)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        // 暗色遮罩 + 选区挖空（even-odd 填充）
        let mask = NSBezierPath(rect: bounds)
        if selectionRect.width > 0 && selectionRect.height > 0 {
            mask.appendRect(selectionRect)
            mask.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.38).setFill()
        mask.fill()

        if selectionRect.isEmpty {
            drawCenteredHint("拖拽选择录制区域 · Esc 取消")
            return
        }

        let border = NSBezierPath(rect: selectionRect.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 2
        NSColor.white.setStroke()
        border.stroke()

        let text = "\(Int(selectionRect.width)) × \(Int(selectionRect.height))  ·  Esc 取消"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let pill = NSRect(
            x: selectionRect.minX,
            y: max(selectionRect.minY - textSize.height - 14, 8),
            width: textSize.width + 16,
            height: textSize.height + 8
        )
        NSColor.black.withAlphaComponent(0.78).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 5, yRadius: 5).fill()
        (text as NSString).draw(at: NSPoint(x: pill.minX + 8, y: pill.minY + 4), withAttributes: attrs)
    }

    private func drawCenteredHint(_ text: String) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let textSize = (text as NSString).size(withAttributes: attrs)
        let pill = NSRect(
            x: bounds.midX - (textSize.width + 28) / 2,
            y: bounds.midY - (textSize.height + 16) / 2,
            width: textSize.width + 28,
            height: textSize.height + 16
        )
        NSColor.black.withAlphaComponent(0.7).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 10, yRadius: 10).fill()
        (text as NSString).draw(at: NSPoint(x: pill.minX + 14, y: pill.minY + 8), withAttributes: attrs)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }
}
