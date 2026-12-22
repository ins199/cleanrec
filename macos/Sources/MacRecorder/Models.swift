import AppKit
import Carbon
import Foundation
import ScreenCaptureKit

struct HotKeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var command: Bool
    var shift: Bool
    var option: Bool
    var control: Bool

    static let defaultRecord = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_R),
        command: true,
        shift: true,
        option: false,
        control: false
    )

    static let defaultScreenshot = HotKeyCombo(
        keyCode: UInt32(kVK_ANSI_S),
        command: true,
        shift: true,
        option: false,
        control: false
    )

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if command { m |= UInt32(cmdKey) }
        if shift { m |= UInt32(shiftKey) }
        if option { m |= UInt32(optionKey) }
        if control { m |= UInt32(controlKey) }
        return m
    }

    var display: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        s += HotKeyCombo.keyName(for: keyCode)
        return s
    }

    static func from(event: NSEvent) -> HotKeyCombo? {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard !flags.isEmpty else { return nil }
        return HotKeyCombo(
            keyCode: UInt32(event.keyCode),
            command: flags.contains(.command),
            shift: flags.contains(.shift),
            option: flags.contains(.option),
            control: flags.contains(.control)
        )
    }

    static func keyName(for keyCode: UInt32) -> String {
        if let s = keyNames[Int(keyCode)] { return s }
        return "Key\(keyCode)"
    }

    private static let keyNames: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D", kVK_ANSI_E: "E",
        kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H", kVK_ANSI_I: "I", kVK_ANSI_J: "J",
        kVK_ANSI_K: "K", kVK_ANSI_L: "L", kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O",
        kVK_ANSI_P: "P", kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X", kVK_ANSI_Y: "Y",
        kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3", kVK_ANSI_4: "4",
        kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7", kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=", kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";", kVK_ANSI_Quote: "'",
        kVK_ANSI_Comma: ",", kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`"
    ]
}

enum RecordingMode: String, CaseIterable, Identifiable {
    case fullScreen
    case area
    case window

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullScreen: return "全屏录制"
        case .area: return "选区录制"
        case .window: return "窗口录制"
        }
    }

    var subtitle: String {
        switch self {
        case .fullScreen: return "录制整个屏幕，含菜单栏与程序坞"
        case .area: return "拖拽框选屏幕上的任意区域"
        case .window: return "只录制某一个应用窗口"
        }
    }

    var symbol: String {
        switch self {
        case .fullScreen: return "display"
        case .area: return "crop"
        case .window: return "macwindow"
        }
    }
}

enum ScreenshotKind {
    case fullScreen
    case area
    case window
}

enum HotKeyKind {
    case record
    case screenshot
}

enum WindowPickerIntent {
    case record
    case screenshot
}

enum VideoQuality: String, CaseIterable, Identifiable {
    case original
    case p1080
    case p720

    var id: String { rawValue }

    var title: String {
        switch self {
        case .original: return "原画"
        case .p1080: return "1080p"
        case .p720: return "720p"
        }
    }

    /// 长边上限（像素）
    var maxPixel: CGFloat? {
        switch self {
        case .original: return nil
        case .p1080: return 1920
        case .p720: return 1280
        }
    }
}

enum VideoCodec: String, CaseIterable, Identifiable {
    case h264
    case hevc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        }
    }
}

struct RecordedFile: Identifiable, Equatable {
    let id: String
    let url: URL
    let name: String
    let size: Int64
    let modified: Date

    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }

    var dateText: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: modified)
    }

    init(from url: URL) {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        self.id = url.path
        self.url = url
        self.name = url.lastPathComponent
        self.size = Int64(values?.fileSize ?? 0)
        self.modified = values?.contentModificationDate ?? Date()
    }
}

struct WindowChoice: Identifiable {
    let id: CGWindowID
    let appName: String
    let title: String
    let subtitle: String
    let icon: NSImage?
    let window: SCWindow
}

struct AreaSelection {
    let displayID: CGDirectDisplayID
    let rectInDisplayPoints: CGRect
    let pixelScale: CGFloat
    /// AppKit 全局坐标（左下原点），用于在屏幕上叠加录制区域高亮框
    let appKitGlobalRect: NSRect
}

enum RecorderError: LocalizedError {
    case noDisplay
    case noWindow

    var errorDescription: String? {
        switch self {
        case .noDisplay: return "找不到可录制的屏幕"
        case .noWindow: return "找不到要录制的窗口，请重新选择"
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
