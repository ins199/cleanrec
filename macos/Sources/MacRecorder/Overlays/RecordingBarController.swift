import AppKit
import SwiftUI

/// 录制中悬浮控制条：计时 + 停止
@MainActor
final class RecordingBarController {
    private var panel: NSPanel?

    var windowNumber: Int? { panel?.windowNumber }

    func show(for model: AppModel) {
        hide()
        let size = NSSize(width: 300, height: 56)
        let frame: NSRect
        if let screen = NSScreen.screens.first ?? NSScreen.main {
            frame = NSRect(
                x: screen.frame.midX - size.width / 2,
                y: screen.frame.maxY - 100 - size.height,
                width: size.width,
                height: size.height
            )
        } else {
            frame = NSRect(x: 200, y: 200, width: size.width, height: size.height)
        }

        let panel = RecordingPanel(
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
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.sharingType = .none
        panel.isReleasedWhenClosed = false

        let host = NSHostingView(rootView: RecordingBarView().environmentObject(model))
        host.frame = NSRect(origin: .zero, size: size)
        panel.contentView = host
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}

final class RecordingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

struct RecordingBarView: View {
    @EnvironmentObject var model: AppModel
    @State private var pulse = false

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.red)
                .frame(width: 11, height: 11)
                .opacity(pulse ? 0.3 : 1)
                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)

            Text(model.elapsedText)
                .font(.system(size: 17, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white)

            Spacer(minLength: 4)

            Button {
                model.stopRecording()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text(model.state == .stopping ? "保存中…" : "停止")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.red.opacity(model.state == .stopping ? 0.5 : 0.92)))
            }
            .buttonStyle(.plain)
            .disabled(model.state != .recording)
        }
        .padding(.horizontal, 16)
        .frame(width: 300, height: 56)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.black.opacity(0.82)))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .onAppear { pulse = true }
    }
}
