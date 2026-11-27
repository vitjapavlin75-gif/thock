import AppKit
import SwiftUI
import ServiceManagement

// Everything you can change, saved between launches. The menu bar menu and the
// Settings window both read and write this one model.
@MainActor
final class ThockModel: ObservableObject {
    let player: Player
    let stats = TypingStats()
    let cleaner = KeyboardCleaner()
    private let defaults = UserDefaults.standard
    var onChange: (() -> Void)?

    @Published var pack: Pack {
        didSet {
            defaults.set(pack.rawValue, forKey: "pack")
            player.load(Bank(pack))
            preview()
        }
    }
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled"); onChange?() } }
    @Published var volume: Double { didSet { player.volume = Float(volume); defaults.set(volume, forKey: "volume") } }
    @Published var releaseSounds: Bool { didSet { defaults.set(releaseSounds, forKey: "release") } }
    @Published var stereo: Bool { didSet { player.stereo = stereo; defaults.set(stereo, forKey: "stereo") } }
    @Published var trackpadSounds: Bool { didSet { defaults.set(trackpadSounds, forKey: "trackpad") } }
    @Published var showSpeed: Bool { didSet { defaults.set(showSpeed, forKey: "showSpeed"); onChange?() } }
    @Published var celebrateRecords: Bool { didSet { defaults.set(celebrateRecords, forKey: "records") } }
    @Published var startAtLogin = SMAppService.mainApp.status == .enabled
    @Published var listening = false

    init(player: Player) {
        self.player = player
        pack = Pack(rawValue: defaults.string(forKey: "pack") ?? "") ?? .creamy
        enabled = defaults.object(forKey: "enabled") as? Bool ?? true
        volume = defaults.object(forKey: "volume") as? Double ?? 0.6
        releaseSounds = defaults.object(forKey: "release") as? Bool ?? true
        stereo = defaults.object(forKey: "stereo") as? Bool ?? true
        trackpadSounds = defaults.object(forKey: "trackpad") as? Bool ?? true
        showSpeed = defaults.object(forKey: "showSpeed") as? Bool ?? true
        celebrateRecords = defaults.object(forKey: "records") as? Bool ?? true
        player.volume = Float(volume)
        player.stereo = stereo
        player.load(Bank(pack))
    }

    func setStartAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            let a = NSAlert()
            a.messageText = "Couldn't change Start at Login"
            a.informativeText = error.localizedDescription
            a.runModal()
        }
        startAtLogin = SMAppService.mainApp.status == .enabled
    }

    // A few typed words, so you can hear a sound before choosing it.
    func preview() {
        for step in demoTyping().prefix(20) {
            DispatchQueue.main.asyncAfter(deadline: .now() + step.time) { [weak self] in
                guard let self, !step.up || self.releaseSounds else { return }
                self.player.play(keyCode: step.code, up: step.up)
            }
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: ThockModel
    var openPermission: () -> Void
    var restart: () -> Void
    var quit: () -> Void
    @State private var tryText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            if !model.listening { permissionBanner }

            HStack(alignment: .top, spacing: 28) {
                // Left: how it sounds
                VStack(alignment: .leading, spacing: 20) {
                    section("Sound") {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(Pack.allCases, id: \.self) { packCard($0) }
                        }
                    }
                    section("Volume") {
                        HStack(spacing: 10) {
                            Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                            Slider(value: $model.volume, in: 0...1) { editing in
                                if !editing { model.player.play(keyCode: 3, up: false) }
                            }
                            Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
                        }
                    }
                    TextField("Type here to try it…", text: $tryText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                }
                .frame(width: 330)

                // Right: options, typing speed, cleaning
                VStack(alignment: .leading, spacing: 20) {
                    section("Options") {
                        VStack(spacing: 9) {
                            switchRow("Trackpad clicks make a sound", $model.trackpadSounds)
                            switchRow("Sound when keys come back up", $model.releaseSounds)
                            switchRow("Stereo: left keys sound left", $model.stereo)
                            switchRow("Start Thock when I log in",
                                      Binding(get: { model.startAtLogin }, set: { model.setStartAtLogin($0) }))
                        }
                    }
                    TypingCard(model: model, stats: model.stats)
                    CleanCard(cleaner: model.cleaner)
                }
                .frame(width: 300)
            }

            HStack {
                Text("Open Thock again any time to get back here.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit Thock", action: quit)
            }
        }
        .padding(24)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "keyboard")
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(model.enabled ? Color.accentColor : .secondary)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
            VStack(alignment: .leading, spacing: 2) {
                Text("Thock").font(.title2.weight(.semibold))
                Text(status).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("Sounds on", isOn: $model.enabled)
                .toggleStyle(.switch).labelsHidden().controlSize(.large)
        }
    }

    private var status: String {
        if !model.listening { return "Waiting for permission" }
        return model.enabled ? "A sound on every key" : "Muted"
    }

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Thock can't hear your keys yet", systemImage: "exclamationmark.triangle.fill")
                .font(.headline).foregroundStyle(.orange)
            Text("Turn on Thock in System Settings → Privacy & Security → Input Monitoring.")
                .font(.callout).fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open Input Monitoring", action: openPermission).buttonStyle(.borderedProminent)
                Button("Restart Thock", action: restart)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.orange.opacity(0.12)))
    }

    private func packCard(_ p: Pack) -> some View {
        let selected = model.pack == p
        return Button {
            if selected { model.preview() } else { model.pack = p }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: p.symbol)
                    .font(.system(size: 16))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.name).font(.body.weight(.semibold))
                    Text(p.blurb).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor) }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10)
                .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selected ? Color.accentColor : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .help(selected ? "Play the preview again" : "Use this sound")
    }
}

private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 10) {
        Text(title).font(.headline)
        content()
    }
}

private func switchRow(_ title: String, _ value: Binding<Bool>) -> some View {
    HStack {
        Text(title)
        Spacer()
        Toggle(title, isOn: value).toggleStyle(.switch).labelsHidden().controlSize(.small)
    }
}

private struct TypingCard: View {
    @ObservedObject var model: ThockModel
    @ObservedObject var stats: TypingStats

    var body: some View {
        section("Typing") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    number(stats.tapsToday.formatted(), "keys today")
                    number(stats.wpm > 0 ? "\(stats.wpm)" : "–", "wpm now")
                    number(stats.best > 0 ? "\(stats.best)" : "–", "best wpm")
                }
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
                switchRow("Show speed on screen while I type", $model.showSpeed)
                switchRow("Pop up when I set a new record", $model.celebrateRecords)
            }
        }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct CleanCard: View {
    @ObservedObject var cleaner: KeyboardCleaner

    var body: some View {
        section("Clean my keyboard") {
            HStack(spacing: 12) {
                Text("Locks every key for a minute so you can wipe it.")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    cleaner.start()
                } label: {
                    Label("Start", systemImage: "sparkles")
                }
                .controlSize(.large)
            }
        }
    }
}
