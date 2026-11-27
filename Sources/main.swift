import AppKit
import ServiceManagement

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
    let player = Player()
    let defaults = UserDefaults.standard
    var statusItem: NSStatusItem!
    var tap: CFMachPort?
    var retryTimer: Timer?
    var held = Set<Int>()

    var pack: Pack {
        get { Pack(rawValue: defaults.string(forKey: "pack") ?? "") ?? .creamy }
        set { defaults.set(newValue.rawValue, forKey: "pack") }
    }
    var enabled: Bool {
        get { defaults.object(forKey: "enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "enabled"); updateIcon() }
    }
    var releaseSounds: Bool {
        get { defaults.object(forKey: "release") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "release") }
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil); return
        }
        NSApp.setActivationPolicy(.accessory)
        player.volume = defaults.object(forKey: "volume") as? Float ?? 0.6
        player.stereo = defaults.object(forKey: "stereo") as? Bool ?? true
        player.load(Bank(pack))

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        if !startListening() {
            NSLog("Thock: no Input Monitoring access yet, asking")
            CGRequestListenEventAccess()          // macOS asks once for Input Monitoring
            retryTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.startListening() else { return }
                    self.retryTimer?.invalidate(); self.retryTimer = nil
                    self.preview()
                }
            }
        }
    }

    // MARK: keys

    @discardableResult
    func startListening() -> Bool {
        if tap != nil { return true }
        // Without Input Monitoring a tap can still be created, but macOS sends it no keys.
        guard CGPreflightListenEventAccess() else { return false }
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                        eventsOfInterest: CGEventMask(mask), callback: tapCallback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        tap = t
        let src = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        NSLog("Thock: listening to the keyboard (tap enabled: \(CGEvent.tapIsEnabled(tap: t)))")
        return true
    }

    func handle(_ type: CGEventType, _ event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .keyDown:
            guard enabled, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
            let code = Int(event.getIntegerValueField(.keyboardEventKeycode))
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

    // MARK: menu

    func updateIcon() {
        guard let button = statusItem?.button else { return }
        button.image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "Thock")
        button.appearsDisabled = !enabled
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

        let on = item("Sounds On", #selector(toggleEnabled), key: "")
        on.state = enabled ? .on : .off
        menu.addItem(on)
        menu.addItem(.separator())

        let header = NSMenuItem(title: "Sound", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        for p in Pack.allCases {
            let i = item(p.title, #selector(choosePack(_:)))
            i.representedObject = p.rawValue
            i.state = p == pack ? .on : .off
            i.indentationLevel = 1
            menu.addItem(i)
        }
        menu.addItem(.separator())

        let volLabel = NSMenuItem(title: "Volume", action: nil, keyEquivalent: "")
        volLabel.isEnabled = false
        menu.addItem(volLabel)
        let slider = NSSlider(value: Double(player.volume), minValue: 0, maxValue: 1, target: self, action: #selector(volumeChanged(_:)))
        slider.frame = NSRect(x: 20, y: 2, width: 180, height: 22)
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 26))
        holder.addSubview(slider)
        let volItem = NSMenuItem()
        volItem.view = holder
        menu.addItem(volItem)
        menu.addItem(.separator())

        let release = item("Sound When Keys Come Back Up", #selector(toggleRelease))
        release.state = releaseSounds ? .on : .off
        menu.addItem(release)
        let stereo = item("Stereo (Left Keys Sound Left)", #selector(toggleStereo))
        stereo.state = player.stereo ? .on : .off
        menu.addItem(stereo)
        let login = item("Start at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(.separator())
        menu.addItem(item("Quit Thock", #selector(quit), key: "q"))
    }

    func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc func toggleEnabled() { enabled.toggle() }
    @objc func toggleRelease() { releaseSounds.toggle() }
    @objc func toggleStereo() { player.stereo.toggle(); defaults.set(player.stereo, forKey: "stereo") }
    @objc func quit() { NSApp.terminate(nil) }

    @objc func choosePack(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let p = Pack(rawValue: raw) else { return }
        pack = p
        player.load(Bank(p))
        preview()
    }

    @objc func volumeChanged(_ sender: NSSlider) {
        player.volume = Float(sender.doubleValue)
        defaults.set(player.volume, forKey: "volume")
        if NSApp.currentEvent?.type == .leftMouseUp { player.play(keyCode: 3, up: false) }
    }

    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Start at Login"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
    }

    @objc func openPermission() {
        CGRequestListenEventAccess()
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }

    @objc func restart() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    // A few typed words, so you can hear a sound before choosing it.
    func preview() {
        for step in demoTyping().prefix(20) {
            DispatchQueue.main.asyncAfter(deadline: .now() + step.time) { [weak self] in
                guard let self else { return }
                if step.up && !self.releaseSounds { return }
                self.player.play(keyCode: step.code, up: step.up)
            }
        }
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
            let snd = set[abs(s.code * 5 + 3) % set.count]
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
