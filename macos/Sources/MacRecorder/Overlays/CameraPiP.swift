import AppKit
import AVFoundation
import QuartzCore

/// 摄像头画中画：悬浮小窗，可拖动；录制时会被一起录进去
@MainActor
final class CameraPiP {
    private let session = AVCaptureSession()
    private var window: NSPanel?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    var isActive: Bool { window != nil }

    func start() async -> Bool {
        if isActive { return true }
        let granted = await Permissions.requestCamera()
        guard granted else { return false }
        guard let device = AVCaptureDevice.default(for: .video) else { return false }

        if session.inputs.isEmpty {
            session.beginConfiguration()
            if session.canSetSessionPreset(.high) { session.sessionPreset = .high }
            if let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) {
                session.addInput(input)
            } else {
                session.commitConfiguration()
                return false
            }
            session.commitConfiguration()
        }

        let size = NSSize(width: 240, height: 180)
        let screen = NSScreen.screens.first ?? NSScreen.main
        let originX = (screen?.frame.maxX ?? 1200) - size.width - 24
        let originY = (screen?.frame.minY ?? 0) + 120
        let frame = NSRect(x: originX, y: originY, width: size.width, height: size.height)

        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 16
        container.layer?.masksToBounds = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        container.layer?.borderWidth = 2
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.35).cgColor

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.frame = container.bounds
        preview.videoGravity = .resizeAspectFill
        container.layer?.addSublayer(preview)

        panel.contentView = container
        panel.orderFrontRegardless()

        previewLayer = preview
        window = panel

        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async {
            if !session.isRunning { session.startRunning() }
        }
        return true
    }

    func stop() {
        guard window != nil else { return }
        let session = self.session
        DispatchQueue.global(qos: .userInitiated).async {
            if session.isRunning { session.stopRunning() }
        }
        window?.orderOut(nil)
        window = nil
        previewLayer?.removeFromSuperlayer()
        previewLayer = nil
    }
}
