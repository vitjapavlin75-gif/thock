import AppKit
import SwiftUI

// "Clean my keyboard": swallows every key press for a minute so you can wipe the keys.
// Blocking keys (not just hearing them) needs the Accessibility permission.

private let blockCallback: CGEventTapCallBack = { _, type, event, refcon in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let refcon {
            let cleaner = Unmanaged<KeyboardCleaner>.fromOpaque(refcon).takeUnretainedValue()
            MainActor.assumeIsolated { cleaner.reenable() }
        }
        return Unmanaged.passUnretained(event)
    }
    return nil       // drop the key
}

@MainActor
final class KeyboardCleaner: ObservableObject {
    static let seconds = 60
    @Published var remaining = 0
    var active: Bool { tap != nil }
    var onChange: (() -> Void)?

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var windows: [NSWindow] = []

    static var allowed: Bool { AXIsProcessTrusted() }

    static func askForPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    func start() {
        guard tap == nil else { return }
        guard KeyboardCleaner.allowed else {
            let a = NSAlert()
            a.messageText = "Thock needs one more permission to lock the keyboard"
            a.informativeText = "To block key presses while you clean, turn on Thock in System Settings → Privacy & Security → Accessibility. Then press Clean my keyboard again."
            a.addButton(withTitle: "Open Accessibility")
            a.addButton(withTitle: "Cancel")
            NSApp.activate(ignoringOtherApps: true)
            if a.runModal() == .alertFirstButtonReturn { KeyboardCleaner.askForPermission() }
            return
        }
        // keyDown, keyUp, flagsChanged and 14 = system keys (brightness, volume, media).
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue) | (1 << 14)
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: CGEventMask(mask), callback: blockCallback,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)

        remaining = KeyboardCleaner.seconds
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.remaining -= 1
                if self.remaining <= 0 { self.stop() }
            }
        }
        showOverlay()
        onChange?()
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil; source = nil
        remaining = 0
        windows.forEach { $0.orderOut(nil) }
        windows = []
        onChange?()
    }

    func reenable() { if let tap { CGEvent.tapEnable(tap: tap, enable: true) } }

    // A dark screen on every display, with a countdown and a Done button (the mouse still works).
    private func showOverlay() {
        for screen in NSScreen.screens {
            let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = .clear
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: CleaningView(cleaner: self, main: screen == NSScreen.main))
            w.setFrame(screen.frame, display: true)
            w.orderFrontRegardless()
            windows.append(w)
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct CleaningView: View {
    @ObservedObject var cleaner: KeyboardCleaner
    let main: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.82).ignoresSafeArea()
            if main {
                VStack(spacing: 18) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 54, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                        .symbolEffect(.pulse)
                    Text("Keyboard locked for cleaning")
                        .font(.system(size: 30, weight: .bold))
                    Text("Wipe away. Key presses do nothing until the timer runs out.")
                        .font(.system(size: 15)).opacity(0.7)
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.15), lineWidth: 8)
                        Circle()
                            .trim(from: 0, to: CGFloat(cleaner.remaining) / CGFloat(KeyboardCleaner.seconds))
                            .stroke(Color.white, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 1), value: cleaner.remaining)
                        Text("\(cleaner.remaining)")
                            .font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    .frame(width: 130, height: 130)
                    .padding(.vertical, 8)
                    Button("I'm done") { cleaner.stop() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
                .foregroundStyle(.white)
            }
        }
    }
}
