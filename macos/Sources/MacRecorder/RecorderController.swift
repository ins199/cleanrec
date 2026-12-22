import AVFoundation
import Foundation
import ScreenCaptureKit

/// 负责 ScreenCaptureKit 的采集 + 写文件（SCRecordingOutput，macOS 15+）
@MainActor
final class RecorderController: NSObject {
    private var stream: SCStream?
    private var recordingOutput: SCRecordingOutput?
    private var activeURL: URL?

    var onStart: (() -> Void)?
    /// 录制结束/失败时回调一次：url + error（nil 表示成功）
    var onFinish: ((URL, Error?) -> Void)?

    func start(filter: SCContentFilter, configuration: SCStreamConfiguration, url: URL, codec: VideoCodec) async throws {
        let recConfig = SCRecordingOutputConfiguration()
        recConfig.outputURL = url
        recConfig.outputFileType = .mp4
        recConfig.videoCodecType = (codec == .hevc) ? .hevc : .h264

        let output = SCRecordingOutput(configuration: recConfig, delegate: self)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addRecordingOutput(output)

        self.recordingOutput = output
        self.stream = stream
        self.activeURL = url

        do {
            try await stream.startCapture()
        } catch {
            self.stream = nil
            self.recordingOutput = nil
            self.activeURL = nil
            throw error
        }
    }

    func stop() async {
        guard let stream else { return }
        do {
            try await stream.stopCapture()
        } catch {
            finish(error: error)
            return
        }
        // 正常路径由 SCRecordingOutputDelegate 回调结束；这里兜底防止卡在 stopping
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            self?.finish(error: nil)
        }
    }

    private func finish(error: Error?) {
        guard let url = activeURL else { return }
        let callback = onFinish
        activeURL = nil
        stream = nil
        recordingOutput = nil
        callback?(url, error)
    }
}

extension RecorderController: SCRecordingOutputDelegate {
    nonisolated func recordingOutputDidStartRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor [weak self] in
            self?.onStart?()
        }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.finish(error: error)
        }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor [weak self] in
            self?.finish(error: nil)
        }
    }
}

extension RecorderController: SCStreamDelegate {
    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        Task { @MainActor [weak self] in
            self?.finish(error: error)
        }
    }
}
