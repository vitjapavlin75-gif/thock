import AppKit
import SwiftUI

// Counts key presses today and measures typing speed. Only *when* keys are pressed is used,
// never which keys, so nothing you type is kept.
@MainActor
final class TypingStats: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var tapsToday: Int
    @Published var wpm = 0
    @Published var best: Int
    var onRecord: ((Int) -> Void)?
    var onActivity: (() -> Void)?
    var onIdle: (() -> Void)?

    private var times: [Double] = []
    private var day: String
    private var pendingRecord = false
    private var unsaved = 0
    private var idleTimer: Timer?

    init() {
        day = TypingStats.today()
        tapsToday = defaults.string(forKey: "statsDay") == day ? defaults.integer(forKey: "tapsToday") : 0
        best = defaults.integer(forKey: "bestWPM")
        idleTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkIdle() }
        }
    }

    static func today() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    func keyDown(countsAsLetter: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        if TypingStats.today() != day { day = TypingStats.today(); tapsToday = 0 }
        tapsToday += 1
        unsaved += 1
        if unsaved >= 25 { save() }
        onActivity?()
        guard countsAsLetter else { return }

        if let last = times.last, now - last > 2.5 { times.removeAll() }   // a pause starts a new burst
        times.append(now)
        times.removeAll { now - $0 > 20 }                                   // speed over the last 20 seconds
        guard times.count >= 3, let first = times.first else { return }
        let span = max(now - first, 4)
        wpm = Int((Double(times.count) / 5) / (span / 60))                  // 5 letters = 1 word
        // Only a real stretch of typing counts as a record, not a quick burst.
        if span >= 10, times.count >= 30, wpm > best {
            best = wpm
            pendingRecord = true
        }
    }

    private func checkIdle() {
        guard let last = times.last, ProcessInfo.processInfo.systemUptime - last > 2.5 else { return }
        times.removeAll()
        wpm = 0
        save()
        onIdle?()
        // Celebrate once you stop, so the pop-up doesn't interrupt you mid-sentence.
        if pendingRecord { pendingRecord = false; onRecord?(best) }
    }

    func save() {
        defaults.set(day, forKey: "statsDay")
        defaults.set(tapsToday, forKey: "tapsToday")
        defaults.set(best, forKey: "bestWPM")
        unsaved = 0
    }

    func resetBest() { best = 0; save() }
}

// MARK: - small floating windows

// A panel that floats above everything, never takes focus and lets clicks through.
final class FloatingPanel: NSPanel {
    init(size: NSSize) {
        super.init(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .statusBar
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        alphaValue = 0
    }
    override var canBecomeKey: Bool { false }

    // Bottom-right corner of the screen you're on, just above the Dock.
    func placeBottomRight(margin: CGFloat = 18) {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let vis = screen?.visibleFrame else { return }
        setFrameOrigin(NSPoint(x: vis.maxX - frame.width - margin, y: vis.minY + margin))
    }

    func fade(to alpha: CGFloat, duration: TimeInterval = 0.25) {
        if alpha > 0 { orderFrontRegardless() }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = duration
            animator().alphaValue = alpha
        })
    }
}

struct SpeedPill: View {
    @ObservedObject var stats: TypingStats
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard").font(.system(size: 13, weight: .semibold))
            Text(stats.wpm > 0 ? "\(stats.wpm)" : "–")
                .font(.system(size: 17, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            Text("wpm").font(.system(size: 11, weight: .medium)).opacity(0.7)
            Divider().frame(height: 14).overlay(Color.white.opacity(0.3))
            Text("\(stats.tapsToday.formatted()) today").font(.system(size: 11, weight: .medium)).opacity(0.75)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(Capsule().fill(Color.black.opacity(0.72)))
        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 1))
        .animation(.snappy, value: stats.wpm)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

struct RecordToast: View {
    let wpm: Int
    var body: some View {
        HStack(spacing: 12) {
            Text("🏆").font(.system(size: 30))
            VStack(alignment: .leading, spacing: 2) {
                Text("New typing record!").font(.system(size: 14, weight: .bold))
                Text("\(wpm) words per minute").font(.system(size: 12, weight: .medium)).opacity(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 16).fill(
            LinearGradient(colors: [Color(red: 0.98, green: 0.55, blue: 0.2), Color(red: 0.9, green: 0.25, blue: 0.45)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}
