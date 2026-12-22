import AppKit
import Carbon

/// 全局快捷键（Carbon RegisterEventHotKey），支持注册多个：
/// id 1 = 开始/停止录制，id 2 = 选区截屏
final class GlobalHotKey {
    static let shared = GlobalHotKey()

    static let recordID: UInt32 = 1
    static let screenshotID: UInt32 = 2

    private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
    private var handlerRef: EventHandlerRef?
    private let signature: OSType = 0x4D525243 // 'MRRC'

    var onPressed: (() -> Void)?
    var onScreenshotPressed: (() -> Void)?

    func register(id: UInt32, keyCode: UInt32, modifiers: UInt32) {
        unregister(id: id)
        installHandlerIfNeeded()

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: signature, id: id)
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if let ref { hotKeyRefs[id] = ref }
    }

    func unregister(id: UInt32) {
        if let ref = hotKeyRefs.removeValue(forKey: id) {
            UnregisterEventHotKey(ref)
        }
    }

    func unregisterAll() {
        for (_, ref) in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()

        // C 函数指针不能捕获上下文，通过 userData 拿回 self
        InstallEventHandler(GetApplicationEventTarget(), { (_, event, userData) -> OSStatus in
            guard let event, let userData else { return noErr }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(
                event,
                EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID),
                nil,
                MemoryLayout<EventHotKeyID>.size,
                nil,
                &hkID
            )
            guard status == noErr else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(userData).takeUnretainedValue()
            if hkID.id == GlobalHotKey.recordID {
                hotKey.onPressed?()
            } else if hkID.id == GlobalHotKey.screenshotID {
                hotKey.onScreenshotPressed?()
            }
            return noErr
        }, 1, &eventType, userData, &handlerRef)
    }
}
