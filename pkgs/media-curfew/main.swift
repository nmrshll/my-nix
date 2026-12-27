import AppKit

// The notice uses AppKit's standard alert layout, typography, colours and button.
// Dismissing it returns to other apps; enforcement runs independently of the UI.
final class BlockNotice: NSObject {
    private var alert: NSAlert?

    func show(message: String) {
        if let alert = alert {
            alert.informativeText = message
            alert.window.orderFrontRegardless()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Nighttime media limit"
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.showsSuppressionButton = false
        alert.showsHelp = false
        alert.icon = NSImage(systemSymbolName: "moon.fill", accessibilityDescription: "Nighttime limit")
        alert.addButton(withTitle: "Back to other apps")
        alert.buttons[0].target = self
        alert.buttons[0].action = #selector(dismiss)
        alert.window.level = .floating
        alert.window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        alert.window.center()
        self.alert = alert
        NSApp.activate(ignoringOtherApps: true)
        alert.window.makeKeyAndOrderFront(nil)
    }

    @objc func dismiss() {
        guard let alert = alert else { return }
        alert.window.orderOut(nil)
        self.alert = nil
        NSApp.hide(nil)
    }
}

final class CurfewAgent: NSObject, NSApplicationDelegate {
    private let stopper = PlayerStopper()
    private let notice = BlockNotice()
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var observers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Enforce scheduled media limits without App Nap delaying checks")
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) {
                [weak self] _ in self?.check()
            })
        }
        // Recalculate local wall time on every tick, including after sleep, DST,
        // manual clock changes and time-zone changes. No cached overnight delay.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSLog("Media Curfew: active, Preview/Quick Look 20:00–05:00; mpv/VLC 22:00–05:00; ChatGPT hidden 22:20–05:00; Zed/VS Code/Void hidden 22:30–05:00 local time")
        check()
    }

    private func check() {
        let now = Date()
        let groups = MediaGroup.allCases.filter { $0.curfew.isBlocked(at: now) }
        guard !groups.isEmpty else {
            stopper.reset()
            notice.dismiss()
            return
        }
        let processes = PlayerProcess.all().filter { groups.contains($0.group) }
        let stopped = stopper.stop(processes)
        let hideRequested = requestHiding(for: groups.filter(\.hideOnly))
        if stopped || hideRequested {
            notice.show(message: groups.map { $0.notice }.joined(separator: "\n"))
        }
    }

    private func requestHiding(for groups: [MediaGroup]) -> Bool {
        guard !groups.isEmpty else { return false }
        var requested = false
        for app in NSWorkspace.shared.runningApplications {
            guard let executable = app.executableURL?.path,
                  let group = MediaGroup.matching(executable: executable, bundleID: app.bundleIdentifier),
                  groups.contains(group),
                  !app.isHidden else { continue }
            // Hiding is asynchronous; macOS can return false even when the
            // window is successfully hidden on the next event-loop pass.
            _ = app.hide()
            requested = true
            NSLog("Media Curfew: requested hiding for %@ (pid %d), process continues", app.localizedName ?? executable, app.processIdentifier)
        }
        return requested
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = CurfewAgent()
app.delegate = delegate
app.run()
