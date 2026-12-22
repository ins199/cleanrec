import AppKit
import SwiftUI

struct MainView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                header

                if model.showResultBanner, let file = model.lastRecording {
                    resultBanner(file)
                }

                if model.showScreenshotBanner, let shot = model.lastScreenshot {
                    screenshotBanner(shot)
                }

                if let message = model.errorMessage {
                    errorBanner(message)
                }

                modeSection

                if model.mode == .window {
                    windowSection
                }

                optionsSection
                outputSection
                startButton
                screenshotRow
                permissionsRow

                if !model.recentFiles.isEmpty {
                    recentSection
                }
            }
            .padding(24)
        }
        .frame(width: 720, height: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .sheet(isPresented: $model.showWindowPicker) {
            WindowPickerView().environmentObject(model)
        }
        .onAppear {
            model.refreshPermissions()
            model.refreshRecent()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(
                        colors: [Color(red: 1.0, green: 0.33, blue: 0.30), Color(red: 0.86, green: 0.12, blue: 0.32)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ))
                Image(systemName: "record.circle.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 2) {
                Text("录屏")
                    .font(.system(size: 24, weight: .bold))
                Text("无广告 · 纯本地 · 系统声音 + 麦克风 · 快捷键 \(model.recordHotKey.display)")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if model.state != .idle {
                HStack(spacing: 6) {
                    Circle().fill(Color.red).frame(width: 8, height: 8)
                    Text(stateLabel)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.red.opacity(0.14)))
            }
        }
    }

    private var stateLabel: String {
        switch model.state {
        case .idle: return ""
        case .countdown: return "准备中…"
        case .recording: return "录制中 \(model.elapsedText)"
        case .stopping: return "保存中…"
        }
    }

    // MARK: - Banners

    private func resultBanner(_ file: RecordedFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 22))
                .foregroundStyle(.green)
            VStack(alignment: .leading, spacing: 1) {
                Text("录制完成").font(.system(size: 13, weight: .semibold))
                Text("\(file.name) · \(file.sizeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("播放") { NSWorkspace.shared.open(file.url) }
            Button("在 Finder 中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            }
            Button {
                model.showResultBanner = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.green.opacity(0.1)))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.green.opacity(0.25), lineWidth: 1)
        )
    }

    private func screenshotBanner(_ file: RecordedFile) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "photo.fill")
                .font(.system(size: 18))
                .foregroundStyle(.blue)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.screenshotBannerCopied ? "截屏完成，已复制到剪贴板" : "截屏已保存").font(.system(size: 13, weight: .semibold))
                Text("\(file.name) · \(file.sizeText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("打开") { NSWorkspace.shared.open(file.url) }
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            Button {
                model.showScreenshotBanner = false
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.blue.opacity(0.1)))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.blue.opacity(0.25), lineWidth: 1)
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button {
                model.errorMessage = nil
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.12)))
    }

    // MARK: - 录制模式

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("录制模式")
            HStack(spacing: 12) {
                ForEach(RecordingMode.allCases) { mode in
                    ModeCard(mode: mode, selected: model.mode == mode) {
                        model.mode = mode
                    }
                }
            }
        }
    }

    private var windowSection: some View {
        HStack(spacing: 10) {
            Image(systemName: "macwindow")
                .foregroundStyle(.secondary)
            if let choice = model.selectedWindow {
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(choice.appName) — \(choice.title)")
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(choice.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("还没有选择窗口")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(model.selectedWindow == nil ? "选择窗口…" : "更换窗口…") {
                model.windowPickerIntent = .record
                Task {
                    await model.loadWindowChoices()
                    model.showWindowPicker = true
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.accentColor.opacity(0.06)))
    }

    // MARK: - 录制选项

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("录制选项")
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 10
            ) {
                optionCell(
                    symbol: "speaker.wave.2.fill", tint: .blue,
                    title: "系统声音", subtitle: "录制电脑正在播放的声音",
                    isOn: $model.captureSystemAudio
                )
                optionCell(
                    symbol: "mic.fill", tint: .green,
                    title: "麦克风", subtitle: "录制你的解说 / 环境声",
                    isOn: $model.captureMicrophone
                )
                optionCell(
                    symbol: "cursorarrow.rays", tint: .orange,
                    title: "鼠标点击高亮", subtitle: "点击时显示圆形高亮",
                    isOn: $model.showClickHighlight
                )
                optionCell(
                    symbol: "keyboard.fill", tint: .purple,
                    title: "键盘按键显示", subtitle: "屏幕下方显示按键（需辅助功能权限）",
                    isOn: $model.showKeystrokes
                )
                optionCell(
                    symbol: "webcam.fill", tint: .teal,
                    title: "摄像头画中画", subtitle: "屏幕上叠加摄像头画面",
                    isOn: $model.showCameraPiP
                )
                optionCell(
                    symbol: "timer", tint: .pink,
                    title: "3 秒倒计时", subtitle: "开始前给自己一点准备时间",
                    isOn: $model.countdownEnabled
                )
            }
        }
    }

    private func optionCell(
        symbol: String, tint: Color, title: String, subtitle: String,
        isOn: Binding<Bool>
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(tint.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
    }

    // MARK: - 输出

    private var outputSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("输出")
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    pickerLabel("帧率")
                    Picker("", selection: $model.fps) {
                        Text("30 fps").tag(30)
                        Text("60 fps").tag(60)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 130)

                    pickerLabel("编码")
                    Picker("", selection: $model.codec) {
                        ForEach(VideoCodec.allCases) { codec in
                            Text(codec.title).tag(codec)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 150)

                    pickerLabel("画质")
                    Picker("", selection: $model.quality) {
                        ForEach(VideoQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 180)

                    Spacer(minLength: 0)
                }

                HStack(spacing: 8) {
                    Image(systemName: "folder.fill").foregroundStyle(.secondary)
                    Text(model.saveDirectory.path)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                    Spacer()
                    Button("更改…") { model.chooseSaveDirectory() }
                        .controlSize(.small)
                }

                hotKeyRow(
                    symbol: "keyboard",
                    title: "录制快捷键",
                    kind: .record,
                    combo: model.recordHotKey,
                    defaultCombo: .defaultRecord
                )

                hotKeyRow(
                    symbol: "camera.viewfinder",
                    title: "截屏快捷键",
                    kind: .screenshot,
                    combo: model.screenshotHotKey,
                    defaultCombo: .defaultScreenshot,
                    hint: "选区截屏"
                )

                HStack(spacing: 8) {
                    Image(systemName: "menubar.rectangle").foregroundStyle(.secondary)
                    Text("常驻后台")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Toggle("", isOn: $model.backgroundMode)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                    Text(model.backgroundMode ? "不显示 Dock 图标，菜单栏常驻（关闭窗口后仍在后台）" : "显示 Dock 图标")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
        }
    }

    private func pickerLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
    }

    private func hotKeyRow(
        symbol: String,
        title: String,
        kind: HotKeyKind,
        combo: HotKeyCombo,
        defaultCombo: HotKeyCombo,
        hint: String? = nil
    ) -> some View {
        let capturing = model.capturingHotKeyKind == kind
        return HStack(spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(title)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            Button {
                if capturing {
                    model.cancelHotKeyCapture()
                } else {
                    model.beginHotKeyCapture(kind: kind)
                }
            } label: {
                Text(capturing ? "请按下新快捷键…（Esc 取消）" : combo.display)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(capturing ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.07))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .stroke(capturing ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            if combo != defaultCombo {
                Button("恢复默认") { model.setHotKey(kind: kind, combo: defaultCombo) }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
            }
            Spacer()
            Text(hint ?? "需含 ⌘/⇧/⌥/⌃")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - 开始按钮

    private var startButton: some View {
        Button {
            model.toggleRecording()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: model.state == .recording ? "stop.fill" : "record.circle")
                    .font(.system(size: 18, weight: .semibold))
                Text(model.startButtonTitle)
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Text(model.recordHotKey.display)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.white.opacity(0.2)))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 22)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        model.state == .recording
                            ? AnyShapeStyle(Color.red)
                            : AnyShapeStyle(LinearGradient(
                                colors: [Color(red: 0.98, green: 0.25, blue: 0.27), Color(red: 0.84, green: 0.11, blue: 0.34)],
                                startPoint: .leading,
                                endPoint: .trailing
                            ))
                    )
            )
            .opacity(model.state == .countdown || model.state == .stopping ? 0.6 : 1)
        }
        .buttonStyle(.plain)
        .disabled(model.state == .countdown || model.state == .stopping)
    }

    // MARK: - 截屏

    private var screenshotRow: some View {
        HStack(spacing: 10) {
            Text("截屏")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            screenshotButton(title: "全屏截屏", symbol: "display") { model.takeScreenshot(.fullScreen) }
            screenshotButton(title: "选区截屏", symbol: "crop") { model.takeScreenshot(.area) }
            screenshotButton(title: "窗口截屏", symbol: "macwindow") { model.takeScreenshot(.window) }
            Spacer()
            Text("PNG · 自动复制到剪贴板 · 选区截屏 \(model.screenshotHotKey.display)")
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
        }
    }

    private func screenshotButton(title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(model.state != .idle)
    }

    // MARK: - 权限

    private var permissionsRow: some View {
        HStack(spacing: 8) {
            permissionChip(title: "屏幕录制", granted: model.screenPermitted) {
                model.requestScreenPermission()
            }
            if model.showKeystrokes {
                permissionChip(title: "辅助功能", granted: model.accessibilityPermitted) {
                    model.requestAccessibilityPermission()
                }
            }
            Spacer()
            Button("重新检查") { model.recheckPermissions() }
                .controlSize(.small)
                .buttonStyle(.link)
            Button("打开系统设置") { Permissions.openScreenSettings() }
                .controlSize(.small)
                .buttonStyle(.link)
        }
    }

    private func permissionChip(title: String, granted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(granted ? Color.green : Color.orange)
                Text("\(title)：\(granted ? "已授权" : "未授权")")
                    .foregroundStyle(granted ? Color.secondary : Color.primary)
            }
            .font(.system(size: 11.5, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(granted ? Color.green.opacity(0.1) : Color.orange.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }

    // MARK: - 最近录制

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("最近文件")
                Spacer()
                Button("在 Finder 中显示文件夹") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.saveDirectory])
                }
                .buttonStyle(.link)
                .font(.system(size: 11.5))
            }
            VStack(spacing: 6) {
                ForEach(model.recentFiles) { file in
                    RecentRow(file: file, onDelete: { model.deleteFile(file) })
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.secondary)
    }
}

struct ModeCard: View {
    let mode: RecordingMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: mode.symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            Text(mode.title).font(.system(size: 14, weight: .semibold))
            Text(mode.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 1.5 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture(perform: action)
    }
}

struct RecentRow: View {
    let file: RecordedFile
    var onDelete: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: file.url.pathExtension.lowercased() == "png" ? "photo" : "film")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 1) {
                Text(file.name)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                Text("\(file.sizeText) · \(file.dateText)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                NSWorkspace.shared.open(file.url)
            } label: {
                Label("播放", systemImage: "play.fill")
            }
            .controlSize(.small)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([file.url])
            } label: {
                Image(systemName: "folder")
            }
            .controlSize(.small)
            Button {
                onDelete?()
            } label: {
                Image(systemName: "trash")
            }
            .controlSize(.small)
            .help("移到废纸篓")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
    }
}
