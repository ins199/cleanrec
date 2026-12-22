import AppKit

enum ScreenshotEditorTool {
    case rect
    case ellipse
    case arrow
    case brush
}

/// 标注坐标：选区内的点，原点在选区左上角，y 向下
struct ScreenshotAnnotation {
    let tool: ScreenshotEditorTool
    let points: [CGPoint]
}

struct ScreenshotEditorOutcome {
    let image: CGImage
    let saveToFile: Bool
    let copyToClipboard: Bool
}

enum ScreenshotAnnotationRenderer {
    static let color = NSColor.systemRed

    static func normalize(_ a: CGPoint, _ b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }

    /// 在「左上原点、y 向下」的点坐标系里描一条标注
    static func draw(_ annotation: ScreenshotAnnotation, in ctx: CGContext, lineWidth: CGFloat = 3) {
        guard let first = annotation.points.first else { return }
        ctx.setStrokeColor(color.cgColor)
        ctx.setFillColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        switch annotation.tool {
        case .rect:
            guard annotation.points.count >= 2 else { return }
            ctx.stroke(normalize(first, annotation.points[1]))

        case .ellipse:
            guard annotation.points.count >= 2 else { return }
            ctx.strokeEllipse(in: normalize(first, annotation.points[1]))

        case .arrow:
            guard annotation.points.count >= 2 else { return }
            let end = annotation.points[1]
            let angle = atan2(end.y - first.y, end.x - first.x)
            let headLen: CGFloat = 14
            let spread: CGFloat = .pi / 7
            let p1 = CGPoint(x: end.x - headLen * cos(angle - spread), y: end.y - headLen * sin(angle - spread))
            let p2 = CGPoint(x: end.x - headLen * cos(angle + spread), y: end.y - headLen * sin(angle + spread))
            ctx.move(to: first)
            ctx.addLine(to: end)
            ctx.move(to: end)
            ctx.addLine(to: p1)
            ctx.move(to: end)
            ctx.addLine(to: p2)
            ctx.strokePath()

        case .brush:
            guard annotation.points.count >= 2 else { return }
            ctx.move(to: first)
            for p in annotation.points.dropFirst() {
                ctx.addLine(to: p)
            }
            ctx.strokePath()
        }
    }

    /// 选区的冻结截图 + 标注 → 最终图片
    static func export(snapshot: CGImage, selection: NSRect, annotations: [ScreenshotAnnotation]) -> CGImage? {
        let w = snapshot.width
        let h = snapshot.height
        guard w > 0, h > 0, selection.width > 0, selection.height > 0 else { return nil }
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        ctx.draw(snapshot, in: CGRect(x: 0, y: 0, width: w, height: h))

        // 标注是 y 向下坐标；CGContext 默认左下原点 → 翻转
        let scale = CGFloat(w) / selection.width
        ctx.saveGState()
        ctx.translateBy(x: 0, y: CGFloat(h))
        ctx.scaleBy(x: scale, y: -scale)
        for a in annotations {
            draw(a, in: ctx, lineWidth: 3)
        }
        ctx.restoreGState()
        return ctx.makeImage()
    }
}

/// 截屏编辑器：框选 → 冻结选区 + 标注工具条 → ✓/Enter 复制到剪贴板并保存
@MainActor
final class ScreenshotEditorController {
    private var windows: [NSWindow] = []
    private var activeView: ScreenshotEditorView?
    private var continuation: CheckedContinuation<ScreenshotEditorOutcome?, Never>?
    private var keyMonitor: Any?
    private var capture: ((AreaSelection) async -> CGImage?)?

    func run(capture: @escaping (AreaSelection) async -> CGImage?) async -> ScreenshotEditorOutcome? {
        await withCheckedContinuation { (cont: CheckedContinuation<ScreenshotEditorOutcome?, Never>) in
            continuation = cont
            self.capture = capture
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
            win.isReleasedWhenClosed = false

            let view = ScreenshotEditorView(frame: NSRect(origin: .zero, size: screen.frame.size))
            view.autoresizingMask = [.width, .height]
            view.onSelectComplete = { [weak self, weak view] rect in
                guard let self, let view else { return }
                self.didSelect(rect: rect, on: screen, view: view)
            }
            view.onComplete = { [weak self] in self?.complete() }
            view.onSave = { [weak self] in self?.save() }
            view.onCancel = { [weak self] in self?.cancel() }
            win.contentView = view
            win.orderFrontRegardless()
            windows.append(win)
        }

        if let first = windows.first {
            first.makeKey()
            first.makeFirstResponder(first.contentView)
        }

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 { // Esc
                self.cancel()
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 { // Return / Enter
                self.complete()
                return nil
            }
            if event.modifierFlags.contains(.command), event.keyCode == 6 { // ⌘Z
                self.activeView?.undo()
                return nil
            }
            return event
        }
    }

    private func didSelect(rect: NSRect, on screen: NSScreen, view: ScreenshotEditorView) {
        guard let displayID = screen.displayID else {
            cancel()
            return
        }
        for w in windows where w !== view.window {
            w.orderOut(nil)
        }
        view.window?.makeKey()
        view.window?.makeFirstResponder(view)
        activeView = view

        let mainHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let qx = screen.frame.origin.x + rect.minX
        let qy = (mainHeight - screen.frame.maxY) + rect.minY
        let bounds = CGDisplayBounds(displayID)
        let localRect = CGRect(x: qx - bounds.minX, y: qy - bounds.minY, width: rect.width, height: rect.height)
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

        Task { @MainActor in
            guard let image = await capture?(selection) else {
                self.cancel()
                return
            }
            view.enterEditing(snapshot: image, selection: rect)
        }
    }

    private func complete() {
        guard let view = activeView, view.isEditing, let image = view.exportImage() else { return }
        finish(ScreenshotEditorOutcome(image: image, saveToFile: true, copyToClipboard: true))
    }

    private func save() {
        guard let view = activeView, view.isEditing, let image = view.exportImage() else { return }
        finish(ScreenshotEditorOutcome(image: image, saveToFile: true, copyToClipboard: false))
    }

    private func cancel() {
        finish(nil)
    }

    private func finish(_ outcome: ScreenshotEditorOutcome?) {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        keyMonitor = nil
        for w in windows {
            w.orderOut(nil)
        }
        windows.removeAll()
        activeView = nil
        capture = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: outcome)
    }
}

final class ScreenshotEditorView: NSView {
    var onSelectComplete: ((NSRect) -> Void)?
    var onComplete: (() -> Void)?
    var onSave: (() -> Void)?
    var onCancel: (() -> Void)?

    private(set) var isEditing = false
    private var selectionRect: NSRect = .zero
    private var snapshot: CGImage?
    private var annotations: [ScreenshotAnnotation] = []
    private var currentTool: ScreenshotEditorTool?
    private var dragStart: NSPoint?
    private var dragCurrent: NSPoint?
    private var brushPoints: [CGPoint] = []
    private var currentAnnotation: ScreenshotAnnotation?
    private var startPoint: NSPoint?
    private var toolbar: NSView?
    private var toolButtons: [NSButton] = []

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    func enterEditing(snapshot: CGImage, selection: NSRect) {
        self.snapshot = snapshot
        self.selectionRect = selection
        self.isEditing = true
        self.annotations = []
        self.currentTool = nil
        self.currentAnnotation = nil
        buildToolbar()
        needsDisplay = true
        window?.makeFirstResponder(self)
        window?.invalidateCursorRects(for: self)
    }

    func undo() {
        guard !annotations.isEmpty else { return }
        annotations.removeLast()
        needsDisplay = true
    }

    func exportImage() -> CGImage? {
        guard let snapshot else { return nil }
        return ScreenshotAnnotationRenderer.export(snapshot: snapshot, selection: selectionRect, annotations: annotations)
    }

    // MARK: - 工具条

    private func buildToolbar() {
        toolbar?.removeFromSuperview()
        toolButtons = []

        let specs: [(String, String, Int)] = [
            ("rectangle", "矩形", 1),
            ("oval", "椭圆", 2),
            ("arrow.up.right", "箭头", 3),
            ("pencil.tip", "画笔", 4),
            ("arrow.uturn.backward", "撤销 (⌘Z)", 10),
            ("square.and.arrow.down", "保存", 11),
            ("checkmark", "完成并复制 (Enter)", 12),
            ("xmark", "取消 (Esc)", 13)
        ]
        let buttonSize: CGFloat = 28
        let gap: CGFloat = 2
        let pad: CGFloat = 6
        let width = pad * 2 + CGFloat(specs.count) * buttonSize + CGFloat(specs.count - 1) * gap
        let height = buttonSize + pad * 2

        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.82).cgColor
        container.layer?.cornerRadius = 8
        container.layer?.borderWidth = 1
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor

        var x = pad
        for (symbol, tip, tag) in specs {
            let b = NSButton()
            b.isBordered = false
            b.title = ""
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
            b.imagePosition = .imageOnly
            b.contentTintColor = .white
            b.target = self
            b.action = #selector(toolbarClicked(_:))
            b.tag = tag
            b.toolTip = tip
            b.setButtonType(.momentaryChange)
            b.frame = NSRect(x: x, y: pad, width: buttonSize, height: buttonSize)
            container.addSubview(b)
            if tag >= 1 && tag <= 4 {
                toolButtons.append(b)
            }
            x += buttonSize + gap
        }

        // 位置：优先放选区下方靠右，放不下就放选区内部底部
        var origin = NSPoint(x: selectionRect.maxX - width, y: selectionRect.maxY + 8)
        if origin.y + height > bounds.height - 8 {
            origin.y = selectionRect.maxY - height - 8
        }
        if origin.y < 8 {
            origin.y = 8
        }
        origin.x = max(8, min(origin.x, bounds.width - width - 8))
        container.frame = NSRect(x: origin.x, y: origin.y, width: width, height: height)

        addSubview(container)
        toolbar = container
    }

    @objc private func toolbarClicked(_ sender: NSButton) {
        switch sender.tag {
        case 1: toggleTool(.rect)
        case 2: toggleTool(.ellipse)
        case 3: toggleTool(.arrow)
        case 4: toggleTool(.brush)
        case 10: undo()
        case 11: onSave?()
        case 12: onComplete?()
        case 13: onCancel?()
        default: break
        }
    }

    private func toggleTool(_ tool: ScreenshotEditorTool) {
        currentTool = (currentTool == tool) ? nil : tool
        for b in toolButtons {
            let t: ScreenshotEditorTool = b.tag == 1 ? .rect : b.tag == 2 ? .ellipse : b.tag == 3 ? .arrow : .brush
            b.contentTintColor = (t == currentTool) ? .systemYellow : .white
        }
        window?.invalidateCursorRects(for: self)
    }

    // MARK: - 鼠标

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isEditing {
            guard let tool = currentTool, selectionRect.contains(p) else { return }
            dragStart = p
            dragCurrent = p
            if tool == .brush {
                brushPoints = [CGPoint(x: p.x - selectionRect.minX, y: p.y - selectionRect.minY)]
            }
            updateCurrentAnnotation()
            needsDisplay = true
            return
        }
        startPoint = p
        selectionRect = .zero
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if isEditing {
            guard let tool = currentTool, dragStart != nil else { return }
            if tool == .brush {
                brushPoints.append(CGPoint(x: p.x - selectionRect.minX, y: p.y - selectionRect.minY))
            } else {
                dragCurrent = p
            }
            updateCurrentAnnotation()
            needsDisplay = true
            return
        }
        guard let start = startPoint else { return }
        selectionRect = NSRect(
            x: min(start.x, p.x),
            y: min(start.y, p.y),
            width: abs(p.x - start.x),
            height: abs(p.y - start.y)
        )
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if isEditing {
            if let cur = currentAnnotation {
                annotations.append(cur)
            }
            currentAnnotation = nil
            dragStart = nil
            dragCurrent = nil
            brushPoints = []
            needsDisplay = true
            return
        }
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
            selectionRect = rect
            onSelectComplete?(rect)
        }
    }

    private func updateCurrentAnnotation() {
        guard let tool = currentTool, let start = dragStart else {
            currentAnnotation = nil
            return
        }
        if tool == .brush {
            currentAnnotation = brushPoints.count >= 2
                ? ScreenshotAnnotation(tool: .brush, points: brushPoints)
                : nil
            return
        }
        guard let cur = dragCurrent else {
            currentAnnotation = nil
            return
        }
        let a = CGPoint(x: start.x - selectionRect.minX, y: start.y - selectionRect.minY)
        let b = CGPoint(x: cur.x - selectionRect.minX, y: cur.y - selectionRect.minY)
        if abs(a.x - b.x) < 2 && abs(a.y - b.y) < 2 {
            currentAnnotation = nil
            return
        }
        currentAnnotation = ScreenshotAnnotation(tool: tool, points: [a, b])
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        if isEditing, let snapshot {
            // 选区外变暗，选区内显示冻结截图
            let mask = NSBezierPath(rect: bounds)
            mask.appendRect(selectionRect)
            mask.windingRule = .evenOdd
            NSColor.black.withAlphaComponent(0.45).setFill()
            mask.fill()

            let image = NSImage(cgImage: snapshot, size: selectionRect.size)
            image.draw(in: selectionRect)

            ctx.saveGState()
            ctx.translateBy(x: selectionRect.minX, y: selectionRect.minY)
            for a in annotations {
                ScreenshotAnnotationRenderer.draw(a, in: ctx)
            }
            if let cur = currentAnnotation {
                ScreenshotAnnotationRenderer.draw(cur, in: ctx)
            }
            ctx.restoreGState()

            let border = NSBezierPath(rect: selectionRect.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 2
            NSColor.white.setStroke()
            border.stroke()
            return
        }

        // 选择模式：暗色遮罩 + 选区挖空
        let mask = NSBezierPath(rect: bounds)
        if selectionRect.width > 0 && selectionRect.height > 0 {
            mask.appendRect(selectionRect)
            mask.windingRule = .evenOdd
        }
        NSColor.black.withAlphaComponent(0.38).setFill()
        mask.fill()

        if selectionRect.isEmpty {
            drawHint("拖拽选择截屏区域 · Esc 取消")
            return
        }

        let border = NSBezierPath(rect: selectionRect.insetBy(dx: 0.5, dy: 0.5))
        border.lineWidth = 2
        NSColor.white.setStroke()
        border.stroke()

        let text = "\(Int(selectionRect.width)) × \(Int(selectionRect.height))"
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

    private func drawHint(_ text: String) {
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
        if isEditing {
            // 编辑状态：默认指针；只有选了工具且在选区内才显示十字
            addCursorRect(bounds, cursor: .arrow)
            if currentTool != nil {
                addCursorRect(selectionRect, cursor: .crosshair)
            }
            if let toolbar {
                addCursorRect(toolbar.frame, cursor: .arrow)
            }
        } else {
            addCursorRect(bounds, cursor: .crosshair)
        }
    }
}
