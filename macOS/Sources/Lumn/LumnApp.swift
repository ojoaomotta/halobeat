import AppKit
import SwiftUI

@main
@MainActor
final class LumnAppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!

    static func main() {
        let app = NSApplication.shared
        let delegate = LumnAppDelegate()
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        LumnSettings.shared.applyDockPolicy()

        setupMenuBar()
        EdgeGlowWindowController.shared.start()
        MediaMonitor.shared.start()
        SystemAudioTapEngine.shared.start()

        // Open the Player Window on launch so the user immediately sees Lumn in action
        openPlayerWindow()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openPlayerWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        SystemAudioTapEngine.shared.stop()
        MediaMonitor.shared.stop()
        SleepAssertionManager.shared.update(shouldKeepAwake: false)
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = makeMenuBarIcon()
            button.action = #selector(togglePopover(_:))
            button.target = self
        }

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 318, height: 590)
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = NSHostingController(
            rootView: SettingsPopoverView(
                onOpenPlayer: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.openPlayerWindow()
                },
                onOpenLockScreen: { [weak self] in
                    self?.popover.performClose(nil)
                    LockScreenPlayerController.shared.present()
                },
                onQuit: {
                    NSApp.terminate(nil)
                }
            )
        )
        self.popover = pop
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func openPlayerWindow() {
        PlayerWindowController.shared.show(
            onOpenSettings: { [weak self] in
                guard let self = self, let button = self.statusItem.button else { return }
                if !self.popover.isShown {
                    self.popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
                }
            },
            onOpenLockScreen: {
                LockScreenPlayerController.shared.present()
            }
        )
    }

    /// Draws Lumn's signature 7-dot hexagonal cluster as a crisp macOS menu bar template icon.
    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.setFill()
            let cx = rect.midX
            let cy = rect.midY
            let dotR: CGFloat = 2.05
            let ringR: CGFloat = 5.4

            NSBezierPath(ovalIn: NSRect(x: cx - dotR, y: cy - dotR, width: dotR * 2, height: dotR * 2)).fill()
            for i in 0..<6 {
                let angle = CGFloat(i) * (.pi / 3.0) - .pi / 6.0
                let x = cx + cos(angle) * ringR
                let y = cy + sin(angle) * ringR
                NSBezierPath(ovalIn: NSRect(x: x - dotR, y: y - dotR, width: dotR * 2, height: dotR * 2)).fill()
            }
            return true
        }
        img.isTemplate = true
        return img
    }
}
