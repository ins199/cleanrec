import AppKit
import AVFoundation
import Combine
import ScreenCaptureKit

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()

    enum State: Equatable {
        case idle
        case countdown
        case recording
        case stopping
    }

    // MARK: - 设置（持久化到 UserDefaults）

    @Published var mode: RecordingMode = .fullScreen
    @Published var captureSystemAudio = true
    @Published var captureMicrophone = false
    @Published var showClickHighlight = true
    @Published var showKeystrokes = false
    @Published var showCameraPiP = false
    @Published var countdownEnabled = true
    @Published var backgroundMode = true
    @Published var fps = 30
    @Published var quality: VideoQuality = .original
    @Published var codec: VideoCodec = .h264
    @Published var recordHotKey: HotKeyCombo = .defaultRecord
    @Published var screenshotHotKey: HotKeyCombo = .defaultScreenshot
    @Published var capturingHotKeyKind: HotKeyKind?
    @Published private(set) var saveDirectory: URL

    // MARK: - 运行状态

    @Published private(set) var state: State = .idle
    @Published var elapsed: TimeInterval = 0
    @Published var errorMessage: String?
    @Published var lastRecording: RecordedFile?
    @Published var showResultBanner = false
    @Published var recentFiles: [RecordedFile] = []
    @Published var screenPermitted = false
    @Published var accessibilityPermitted = false
    @Published var showWindowPicker = false
    @Published var windowChoices: [WindowChoice] = []
    @Published var selectedWindow: WindowChoice?
    @Published var windowPickerIntent: WindowPickerIntent = .record
    @Published var lastScreenshot: RecordedFile?
    @Published var showScreenshotBanner = false
    @Published var screenshotBannerCopied = true

    let overlays = OverlayManager()
    private let recorder = RecorderController()
    private let defaults = UserDefaults.standard
    private var cancellables = Set<AnyCancellable>()
    private var elapsedTimer: Timer?
    private var recordingStart: Date?
    private var isStarting = false
    private var isScreenshotEditorRunning = false

    private enum Keys {
        static let mode = "mode"
        static let systemAudio = "captureSystemAudio"
        static let microphone = "captureMicrophone"
        static let clickHighlight = "showClickHighlight"
        static let keystrokes = "showKeystrokes"
        static let camera = "showCameraPiP"
        static let countdown = "countdownEnabled"
        static let backgroundMode = "backgroundMode"
        static let fps = "fps"
        static let quality = "quality"
        static let codec = "codec"
        static let saveDirectory = "saveDirectory"
        static let recordHotKey = "recordHotKey"
        static let screenshotHotKey = "screenshotHotKey"
    }

    private init() {
        let d = UserDefaults.standard
        mode = RecordingMode(rawValue: d.string(forKey: Keys.mode) ?? "") ?? .fullScreen
        captureSystemAudio = d.object(forKey: Keys.systemAudio) as? Bool ?? true
        captureMicrophone = d.object(forKey: Keys.microphone) as? Bool ?? false
        showClickHighlight = d.object(forKey: Keys.clickHighlight) as? Bool ?? true
        showKeystrokes = d.object(forKey: Keys.keystrokes) as? Bool ?? false
        showCameraPiP = d.object(forKey: Keys.camera) as? Bool ?? false
        countdownEnabled = d.object(forKey: Keys.countdown) as? Bool ?? true
        backgroundMode = d.object(forKey: Keys.backgroundMode) as? Bool ?? true
        fps = d.object(forKey: Keys.fps) as? Int ?? 30
        quality = VideoQuality(rawValue: d.string(forKey: Keys.quality) ?? "") ?? .original
        codec = VideoCodec(rawValue: d.string(forKey: Keys.codec) ?? "") ?? .h264
        if let data = d.data(forKey: Keys.recordHotKey),
           let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            recordHotKey = combo
        }
        if let data = d.data(forKey: Keys.screenshotHotKey),
           let combo = try? JSONDecoder().decode(HotKeyCombo.self, from: data) {
            screenshotHotKey = combo
        }

        let defaultDir = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("MacRecorder")
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Movies/MacRecorder")
        if let path = d.string(forKey: Keys.saveDirectory), !path.isEmpty {
            saveDirectory = URL(fileURLWithPath: path)
        } else {
            saveDirectory = defaultDir
        }

        bindPersistence()
        recorder.onFinish = { [weak self] url, error in
            self?.handleRecordingFinished(url: url, error: error)
        }
    }

    private func bindPersistence() {
        $mode.dropFirst().sink { [weak self] in self?.defaults.set($0.rawValue, forKey: Keys.mode) }.store(in: &cancellables)
        $captureSystemAudio.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.systemAudio) }.store(in: &cancellables)
        $captureMicrophone.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.microphone) }.store(in: &cancellables)
        $showClickHighlight.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.clickHighlight) }.store(in: &cancellables)
        $showKeystrokes.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.keystrokes) }.store(in: &cancellables)
        $showCameraPiP.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.camera) }.store(in: &cancellables)
        $countdownEnabled.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.countdown) }.store(in: &cancellables)
        $backgroundMode.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.backgroundMode) }.store(in: &cancellables)
        $fps.dropFirst().sink { [weak self] in self?.defaults.set($0, forKey: Keys.fps) }.store(in: &cancellables)
        $quality.dropFirst().sink { [weak self] in self?.defaults.set($0.rawValue, forKey: Keys.quality) }.store(in: &cancellables)
        $codec.dropFirst().sink { [weak self] in self?.defaults.set($0.rawValue, forKey: Keys.codec) }.store(in: &cancellables)
        $recordHotKey.dropFirst().sink { [weak self] combo in
            if let data = try? JSONEncoder().encode(combo) {
                self?.defaults.set(data, forKey: Keys.recordHotKey)
            }
        }.store(in: &cancellables)
        $screenshotHotKey.dropFirst().sink { [weak self] combo in
            if let data = try? JSONEncoder().encode(combo) {
                self?.defaults.set(data, forKey: Keys.screenshotHotKey)
            }
        }.store(in: &cancellables)
        $showCameraPiP.dropFirst().removeDuplicates().sink { [weak self] on in
            Task { @MainActor in self?.cameraToggleChanged(on) }
        }.store(in: &cancellables)
    }

    // MARK: - 状态文案

    var elapsedText: String {
        let total = Int(elapsed)
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%02d:%02d", m, s)
    }

    var startButtonTitle: String {
        switch state {
        case .idle:
            if mode == .window && selectedWindow == nil { return "选择窗口并开始录制" }
            return "开始录制"
        case .countdown: return "即将开始…"
        case .recording: return "停止录制"
        case .stopping: return "正在保存…"
        }
    }

    // MARK: - 权限

    func refreshPermissions() {
        screenPermitted = Permissions.hasScreenAccess
        accessibilityPermitted = Permissions.hasAccessibility
    }

    func requestScreenPermission() {
        Permissions.requestScreenAccess()
        refreshPermissions()
        if !screenPermitted {
            errorMessage = "授予「屏幕录制」权限后，需要退出并重新打开本应用才能生效。若开关已打开但仍显示未授权：请把开关关掉再打开一次，然后重新打开本应用。"
        }
    }

    func recheckPermissions() {
        refreshPermissions()
        if !screenPermitted {
            errorMessage = "仍未获得屏幕录制权限。如果系统设置里的开关已打开：请把开关关掉再重新打开一次，然后退出并重新打开本应用。"
        } else if errorMessage?.contains("屏幕录制权限") == true {
            errorMessage = nil
        }
    }

    func requestAccessibilityPermission() {
        Permissions.requestAccessibility()
        refreshPermissions()
        if !accessibilityPermitted {
            errorMessage = "请在「系统设置 → 隐私与安全性 → 辅助功能」里勾选本应用，按键显示才会生效。"
        }
    }

    // MARK: - 录制流程

    func toggleRecording() {
        switch state {
        case .idle:
            startRecording()
        case .recording:
            stopRecording()
        case .countdown, .stopping:
            break
        }
    }

    func startRecording() {
        guard state == .idle, !isStarting, !isScreenshotEditorRunning else { return }
        errorMessage = nil
        showResultBanner = false
        refreshPermissions()

        guard screenPermitted else {
            Permissions.requestScreenAccess()
            errorMessage = "尚未获得屏幕录制权限。请在「系统设置 → 隐私与安全性 → 屏幕录制」中允许本应用，然后重新打开本应用。"
            return
        }

        if mode == .window && selectedWindow == nil {
            windowPickerIntent = .record
            Task {
                await loadWindowChoices()
                showWindowPicker = true
            }
            return
        }

        isStarting = true
        Task { await performStart() }
    }

    private func performStart() async {
        defer { isStarting = false }

        if captureMicrophone {
            let granted = await Permissions.requestMicrophone()
            if !granted {
                captureMicrophone = false
                errorMessage = "未获得麦克风权限，本次不录制麦克风声音。"
            }
        }

        if showKeystrokes {
            refreshPermissions()
            if !accessibilityPermitted {
                Permissions.requestAccessibility()
                errorMessage = "按键显示需要「辅助功能」权限，本次录制将不显示按键。"
                showKeystrokes = false
            }
        }

        if showCameraPiP && !overlays.cameraPiP.isActive {
            let ok = await overlays.cameraPiP.start()
            if !ok {
                showCameraPiP = false
                errorMessage = "摄像头画中画启动失败（未授权或未检测到摄像头），本次不叠加摄像头。"
            }
        }

        var area: AreaSelection?
        if mode == .area {
            guard let selection = await overlays.selectArea() else {
                cleanupBeforeStart()
                return
            }
            area = selection
            overlays.showRecordingFrame(rect: selection.appKitGlobalRect)
        }

        if countdownEnabled {
            state = .countdown
            await overlays.runCountdown(seconds: 3)
        }

        do {
            try await beginCapture(area: area)
        } catch {
            errorMessage = "启动录制失败：\(error.localizedDescription)"
            cleanupBeforeStart()
        }
    }

    private func beginCapture(area: AreaSelection?) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let (filter, config) = try buildPlan(content: content, area: area)

        try FileManager.default.createDirectory(at: saveDirectory, withIntermediateDirectories: true)
        let url = makeOutputURL()

        try await recorder.start(filter: filter, configuration: config, url: url, codec: codec)

        recordingStart = Date()
        elapsed = 0
        state = .recording
        startElapsedTimer()
        overlays.showRecordingBar(for: self)
        if showKeystrokes {
            overlays.keystrokes.start()
        }
    }

    func stopRecording() {
        guard state == .recording else { return }
        state = .stopping
        Task { await recorder.stop() }
    }

    private func cleanupBeforeStart() {
        overlays.hideRecordingBar()
        overlays.hideRecordingFrame()
        overlays.keystrokes.stop()
        if overlays.cameraPiP.isActive {
            overlays.cameraPiP.stop()
            showCameraPiP = false
        }
        stopElapsedTimer()
        elapsed = 0
        state = .idle
    }

    private func handleRecordingFinished(url: URL, error: Error?) {
        stopElapsedTimer()
        overlays.hideRecordingBar()
        overlays.hideRecordingFrame()
        overlays.keystrokes.stop()
        if overlays.cameraPiP.isActive {
            overlays.cameraPiP.stop()
            showCameraPiP = false
        }
        elapsed = 0
        state = .idle

        if let error {
            try? FileManager.default.removeItem(at: url)
            errorMessage = "录制失败：\(error.localizedDescription)"
        } else {
            let file = RecordedFile(from: url)
            lastRecording = file
            showResultBanner = true
            refreshRecent()
        }
    }

    // MARK: - 采集计划

    private func buildPlan(content: SCShareableContent, area: AreaSelection?) throws -> (SCContentFilter, SCStreamConfiguration) {
        let config = SCStreamConfiguration()
        let filter: SCContentFilter
        var outputSize: CGSize

        switch mode {
        case .fullScreen:
            let display = content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays.first
            guard let display else { throw RecorderError.noDisplay }
            filter = SCContentFilter(display: display, excludingWindows: excludedOwnWindows(from: content))
            let scale = pixelScale(for: display)
            outputSize = CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale)

        case .area:
            guard let area, let display = content.displays.first(where: { $0.displayID == area.displayID }) else {
                throw RecorderError.noDisplay
            }
            filter = SCContentFilter(display: display, excludingWindows: excludedOwnWindows(from: content))
            config.sourceRect = area.rectInDisplayPoints
            outputSize = CGSize(
                width: area.rectInDisplayPoints.width * area.pixelScale,
                height: area.rectInDisplayPoints.height * area.pixelScale
            )

        case .window:
            let window = selectedWindow.flatMap { sel in
                content.windows.first { $0.windowID == sel.id }
            } ?? selectedWindow?.window
            guard let window else { throw RecorderError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: window)
            let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
            outputSize = CGSize(width: window.frame.width * scale, height: window.frame.height * scale)
            config.scalesToFit = true
            config.ignoreShadowsSingleWindow = true
        }

        var w = outputSize.width
        var h = outputSize.height
        if let maxPixel = quality.maxPixel, max(w, h) > maxPixel {
            let ratio = maxPixel / max(w, h)
            w *= ratio
            h *= ratio
        }

        config.width = max(2, evenInt(w))
        config.height = max(2, evenInt(h))
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        config.showMouseClicks = showClickHighlight
        config.capturesAudio = captureSystemAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 2
        config.captureMicrophone = captureMicrophone
        config.queueDepth = 5
        return (filter, config)
    }

    /// 本应用自己的控制条/高亮框不进画面（单靠 sharingType 不够稳，再显式排除一次）
    private func excludedOwnWindows(from content: SCShareableContent) -> [SCWindow] {
        let ids = overlays.captureExcludedWindowNumbers
        guard !ids.isEmpty else { return [] }
        return content.windows.filter { ids.contains(Int($0.windowID)) }
    }

    private func pixelScale(for display: SCDisplay) -> CGFloat {
        if let screen = NSScreen.screens.first(where: { $0.displayID == display.displayID }) {
            return screen.backingScaleFactor
        }
        return 2
    }

    private func evenInt(_ value: CGFloat) -> Int {
        let v = Int(value.rounded())
        return v - (v % 2)
    }

    private func makeOutputURL() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let base = "录屏_\(formatter.string(from: Date()))"
        var url = saveDirectory.appendingPathComponent("\(base).mp4")
        var index = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = saveDirectory.appendingPathComponent("\(base)_\(index).mp4")
            index += 1
        }
        return url
    }

    // MARK: - 计时

    private func startElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.recordingStart else { return }
                self.elapsed = Date().timeIntervalSince(start)
            }
        }
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        recordingStart = nil
    }

    // MARK: - 文件

    func refreshRecent() {
        let fm = FileManager.default
        let urls = (try? fm.contentsOfDirectory(
            at: saveDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let files = urls
            .filter { ["mp4", "mov", "m4v", "png"].contains($0.pathExtension.lowercased()) }
            .map { RecordedFile(from: $0) }
            .sorted { $0.modified > $1.modified }
        recentFiles = Array(files.prefix(6))
    }

    func deleteFile(_ file: RecordedFile) {
        do {
            try FileManager.default.trashItem(at: file.url, resultingItemURL: nil)
            if lastRecording?.id == file.id {
                lastRecording = nil
                showResultBanner = false
            }
            if lastScreenshot?.id == file.id {
                lastScreenshot = nil
                showScreenshotBanner = false
            }
            refreshRecent()
        } catch {
            errorMessage = "移入废纸篓失败：\(error.localizedDescription)"
        }
    }

    func chooseSaveDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = saveDirectory
        panel.prompt = "选择"
        panel.message = "选择录制文件的保存文件夹"
        if panel.runModal() == .OK, let url = panel.url {
            saveDirectory = url
            defaults.set(url.path, forKey: Keys.saveDirectory)
            refreshRecent()
        }
    }

    // MARK: - 窗口选择

    func loadWindowChoices() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let myPID = ProcessInfo.processInfo.processIdentifier
            let ignoredBundles: Set<String> = [
                "com.apple.dock", "com.apple.WindowManager",
                "com.apple.controlcenter", "com.apple.notificationcenterui"
            ]
            var list: [WindowChoice] = []
            for w in content.windows {
                guard let app = w.owningApplication else { continue }
                if app.processID == myPID { continue }
                guard w.isOnScreen, w.windowLayer == 0 else { continue }
                guard w.frame.width >= 120, w.frame.height >= 90 else { continue }
                if ignoredBundles.contains(app.bundleIdentifier) { continue }
                let title = (w.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty { continue }
                let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleIdentifier)
                    .map { NSWorkspace.shared.icon(forFile: $0.path) }
                list.append(WindowChoice(
                    id: w.windowID,
                    appName: app.applicationName,
                    title: title,
                    subtitle: "\(Int(w.frame.width)) × \(Int(w.frame.height))",
                    icon: icon,
                    window: w
                ))
            }
            windowChoices = list.sorted { ($0.appName, $0.title) < ($1.appName, $1.title) }
        } catch {
            windowChoices = []
            errorMessage = "获取窗口列表失败：\(error.localizedDescription)"
        }
    }

    func confirmWindowPicker() {
        guard selectedWindow != nil else { return }
        showWindowPicker = false
        switch windowPickerIntent {
        case .record:
            startRecording()
        case .screenshot:
            Task { await captureScreenshot(kind: .window, area: nil) }
        }
    }

    // MARK: - 截屏

    func takeScreenshot(_ kind: ScreenshotKind) {
        guard state == .idle, !isScreenshotEditorRunning else { return }
        errorMessage = nil
        refreshPermissions()
        guard screenPermitted else {
            Permissions.requestScreenAccess()
            errorMessage = "尚未获得屏幕录制权限，无法截屏。请在「系统设置 → 隐私与安全性 → 屏幕录制」中授权后重新打开本应用。"
            return
        }
        if kind == .window && selectedWindow == nil {
            windowPickerIntent = .screenshot
            Task {
                await loadWindowChoices()
                showWindowPicker = true
            }
            return
        }
        Task { await captureScreenshot(kind: kind, area: nil) }
    }

    private func captureScreenshot(kind: ScreenshotKind, area: AreaSelection?) async {
        let wasVisible = AppDelegate.shared?.hideMainWindowForCapture() ?? false
        defer { AppDelegate.shared?.restoreMainWindow(wasVisible: wasVisible) }

        if kind == .area {
            await runScreenshotEditor()
            return
        }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let (filter, config) = try buildScreenshotPlan(kind: kind, area: area, content: content)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            try finishScreenshot(image: image, copyToClipboard: true)
        } catch {
            errorMessage = "截屏失败：\(error.localizedDescription)"
        }
    }

    /// 微信截图式流程：框选 → 冻结 + 标注 → ✓/Enter 进剪贴板（保存 PNG）
    private func runScreenshotEditor() async {
        guard !isScreenshotEditorRunning else { return }
        isScreenshotEditorRunning = true
        defer { isScreenshotEditorRunning = false }

        let outcome = await overlays.screenshotEditor.run { [weak self] selection in
            guard let self else { return nil }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                let (filter, config) = try self.buildScreenshotPlan(kind: .area, area: selection, content: content)
                return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            } catch {
                return nil
            }
        }
        guard let outcome else { return }
        do {
            try finishScreenshot(image: outcome.image, copyToClipboard: outcome.copyToClipboard)
        } catch {
            errorMessage = "截屏失败：\(error.localizedDescription)"
        }
    }

    private func finishScreenshot(image: CGImage, copyToClipboard: Bool) throws {
        try FileManager.default.createDirectory(at: saveDirectory, withIntermediateDirectories: true)
        let url = makeScreenshotURL()
        guard let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
            errorMessage = "截屏失败：PNG 编码错误"
            return
        }
        try png.write(to: url)

        if copyToClipboard {
            let nsImage = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([nsImage])
        }

        screenshotBannerCopied = copyToClipboard
        lastScreenshot = RecordedFile(from: url)
        showScreenshotBanner = true
        refreshRecent()
        errorMessage = nil
    }

    private func buildScreenshotPlan(
        kind: ScreenshotKind,
        area: AreaSelection?,
        content: SCShareableContent
    ) throws -> (SCContentFilter, SCStreamConfiguration) {
        let config = SCStreamConfiguration()
        let filter: SCContentFilter
        var outputSize: CGSize

        switch kind {
        case .fullScreen:
            let display = content.displays.first { $0.displayID == CGMainDisplayID() } ?? content.displays.first
            guard let display else { throw RecorderError.noDisplay }
            filter = SCContentFilter(display: display, excludingWindows: [])
            let scale = pixelScale(for: display)
            outputSize = CGSize(width: CGFloat(display.width) * scale, height: CGFloat(display.height) * scale)

        case .area:
            guard let area, let display = content.displays.first(where: { $0.displayID == area.displayID }) else {
                throw RecorderError.noDisplay
            }
            filter = SCContentFilter(display: display, excludingWindows: [])
            config.sourceRect = area.rectInDisplayPoints
            outputSize = CGSize(
                width: area.rectInDisplayPoints.width * area.pixelScale,
                height: area.rectInDisplayPoints.height * area.pixelScale
            )

        case .window:
            let window = selectedWindow.flatMap { sel in
                content.windows.first { $0.windowID == sel.id }
            } ?? selectedWindow?.window
            guard let window else { throw RecorderError.noWindow }
            filter = SCContentFilter(desktopIndependentWindow: window)
            let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
            outputSize = CGSize(width: window.frame.width * scale, height: window.frame.height * scale)
            config.scalesToFit = true
            config.ignoreShadowsSingleWindow = true
        }

        config.width = max(2, evenInt(outputSize.width))
        config.height = max(2, evenInt(outputSize.height))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = false
        return (filter, config)
    }

    private func makeScreenshotURL() -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let base = "截屏_\(formatter.string(from: Date()))"
        var url = saveDirectory.appendingPathComponent("\(base).png")
        var index = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = saveDirectory.appendingPathComponent("\(base)_\(index).png")
            index += 1
        }
        return url
    }

    // MARK: - 自测（--selftest）

    private var selftestFinishCont: CheckedContinuation<(URL, Error?), Never>?

    func runSelfTest() async {
        print("SELFTEST screen=\(Permissions.hasScreenAccess) ax=\(Permissions.hasAccessibility)")

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let (filter, config) = try buildScreenshotPlan(kind: .fullScreen, area: nil, content: content)
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            if let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) {
                let url = URL(fileURLWithPath: "/tmp/cleanrec_selftest_shot.png")
                try png.write(to: url)
                print("SELFTEST screenshot OK \(image.width)x\(image.height) bytes=\(png.count)")
            } else {
                print("SELFTEST screenshot FAIL encode")
            }
        } catch {
            print("SELFTEST screenshot FAIL \(error)")
        }

        do {
            let savedMode = mode
            mode = .fullScreen
            defer { mode = savedMode }
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let (filter, config) = try buildPlan(content: content, area: nil)
            config.width = 1280
            config.height = 720
            config.captureMicrophone = false
            let url = URL(fileURLWithPath: "/tmp/cleanrec_selftest_rec.mp4")
            try? FileManager.default.removeItem(at: url)

            let savedHandler = recorder.onFinish
            let result: (URL, Error?) = await withCheckedContinuation { (cont: CheckedContinuation<(URL, Error?), Never>) in
                selftestFinishCont = cont
                recorder.onFinish = { [weak self] u, e in
                    let c = self?.selftestFinishCont
                    self?.selftestFinishCont = nil
                    c?.resume(returning: (u, e))
                }
                Task {
                    do {
                        try await self.recorder.start(filter: filter, configuration: config, url: url, codec: .h264)
                    } catch {
                        let c = self.selftestFinishCont
                        self.selftestFinishCont = nil
                        c?.resume(returning: (url, error))
                        return
                    }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    await self.recorder.stop()
                }
            }
            recorder.onFinish = savedHandler
            if let error = result.1 {
                print("SELFTEST record FAIL \(error)")
            } else {
                let size = (try? FileManager.default.attributesOfItem(atPath: result.0.path)[.size] as? Int) ?? 0
                print("SELFTEST record OK \(result.0.path) bytes=\(size)")
            }
        } catch {
            print("SELFTEST record FAIL \(error)")
        }

        print("SELFTEST done")
    }

    // MARK: - 快捷键设置

    private var hotKeyMonitor: Any?

    func setHotKey(kind: HotKeyKind, combo: HotKeyCombo) {
        switch kind {
        case .record: recordHotKey = combo
        case .screenshot: screenshotHotKey = combo
        }
    }

    func handleScreenshotHotKey() {
        guard state == .idle else { return }
        takeScreenshot(.area)
    }

    func beginHotKeyCapture(kind: HotKeyKind) {
        guard state == .idle else { return }
        capturingHotKeyKind = kind
        stopHotKeyCaptureMonitor()
        hotKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.capturingHotKeyKind != nil else { return event }
            if event.keyCode == 53 {
                self.cancelHotKeyCapture()
                return nil
            }
            if let combo = HotKeyCombo.from(event: event) {
                self.setHotKey(kind: kind, combo: combo)
                self.capturingHotKeyKind = nil
                self.stopHotKeyCaptureMonitor()
                return nil
            }
            self.errorMessage = "快捷键需要包含至少一个修饰键（⌘ / ⇧ / ⌥ / ⌃），按 Esc 取消。"
            return nil
        }
    }

    func cancelHotKeyCapture() {
        capturingHotKeyKind = nil
        stopHotKeyCaptureMonitor()
    }

    private func stopHotKeyCaptureMonitor() {
        if let monitor = hotKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        hotKeyMonitor = nil
    }

    // MARK: - 摄像头开关（空闲时实时预览）

    private func cameraToggleChanged(_ on: Bool) {
        guard state == .idle else { return }
        if on {
            Task {
                let ok = await overlays.cameraPiP.start()
                if !ok {
                    showCameraPiP = false
                    errorMessage = "无法启动摄像头：未授权或未检测到摄像头。"
                }
            }
        } else {
            overlays.cameraPiP.stop()
        }
    }
}
