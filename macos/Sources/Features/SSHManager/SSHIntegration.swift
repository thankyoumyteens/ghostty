import SwiftUI

enum SSHOpen: CaseIterable {
    case tab, window, right, down
    var label: String {
        switch self {
        case .tab: return sshText("Open in New Tab", "在新标签页中打开")
        case .window: return sshText("Open in New Window", "在新窗口中打开")
        case .right: return sshText("Split Right", "向右分屏")
        case .down: return sshText("Split Down", "向下分屏")
        }
    }
}

private final class SSHLauncherWindow: NSWindow {
    @IBAction func close(_ sender: Any) {
        performClose(sender)
    }
}

@MainActor final class SSHIntegration: NSObject {
    static let shared = SSHIntegration()
    static let quick = Notification.Name("com.walter.ghostty.quick")
    private var last: UUID?
    private var launcher: NSWindow?

    func showLauncher(_ app: Ghostty.App) {
        if let launcher {
            launcher.makeKeyAndOrderFront(nil)
            return
        }
        let window = SSHLauncherWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = sshText("SSH Servers", "SSH 服务器")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.tabbingMode = .disallowed
        let picker = SSHSidebar(openLocal: {
            _ = TerminalController.newWindow(app)
        }) { [weak self] profile, _ in
            self?.open(profile, .window, in: app)
        }
        window.contentView = NSHostingView(rootView: picker.frame(minWidth: 320, minHeight: 320))
        window.center()
        launcher = window
        window.makeKeyAndOrderFront(nil)
    }

    // The terminal presents asynchronously. Keep the picker until that window
    // takes focus so closing it never triggers quit-after-last-window-closed.
    func dismissLauncher() {
        launcher?.close()
        launcher = nil
    }

    static func installMenu() {
        guard let main = NSApp.mainMenu else { return }
        let menu = NSMenu(title: "SSH")
        let item = NSMenuItem(title: "SSH", action: nil, keyEquivalent: "")
        item.submenu = menu
        main.insertItem(item, at: max(1, main.items.count - 2))
        for (name, key, action) in [
            (sshText("Toggle SSH Sidebar", "切换 SSH 侧边栏"), "s", #selector(toggle)),
            (sshText("Quick Connect…", "快速连接…"), "k", #selector(showQuick)),
            (sshText("Reconnect Last Server", "重新连接上次服务器"), "", #selector(reconnect))
        ] {
            let entry = menu.addItem(withTitle: name, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = [.option, .command]
            entry.target = shared
        }
    }
    @objc func toggle() {
        let prefs = UserDefaults.standard
        prefs.set(!(prefs.object(forKey: "sshVisible") as? Bool ?? true), forKey: "sshVisible")
        if let controller = NSApp.keyWindow?.windowController as? TerminalController {
            controller.window?.makeFirstResponder(controller.focusedSurface)
        }
    }
    @objc func showQuick() {
        NotificationCenter.default.post(name: Self.quick, object: NSApp.keyWindow)
    }
    @objc func reconnect() {
        let data = SSHStore.shared.library
        guard let p = data.profiles.first(where: { $0.id == (last ?? data.recent.first) }) else {
            NSSound.beep()
            return
        }
        if let controller = NSApp.keyWindow?.windowController as? TerminalController {
            open(p, .tab, in: controller.ghostty, from: controller)
        } else if let app = (NSApp.delegate as? AppDelegate)?.ghostty {
            open(p, .window, in: app)
        }
    }
    func open(_ p: SSHProfile, _ mode: SSHOpen, in app: Ghostty.App, from controller: TerminalController? = nil) {
        guard let command = try? SSHCommandBuilder.sessionCommand(p) else {
            NSSound.beep()
            return
        }
        var config = Ghostty.SurfaceConfiguration()
        config.command = command
        config.waitAfterCommand = false
        switch mode {
        case .tab:
            guard
                let tab = TerminalController.newTab(
                    app, from: controller?.window, withBaseConfig: config)
            else { return }
            tab.titleOverride = p.name
        case .window:
            TerminalController.newWindow(app, withBaseConfig: config).titleOverride =
                p.name
        case .right, .down:
            guard let controller, let surface = controller.focusedSurface,
                let split = controller.newSplit(
                    at: surface, direction: mode == .right ? .right : .down, baseConfig: config)
            else { return }
            split.titleOverride = p.name
        }
        last = p.id
        SSHStore.shared.change { data in
            data.recent = [p.id] + data.recent.filter { $0 != p.id }.prefix(11)
        }
    }
}

struct SSHWorkspace<Content: View>: View {
    weak var controller: TerminalController?
    @ViewBuilder let content: () -> Content
    @AppStorage("sshVisible") private var visible = true
    @AppStorage("sshWidth") private var width = 240.0
    @GestureState private var offset = 0.0
    @State private var quick = false
    @State private var pending: (SSHProfile, SSHOpen)?
    var body: some View {
        HStack(spacing: 0) {
            if visible {
                SSHSidebar { [weak controller] p, mode in
                    if let controller { SSHIntegration.shared.open(p, mode, in: controller.ghostty, from: controller) }
                }
                .frame(width: min(460, max(180, width + offset)))
                .background(.regularMaterial)
                .overlay(alignment: .trailing) {
                    Divider().frame(width: 6).contentShape(Rectangle())
                        .onHover { if $0 { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() } }
                        .gesture(
                            DragGesture(coordinateSpace: .global).updating($offset) { value, state, _ in
                                state = value.translation.width
                            }.onEnded { width = min(460, max(180, width + $0.translation.width)) })
                }
            }
            content()
        }
        .onAppear {
            // The sidebar precedes the terminal in the AppKit key view loop.
            if let surface = controller?.focusedSurface { Ghostty.moveFocus(to: surface) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { event in
            guard let window = event.object as? NSWindow, window === controller?.window,
                let surface = controller?.focusedSurface else { return }
            Ghostty.moveFocus(to: surface)
        }
        .onReceive(NotificationCenter.default.publisher(for: SSHIntegration.quick)) { event in
            if let window = event.object as? NSWindow, window === controller?.window { quick = true }
        }
        .sheet(
            isPresented: $quick,
            onDismiss: {
                if let (profile, mode) = pending, let controller {
                    pending = nil
                    SSHIntegration.shared.open(profile, mode, in: controller.ghostty, from: controller)
                } else {
                    controller?.window?.makeFirstResponder(controller?.focusedSurface)
                }
            }, content: {
                SSHSidebar(quick: true) { profile, mode in
                    pending = (profile, mode)
                    quick = false
                }.frame(width: 510, height: 380)
            })
    }
}
