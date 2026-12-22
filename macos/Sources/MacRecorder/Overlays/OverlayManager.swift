import AppKit

@MainActor
final class OverlayManager {
    let countdown = CountdownController()
    let areaSelection = AreaSelectionController()
    let screenshotEditor = ScreenshotEditorController()
    let recordingBar = RecordingBarController()
    let recordingFrame = RecordingFrameController()
    let cameraPiP = CameraPiP()
    let keystrokes = KeystrokesController()

    /// 不该被录进画面的本应用窗口（控制条、选区高亮框）
    var captureExcludedWindowNumbers: [Int] {
        [recordingBar.windowNumber, recordingFrame.windowNumber].compactMap { $0 }
    }

    func runCountdown(seconds: Int) async {
        await countdown.run(seconds: seconds)
    }

    func selectArea() async -> AreaSelection? {
        await areaSelection.run()
    }

    func showRecordingBar(for model: AppModel) {
        recordingBar.show(for: model)
    }

    func hideRecordingBar() {
        recordingBar.hide()
    }

    func showRecordingFrame(rect: NSRect) {
        recordingFrame.show(rect: rect)
    }

    func hideRecordingFrame() {
        recordingFrame.hide()
    }
}
