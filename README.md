# CleanRec

> 无广告、纯本地、开源的 **macOS / Windows 录屏 + 截屏** 工具。

![macOS 界面](docs/screenshot-macos.png)
![Windows 界面](docs/screenshot-windows.png)

## 功能

- **录屏**：全屏 / 选区（框选任意区域）/ 窗口
- **声音**：系统声音 + 麦克风（可同时录并混音）
- **截屏**：全屏 / 选区 / 窗口，保存为 PNG 并**自动复制到剪贴板**
  - 选区截屏参考微信截图：框选后出现标注工具条（矩形 / 椭圆 / 箭头 / 画笔 / 撤销 / 保存 / ✓），点 ✓ 或按 Enter 即复制到剪贴板，直接 ⌘V / Ctrl+V 粘贴；Esc 取消，⌘Z / Ctrl+Z 撤销
- **选区高亮**：选区录制时屏幕上用红色边框标出正在录制的范围
- **常驻后台**：默认不显示 Dock / 任务栏图标，菜单栏（macOS）/ 系统托盘（Windows）常驻；关闭主窗口仍在后台运行（可在界面里关掉）
- 录制前 3 秒倒计时、可自定义的全局快捷键、录制控制条（计时 + 停止）、最近文件列表（可删除）
- 鼠标点击高亮、键盘按键显示、摄像头画中画（macOS）
- 完全本地，无账号、无上传、无广告；保存位置可自定义

| 功能 | macOS（原生 Swift） | Windows（Electron） |
| --- | :---: | :---: |
| 全屏 / 选区 / 窗口 录屏 | ✅ | ✅ |
| 系统声音 + 麦克风 | ✅ | ✅ |
| 选区录制高亮边框 | ✅ | ✅ |
| 3 秒倒计时 / 控制条 | ✅ | ✅ |
| 全屏 / 选区 / 窗口 截屏（+剪贴板） | ✅ | ✅ |
| 鼠标点击高亮 | ✅ | — |
| 键盘按键显示 | ✅ | — |
| 摄像头画中画 | ✅ | — |
| 帧率 30 / 60 fps | ✅ | ✅ |
| 全局快捷键（可自定义） | ⌘⇧R 录制 / ⌘⇧S 选区截屏 | Ctrl+Shift+R 录制 / Ctrl+Shift+S 选区截屏 |

## 下载

- 在 [Releases](../../releases) 或 CI 的 **Actions → build** 产物里下载：
  - `CleanRec-x.y.z.exe`（Windows 安装包）与 `CleanRec-x.y.z-portable.exe`（便携版）
  - `CleanRec-macOS.zip`（macOS 应用，解压后拖进 Applications）

## 从源码构建

### macOS 15+（原生，不需要完整 Xcode）

```bash
cd macos
bash scripts/build-app.sh     # 生成 dist/MacRecorder.app（ad-hoc 签名）
open dist/MacRecorder.app
```

只依赖 CommandLineTools 里的 `swiftc`。

首次使用需授权：

1. **屏幕录制**：系统设置 → 隐私与安全性 → 屏幕录制 → 勾选「录屏」，**授权后需重新打开应用**
   - 如果开关已打开但应用仍显示未授权：说明授权记录对应的是旧版二进制。把开关关掉再打开一次（或终端执行 `tccutil reset ScreenCapture com.imsprojo2fan.macrecorder` 后重新授权），再重新打开应用
   - 构建脚本的 `codesign` 使用稳定的 designated requirement（只绑定 bundle id、不绑定 cdhash），重新编译后不需要重新授权
2. **麦克风 / 摄像头**：按提示允许即可
3. **键盘按键显示**（可选）：需要「辅助功能」权限

### Windows 10 / 11

```bash
cd windows
npm install
npm start              # 直接运行
npm run dist:win       # 打包 NSIS 安装包 + 便携版 exe → windows/dist
```

需要 Node.js 18+。Windows 上不需要额外的屏幕录制权限（系统声音走 loopback）。

## 使用

- 默认保存位置：macOS `~/Movies/MacRecorder`，Windows `视频\CleanRec`（界面里可改）
- 文件名：`录屏_20261222_133000.mp4` / `截屏_20261222_133000.png`
- 快捷键：默认 `⌘⇧R`（macOS）/ `Ctrl+Shift+R`（Windows）开始 / 停止录制，`⌘⇧S` / `Ctrl+Shift+S` 选区截屏；在「输出」区点击快捷键按钮可分别自定义（按下新的组合键即可，需带修饰键）
- 录制开始时主窗口自动隐藏，停止后自动弹出结果

## 项目结构

```
cleanrec/
├── macos/               # macOS 原生版（Swift + SwiftUI + ScreenCaptureKit）
│   ├── Sources/MacRecorder/
│   │   ├── AppModel.swift            状态机 / 设置 / 采集计划
│   │   ├── RecorderController.swift  SCStream + SCRecordingOutput
│   │   ├── MainView.swift            主界面
│   │   └── Overlays/                 倒计时、选区、控制条、高亮框、画中画、按键
│   ├── scripts/build-app.sh          编译 + 打包 .app + ad-hoc 签名
│   └── Resources/AppIcon.icns
├── windows/             # Windows 版（Electron）
│   ├── main.js          主进程：截图、窗口选择、控制条、快捷键、IPC
│   ├── preload.js
│   └── renderer/        界面 + 录制（MediaRecorder）
└── .github/workflows/build.yml       自动构建 Windows 安装包 / macOS 应用
```

## 技术实现

**macOS**

- 录制：`ScreenCaptureKit` 的 `SCStream` + `SCRecordingOutput`（macOS 15+），由系统直接写入 MP4（H.264 / HEVC），画面 + 系统声 + 麦克风一次搞定，**无需安装任何音频驱动**
- 点击高亮：`SCStreamConfiguration.showMouseClicks`（系统内建）
- 截屏：`SCScreenshotManager.captureImage` + `NSPasteboard`
- 选区：全屏覆盖层拖拽框选 → `SCStreamConfiguration.sourceRect`
- 快捷键：Carbon `RegisterEventHotKey`

**Windows**

- 录制：`desktopCapturer` + `getUserMedia` + `MediaRecorder`（优先 MP4/H.264，不支持则 WebM）
- 系统声音：desktop 源的 loopback 音轨；与麦克风在 `AudioContext` 里混音
- 选区：先截全屏，全屏浮层框选，录屏时用 canvas 按坐标裁剪
- 截屏：`desktopCapturer` 高分辨率缩略图 → `nativeImage.crop` → PNG
- 控制条 / 选区高亮框通过 `setContentProtection(true)` 排除在录制画面之外

## 已知限制

- macOS 版依赖 macOS 15+（`SCRecordingOutput`）
- Windows 版暂不支持点击高亮 / 按键显示 / 摄像头画中画
- 录制中不能截屏
- 多显示器场景：目前在主显示器上选区；其他屏幕上的录制 / 截屏以主屏为准

## 参考

- 产品形态参考 **Omi 录屏专家**
- 开源同类项目 [QuickRecorder](https://github.com/lihaoyun6/QuickRecorder)（Swift + ScreenCaptureKit）

## License

[MIT](LICENSE)
