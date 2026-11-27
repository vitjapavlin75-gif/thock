import AppKit
import SwiftUI

// Thock: plays a satisfying keyboard sound every time you press a key, anywhere on the Mac.
// It only looks at which key was pressed to pick the sound. Nothing is saved or sent anywhere,
// and macOS hides password fields from it entirely.

private let tapCallback: CGEventTapCallBack = { _, type, event, refcon in
    if let refcon {
        let app = Unmanaged<AppDelegate>.fromOpaque(refcon).takeUnretainedValue()
        MainActor.assumeIsolated { app.handle(type, event) }
    }
    return Unmanaged.passUnretained(event)
}

private let modifierFlag: [Int: CGEventFlags] = [
    54: .maskCommand, 55: .maskCommand, 56: .maskShift, 60: .maskShift,
    58: .maskAlternate, 61: .maskAlternate, 59: .maskControl, 62: .maskControl, 63: .maskSecondaryFn,
]

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = ThockModel(player: Player())
    var player: Player { model.player }
    var statusItem: NSStatusItem!
    var settingsWindow: NSWindow?
    var tap: CFMachPort?
    var retryTimer: Timer?
    var held = Set<Int>()
    var stats: TypingStats { model.stats }
    let speedPanel = FloatingPanel(size: NSSize(width: 260, height: 44))
    let recordPanel = FloatingPanel(size: NSSize(width: 300, height: 90))
    var hideSpeed: DispatchWorkItem?

    func applicationDidFinishLaunching(_ note: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil); return
        }
        NSApp.setActivationPolicy(.accessory)
        model.onChange = { [weak self] in self?.updateIcon(); self?.updateSpeedPanel() }
        model.cleaner.onChange = { [weak self] in self?.updateIcon() }
        speedPanel.contentView = NSHostingView(rootView: SpeedPill(stats: stats))
        stats.onActivity = { [weak self] in self?.typingActivity() }
        stats.onRecord = { [weak self] wpm in self?.celebrate(wpm) }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        let listening = startListening()
        if !listening {
            NSLog("Thock: no Input Monitoring access yet, asking")
            CGRequestListenEventAccess()          // macOS asks once for Input Monitoring
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.startListening() else { return }
                    self.retryTimer?.invalidate(); self.retryTimer = nil
                    self.model.preview()
                }
            }
        }
        // Show Settings the first time, and whenever Thock can't hear the keyboard yet.
        if !UserDefaults.standard.bool(forKey: "settingsShown") || !listening {
            UserDefaults.standard.set(true, forKey: "settingsShown")
            showSettings()
        }
    }

    // Opening Thock again (Applications, Spotlight, Launchpad) brings up Settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    // MARK: keys

    @discardableResult
    func startListening() -> Bool {
        if tap != nil { return true }
        // Without Input Monitoring a tap can still be created, but macOS sends it no keys.
        guard CGPreflightListenEventAccess() else { return false }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
            .reduce(0) { $0 | (1 << $1.rawValue) }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: CGEventMask(mask), callback: tapCallback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = t
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        model.listening = true
        NSLog("Thock: listening to the keyboard (tap enabled: \(CGEvent.tapIsEnabled(tap: t)))")
        return true
    }

    func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if model.cleaner.active { return }        // quiet while the keyboard is locked for cleaning
        let enabled = model.enabled, releaseSounds = model.releaseSounds
        switch type {
        case .leftMouseDown, .rightMouseDown:
            if enabled, model.trackpadSounds { player.play(keyCode: mouseKeyCode, up: false) }
        case .leftMouseUp, .rightMouseUp:
            if enabled, model.trackpadSounds, releaseSounds { player.play(keyCode: mouseKeyCode, up: true) }
        case .keyDown:
            guard event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            stats.keyDown(countsAsLetter: [.normal, .space, .enter].contains(kind(for: code)))
            guard enabled else { return }
            held.insert(code)
            player.play(keyCode: code, up: false)
        case .keyUp:
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if held.remove(code) != nil, enabled, releaseSounds { player.play(keyCode: code, up: true) }
        case .flagsChanged:
            guard enabled else { return }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
            if code == 57 { player.play(keyCode: code, up: false); return }      // caps lock
            guard let flag = modifierFlag[code] else { return }
            if event.flags.contains(flag) {
                held.insert(code)
                player.play(keyCode: code, up: false)
            } else if held.remove(code) != nil, releaseSounds {
                player.play(keyCode: code, up: true)
            }
        default: break
        }
    }

    // MARK: typing speed and records

    func typingActivity() {
        guard model.showSpeed else { return }
        if speedPanel.alphaValue < 0.05 { speedPanel.placeBottomRight(); speedPanel.fade(to: 1) }
        hideSpeed?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.speedPanel.fade(to: 0, duration: 0.6) }
        hideSpeed = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    func updateSpeedPanel() {
        if !model.showSpeed { hideSpeed?.cancel(); speedPanel.fade(to: 0) }
    }

    func celebrate(_ wpm: Int) {
        guard model.celebrateRecords else { return }
        recordPanel.contentView = NSHostingView(rootView: RecordToast(wpm: wpm))
        recordPanel.placeBottomRight(margin: 66)
        recordPanel.fade(to: 1)
        NSSound(named: "Glass")?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.recordPanel.fade(to: 0, duration: 0.6) }
    }

    // MARK: settings window

    @objc func showSettings() {
        if settingsWindow == nil {
            let view = SettingsView(model: model,
                                    openPermission: { [weak self] in self?.openPermission() },
                                    restart: { [weak self] in self?.restart() },
                                    quit: { NSApp.terminate(nil) })
            let host = NSHostingView(rootView: view)
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Thock Settings"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentView = host
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    // MARK: menu bar

    func updateIcon() {
        guard let button = statusItem?.button else { return }
        button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Thock")
        button.appearsDisabled = !model.enabled
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        if tap == nil {
            let warn = NSMenuItem(title: "Thock can't hear your keys yet", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
            menu.addItem(item("Allow in Input Monitoring…", #selector(openPermission)))
            menu.addItem(item("Restart Thock", #selector(restart)))
            menu.addItem(.separator())
        }
        let on = item("Sounds On", #selector(toggleEnabled))
        on.state = model.enabled ? .on : .off
        menu.addItem(on)
        menu.addItem(.separator())
        for p in Pack.allCases {
            let i = item(p.title, #selector(choosePack(_:)))
            i.representedObject = p.rawValue
            i.state = p == model.pack ? .on : .off
            menu.addItem(i)
        }
        menu.addItem(.separator())
        let speed = NSMenuItem(title: "\(stats.tapsToday.formatted()) keys today · best \(stats.best) wpm", action: nil, keyEquivalent: "")
        speed.isEnabled = false
        menu.addItem(speed)
        let pill = item("Show Typing Speed on Screen", #selector(toggleSpeed))
        pill.state = model.showSpeed ? .on : .off
        menu.addItem(pill)
        let tp = item("Trackpad Click Sounds", #selector(toggleTrackpad))
        tp.state = model.trackpadSounds ? .on : .off
        menu.addItem(tp)
        menu.addItem(item("Clean My Keyboard (1 minute)", #selector(cleanKeyboard)))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", #selector(showSettings), key: ","))
        menu.addItem(item("Quit Thock", #selector(quit), key: "q"))
    }

    func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc func toggleEnabled() { model.enabled.toggle() }
    @objc func toggleSpeed() { model.showSpeed.toggle() }
    @objc func toggleTrackpad() { model.trackpadSounds.toggle() }
    @objc func cleanKeyboard() { model.cleaner.start() }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func choosePack(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let p = Pack(rawValue: raw) else { return }
        model.pack = p
    }

    @objc func openPermission() {
        CGRequestListenEventAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    @objc func restart() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }
}

// `Thock --render <folder>` writes a short typing demo of every sound as .wav files, then quits.
func renderDemos(to dir: String) {
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    for p in Pack.allCases {
        let bank = Bank(p)
        let steps = demoTyping()
        var out = [Float](repeating: 0, count: Int((steps.last!.time + 1.6) * Double(sampleRate)))
        for s in steps {
            guard let set = (s.up ? bank.up : bank.down)[kind(for: s.code)] else { continue }
            let snd = set[p.variant(for: s.code, count: set.count)]
            let off = Int(s.time * Double(sampleRate))
            for i in 0..<snd.count where off + i < out.count { out[off + i] += snd[i] * 0.6 }
        }
        var data = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let sr = UInt32(sampleRate)
        data.append(contentsOf: Array("RIFF".utf8)); u32(36 + UInt32(out.count * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8)); u32(16); u16(1); u16(1); u32(sr); u32(sr * 2); u16(2); u16(16)
        data.append(contentsOf: Array("data".utf8)); u32(UInt32(out.count * 2))
        for x in out { u16(UInt16(bitPattern: Int16(max(-1, min(1, x)) * 32767))) }
        let path = "\(dir)/\(p.rawValue).wav"
        FileManager.default.createFile(atPath: path, contents: data)
        let peak = out.reduce(0) { max($0, abs($1)) }
        print("\(path)  peak \(String(format: "%.2f", peak))  \(out.contains { $0.isNaN } ? "NaN!" : "ok")")
    }
}

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    renderDemos(to: args[i + 1])
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
