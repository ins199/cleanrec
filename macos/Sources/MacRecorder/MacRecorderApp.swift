import AppKit
import Combine
import SwiftUI

@main
struct MacRecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private let model = AppModel.shared
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var cancellables = Set<AnyCancellable>()

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        applyActivationPolicy()
        setupMainMenu()
        setupMainWindow()
        setupStatusItem()
        setupHotKey()
        setupObservers()
        model.refreshPermissions()
        model.refreshRecent()
        NSApp.activate(ignoringOtherApps: true)

        if CommandLine.arguments.contains("--selftest") {
            Task { @MainActor in
                await model.runSelfTest()
                NSApp.terminate(nil)
            }
        }
    }

    private func applyActivationPolicy() {
        // 常驻后台：不显示 Dock 图标，只保留菜单栏状态项
        NSApp.setActivationPolicy(model.backgroundMode ? .accessory : .regular)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    /// 截图/选区前把主窗口藏起来（激活应用时不会把主窗口顶到最前，也不会被截进画面）。
    /// 返回调用前主窗口是否可见，用于截完后恢复。
    func hideMainWindowForCapture() -> Bool {
        guard let win = mainWindow, win.isVisible else { return false }
        win.orderOut(nil)
        return true
    }

    func restoreMainWindow(wasVisible: Bool) {
        if wasVisible {
            showMainWindow()
        }
    }

    // MARK: - Menu

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "关于 录屏", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 录屏", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 录屏", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu

        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
        NSApp.windowsMenu = windowMenu
    }

    // MARK: - Windows

    private func setupMainWindow() {
        let hosting = NSHostingView(rootView: MainView().environmentObject(model))
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 720),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "录屏"
        win.contentView = hosting
        win.isReleasedWhenClosed = false
        win.center()
        win.setFrameAutosaveName("MacRecorderMainWindow")
        mainWindow = win
        win.makeKeyAndOrderFront(nil)
    }

    @objc private func showMainWindowAction() {
        showMainWindow()
    }

    private func showMainWindow() {
        guard let win = mainWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    // MARK: - Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "录屏")
            button.image?.isTemplate = true
        }
        statusItem = item
        rebuildStatusMenu()
    }

    private func rebuildStatusMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()
        let hk = model.recordHotKey.display
        let toggleTitle = model.state == .recording ? "停止录制（\(hk)）" : "开始录制（\(hk)）"
        let toggle = NSMenuItem(title: toggleTitle, action: #selector(toggleRecordingFromMenu), keyEquivalent: "")
        toggle.target = self
        menu.addItem(toggle)

        let show = NSMenuItem(title: "显示主窗口", action: #selector(showMainWindowAction), keyEquivalent: "")
        show.target = self
        menu.addItem(show)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "退出", action: #selector(quitAction), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)

        statusItem.menu = menu
    }

    @objc private func toggleRecordingFromMenu() {
        model.toggleRecording()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func updateStatusButton() {
        guard let button = statusItem?.button else { return }
        if model.state == .recording {
            button.image = NSImage(systemSymbolName: "stop.circle.fill", accessibilityDescription: "录制中")
            button.title = " \(model.elapsedText)"
        } else {
            button.image = NSImage(systemSymbolName: "record.circle", accessibilityDescription: "录屏")
            button.title = ""
        }
        button.image?.isTemplate = true
    }

    // MARK: - Hotkey

    private func setupHotKey() {
        GlobalHotKey.shared.onPressed = { [weak self] in
            Task { @MainActor in self?.model.toggleRecording() }
        }
        GlobalHotKey.shared.onScreenshotPressed = { [weak self] in
            Task { @MainActor in self?.model.handleScreenshotHotKey() }
        }
        applyHotKeys()

        model.$recordHotKey
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.applyHotKeys() }
            }
            .store(in: &cancellables)

        model.$screenshotHotKey
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.applyHotKeys() }
            }
            .store(in: &cancellables)

        // 捕获新快捷键时临时注销全局热键，避免按到旧组合时误触发
        model.$capturingHotKeyKind
            .dropFirst()
            .sink { [weak self] kind in
                Task { @MainActor in
                    guard let self else { return }
                    if kind != nil {
                        GlobalHotKey.shared.unregisterAll()
                    } else {
                        self.applyHotKeys()
                    }
                }
            }
            .store(in: &cancellables)
    }

    private func applyHotKeys() {
        GlobalHotKey.shared.register(
            id: GlobalHotKey.recordID,
            keyCode: model.recordHotKey.keyCode,
            modifiers: model.recordHotKey.carbonModifiers
        )
        GlobalHotKey.shared.register(
            id: GlobalHotKey.screenshotID,
            keyCode: model.screenshotHotKey.keyCode,
            modifiers: model.screenshotHotKey.carbonModifiers
        )
    }

    // MARK: - Observers

    private func setupObservers() {
        model.$state
            .sink { [weak self] state in
                Task { @MainActor in self?.stateChanged(state) }
            }
            .store(in: &cancellables)

        model.$elapsed
            .sink { [weak self] _ in
                Task { @MainActor in self?.updateStatusButton() }
            }
            .store(in: &cancellables)

        model.$backgroundMode
            .dropFirst()
            .sink { [weak self] _ in
                Task { @MainActor in self?.applyActivationPolicy() }
            }
            .store(in: &cancellables)
    }

    private func stateChanged(_ state: AppModel.State) {
        if state == .recording {
            mainWindow?.orderOut(nil)
        } else if state == .idle && mainWindow?.isVisible == false {
            showMainWindow()
        }
        rebuildStatusMenu()
        updateStatusButton()
    }
}
