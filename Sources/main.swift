// DockPin — keeps the macOS Dock on one chosen display.
//
// macOS moves the Dock to whichever display you push the cursor against the
// Dock edge of. DockPin watches mouse movement and, on every display except
// the chosen one, holds the cursor a couple of pixels back from that edge, so
// the Dock never gets the "push" that makes it jump.

import AppKit
import ApplicationServices
import ServiceManagement

// MARK: - Display model

struct DisplayInfo {
    let id: CGDirectDisplayID
    let uuid: String      // stable across reboots and re-plugging, unlike the display ID
    let name: String
    let bounds: CGRect    // global coordinates: origin top-left of main display, y grows downward
}

enum DockEdge { case bottom, left, right }

func displayUUID(_ id: CGDirectDisplayID) -> String {
    guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
        return "display-\(id)"
    }
    return CFUUIDCreateString(nil, uuid) as String
}

// MARK: - Event tap (kept separate from the UI so the C callback has a plain class to call)

final class DockClamp {
    var displays: [DisplayInfo] = []
    var lockedID: CGDirectDisplayID?
    var edge: DockEdge = .bottom
    var enabled = true

    /// Pixels the cursor is held back from the Dock edge on the other displays.
    let margin: CGFloat = 2

    private(set) var tap: CFMachPort?
    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        if tap != nil { return true }

        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

        guard let newTap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon = refcon else { return Unmanaged.passUnretained(event) }
                let clamp = Unmanaged<DockClamp>.fromOpaque(refcon).takeUnretainedValue()
                return clamp.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }

        tap = newTap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        return true
    }

    func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // macOS switches a tap off if it is ever slow; switch it straight back on.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }

        // Do nothing if paused or the chosen display isn't plugged in.
        guard enabled, let locked = lockedID else { return Unmanaged.passUnretained(event) }

        let p = event.location
        guard let display = displays.first(where: { $0.bounds.contains(p) }),
              display.id != locked else {
            return Unmanaged.passUnretained(event)
        }

        let b = display.bounds
        var q = p
        var deltaField: CGEventField = .mouseEventDeltaY

        switch edge {
        case .bottom:
            let limit = b.maxY - 1 - margin
            guard p.y > limit, isOuterEdge(CGPoint(x: p.x, y: b.maxY + 1)) else {
                return Unmanaged.passUnretained(event)
            }
            q.y = limit
        case .left:
            let limit = b.minX + margin
            guard p.x < limit, isOuterEdge(CGPoint(x: b.minX - 1, y: p.y)) else {
                return Unmanaged.passUnretained(event)
            }
            q.x = limit
            deltaField = .mouseEventDeltaX
        case .right:
            let limit = b.maxX - 1 - margin
            guard p.x > limit, isOuterEdge(CGPoint(x: b.maxX + 1, y: p.y)) else {
                return Unmanaged.passUnretained(event)
            }
            q.x = limit
            deltaField = .mouseEventDeltaX
        }

        event.location = q
        event.setIntegerValueField(deltaField, value: 0)
        event.setDoubleValueField(deltaField, value: 0)
        CGWarpMouseCursorPosition(q)
        CGAssociateMouseAndMouseCursorPosition(1)   // avoid the brief freeze after a warp
        return Unmanaged.passUnretained(event)
    }

    /// True when the point just past an edge isn't on any display, i.e. the edge
    /// is a real screen edge and not the border to a neighbouring monitor.
    private func isOuterEdge(_ beyond: CGPoint) -> Bool {
        !displays.contains { $0.bounds.contains(beyond) }
    }
}

// MARK: - Menu bar app

final class AppController: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let clamp = DockClamp()
    private var statusItem: NSStatusItem?
    private let defaults = UserDefaults.standard

    private var chosenUUID: String? {
        get { defaults.string(forKey: "chosenDisplayUUID") }
        set { defaults.set(newValue, forKey: "chosenDisplayUUID") }
    }

    private var isEnabled: Bool {
        get { defaults.object(forKey: "enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "enabled") }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item

        clamp.enabled = isEnabled
        refreshDisplays()
        refreshDockEdge()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        Timer.scheduledTimer(timeInterval: 5, target: self,
                             selector: #selector(refreshDockEdge), userInfo: nil, repeats: true)

        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) && clamp.start() {
            // running
        } else {
            Timer.scheduledTimer(timeInterval: 2, target: self,
                                 selector: #selector(checkPermission(_:)), userInfo: nil, repeats: true)
        }
        updateIcon()
    }

    // MARK: State

    @objc private func checkPermission(_ timer: Timer) {
        if AXIsProcessTrusted() && clamp.start() {
            timer.invalidate()
        }
        updateIcon()
    }

    @objc private func screensChanged() {
        refreshDisplays()
    }

    private func refreshDisplays() {
        clamp.displays = NSScreen.screens.compactMap { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
                return nil
            }
            let id = CGDirectDisplayID(number.uint32Value)
            return DisplayInfo(id: id, uuid: displayUUID(id), name: screen.localizedName,
                               bounds: CGDisplayBounds(id))
        }
        if chosenUUID == nil {
            chosenUUID = displayUUID(CGMainDisplayID())
        }
        clamp.lockedID = clamp.displays.first(where: { $0.uuid == chosenUUID })?.id
        updateIcon()
    }

    @objc private func refreshDockEdge() {
        let domain = "com.apple.dock" as CFString
        CFPreferencesAppSynchronize(domain)
        let orientation = CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String
        switch orientation {
        case "left":  clamp.edge = .left
        case "right": clamp.edge = .right
        default:      clamp.edge = .bottom
        }
    }

    private func updateIcon() {
        guard let button = statusItem?.button else { return }
        let image = NSImage(systemSymbolName: "dock.rectangle", accessibilityDescription: "DockPin")
            ?? NSImage(systemSymbolName: "rectangle.bottomthird.inset.filled", accessibilityDescription: "DockPin")
        if let image = image {
            image.isTemplate = true
            button.image = image
        } else {
            button.title = "Dock"
        }
        button.appearsDisabled = !(clamp.isRunning && clamp.enabled && clamp.lockedID != nil)
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        refreshDisplays()

        let status: String
        if !clamp.isRunning {
            status = "Needs Accessibility permission"
        } else if !clamp.enabled {
            status = "Paused"
        } else if let id = clamp.lockedID, let d = clamp.displays.first(where: { $0.id == id }) {
            status = "Dock locked to \(d.name)"
        } else {
            status = "Chosen display isn't connected"
        }
        menu.addItem(NSMenuItem(title: status, action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        menu.addItem(NSMenuItem(title: "Keep the Dock on:", action: nil, keyEquivalent: ""))
        for d in clamp.displays {
            var title = d.name
            if d.id == CGMainDisplayID() { title += " (main)" }
            let item = NSMenuItem(title: title, action: #selector(chooseDisplay(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = d.uuid
            item.state = d.uuid == chosenUUID ? .on : .off
            item.indentationLevel = 1
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let toggle = NSMenuItem(title: "Enabled", action: #selector(toggleEnabled), keyEquivalent: "")
        toggle.target = self
        toggle.state = clamp.enabled ? .on : .off
        menu.addItem(toggle)

        let login = NSMenuItem(title: "Launch at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        if !clamp.isRunning {
            let ax = NSMenuItem(title: "Open Accessibility Settings…",
                                action: #selector(openAccessibilitySettings), keyEquivalent: "")
            ax.target = self
            menu.addItem(ax)
        }

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit DockPin", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
    }

    @objc private func chooseDisplay(_ sender: NSMenuItem) {
        guard let uuid = sender.representedObject as? String else { return }
        chosenUUID = uuid
        refreshDisplays()
    }

    @objc private func toggleEnabled() {
        isEnabled.toggle()
        clamp.enabled = isEnabled
        updateIcon()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nMake sure DockPin is in your Applications folder."
            alert.runModal()
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: - Entry point

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
app.run()
