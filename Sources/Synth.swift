import Foundation

// Every sound is synthesized here, so there are no sample files.
// A key press is a short noise burst (the switch hitting bottom) fed through a few
// resonant filters (the plastic case and keycap ringing), plus an optional bright
// "click" and an optional pitched tone (for the bubble and bell sounds).

let sampleRate: Float = 48_000

struct Rng {
    var s: UInt64
    mutating func next() -> Float {              // -1 ... 1
        s = s &* 6364136223846793005 &+ 1442695040888963407
        return Float(s >> 40) / Float(1 << 24) * 2 - 1
    }
}

struct Biquad {
    var b0: Float, b1: Float, b2: Float, a1: Float, a2: Float
    var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    static func bandpass(_ f: Float, _ q: Float) -> Biquad {
        let w = 2 * Float.pi * f / sampleRate, alpha = sinf(w) / (2 * q), a0 = 1 + alpha
        return Biquad(b0: alpha / a0, b1: 0, b2: -alpha / a0, a1: -2 * cosf(w) / a0, a2: (1 - alpha) / a0)
    }
    static func highpass(_ f: Float, _ q: Float) -> Biquad {
        let w = 2 * Float.pi * f / sampleRate, c = cosf(w), alpha = sinf(w) / (2 * q), a0 = 1 + alpha
        return Biquad(b0: (1 + c) / 2 / a0, b1: -(1 + c) / a0, b2: (1 + c) / 2 / a0, a1: -2 * c / a0, a2: (1 - alpha) / a0)
    }
    mutating func run(_ x: Float) -> Float {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

struct Tone {
    var from: Float
    var to: Float
    var sweep: Float
    var gain: Float
    var end: Float? = nil                 // after the sweep, glide on to this pitch (a meow comes back down)
    var attack: Float = 0.0008            // seconds to fade in
    var partials: [(ratio: Float, gain: Float)] = [(1, 1)]
    var vibrato: Float = 0                // depth as a fraction of the pitch, at 6 Hz
}

struct Hit {
    var modes: [(freq: Float, q: Float, gain: Float)] = []
    var click: Float = 0          // bright transient level
    var clickHz: Float = 4000
    var exciteMs: Float = 1
    var tone: Tone? = nil
    var decay: Float = 0.03       // seconds
    var length: Float = 0.1       // seconds
    var gain: Float = 1

    func scaled(freq f: Float = 1, decay d: Float = 1, gain g: Float = 1, click c: Float? = nil) -> Hit {
        var h = self
        h.modes = modes.map { (freq: $0.freq * f, q: $0.q, gain: $0.gain) }
        if var t = tone { t.from *= f; t.to *= f; t.end = t.end.map { $0 * f }; h.tone = t }
        h.decay *= d
        h.length = max(length, length * d)
        h.gain *= g
        if let c { h.click = c }
        return h
    }
}

struct Layer { var hit: Hit; var delay: Float = 0; var gain: Float = 1 }

enum Kind: CaseIterable { case normal, modifier, backspace, enter, space, mouse }

// Trackpad and mouse clicks use this made-up key code.
let mouseKeyCode = -1

func kind(for keyCode: Int) -> Kind {
    switch keyCode {
    case mouseKeyCode: return .mouse
    case 49: return .space
    case 36, 76: return .enter
    case 51, 117, 48: return .backspace            // delete, forward delete, tab
    case 54, 55, 56, 57, 58, 59, 60, 61, 62, 63: return .modifier
    default: return .normal
    }
}

enum Pack: String, CaseIterable {
    case creamy, clacky, clicky, typewriter, bubble, piano, paws

    var name: String { rawValue.capitalized }
    var title: String { "\(name): \(blurb)" }

    var blurb: String {
        switch self {
        case .creamy: return "deep, soft thock"
        case .clacky: return "bright plastic clack"
        case .clicky: return "crisp click"
        case .typewriter: return "with a bell on Return"
        case .bubble: return "soft pops"
        case .piano: return "every key plays a note"
        case .paws: return "tiny paw taps, a meow on Return"
        }
    }

    var symbol: String {
        switch self {
        case .creamy: return "cloud.fill"
        case .clacky: return "square.grid.3x2.fill"
        case .clicky: return "cursorarrow.click.2"
        case .typewriter: return "bell.fill"
        case .bubble: return "bubbles.and.sparkles.fill"
        case .piano: return "pianokeys"
        case .paws: return "pawprint.fill"
        }
    }

    // Bigger keys sound lower, ring longer and hit a bit harder.
    private func size(_ k: Kind) -> (freq: Float, decay: Float, gain: Float) {
        switch k {
        case .normal: return (1, 1, 1)
        case .modifier: return (0.93, 1.1, 1.0)
        case .backspace: return (0.86, 1.2, 1.04)
        case .enter: return (0.82, 1.25, 1.07)
        case .space: return (0.72, 1.5, 1.1)
        case .mouse: return (1, 1, 1)
        }
    }

    // How many versions of each sound to make. Piano needs one per note.
    var variants: Int { self == .piano ? 15 : 8 }     // 15 piano notes = three octaves

    // The pitch of each version: a little detuned, or for Piano, a note of the G major pentatonic
    // scale (any keys you mash together still sound nice).
    func detune(_ v: Int) -> Float {
        if self == .piano {
            let steps = [0, 2, 4, 7, 9]
            return powf(2, Float(v / 5 * 12 + steps[v % 5]) / 12)
        }
        return 1 + (Float(v) - 3.5) * 0.011
    }

    // Which version a key plays. Piano goes low to high from left to right, a bit higher on upper rows.
    func variant(for keyCode: Int, count: Int) -> Int {
        guard self == .piano else { return abs(keyCode * 5 + 3) % count }
        guard kind(for: keyCode) == .normal, let x = keyPosition[keyCode] else { return 0 }
        let row = keyRow[keyCode] ?? 2
        return max(0, min(count - 1, Int((x + 1) / 2 * 11) + (3 - row)))
    }

    func layers(_ k: Kind, up: Bool) -> [Layer] {
        let s = size(k)
        if k == .mouse {
            // A soft, short tick for trackpad clicks; Paws gets a tiny pat instead.
            if self == .paws { return Pack.paws.layers(.normal, up: up).map { var l = $0; l.gain *= 0.6; return l } }
            let tick = Hit(modes: [(1700, 7, 1), (3400, 6, 0.45), (650, 3, 0.3)],
                           click: 0.25, clickHz: 4500, exciteMs: 0.5, decay: 0.009, length: 0.045, gain: 0.55)
            return [Layer(hit: up ? tick.scaled(freq: 1.2, gain: 0.45) : tick)]
        }
        switch self {
        case .piano:
            if up { return [] }
            func note(_ f: Float, gain: Float = 1, decay: Float = 0.55) -> Hit {
                Hit(modes: [(f * 1.0, 1.2, 0.05)], click: 0.03, clickHz: 3000, exciteMs: 1,
                    tone: Tone(from: f, to: f, sweep: 0, gain: 1, attack: 0.003,
                               partials: [(1, 1), (2.003, 0.45), (3.01, 0.22), (4.02, 0.12), (5.03, 0.05)]),
                    decay: decay, length: decay * 2.6, gain: 0.45 * gain)
            }
            let g3: Float = 196
            switch k {
            case .space: return [Layer(hit: note(g3 / 2, gain: 1.1, decay: 0.8))]
            case .enter:      // a chord
                return [Layer(hit: note(g3, decay: 0.9)), Layer(hit: note(g3 * 1.26, decay: 0.9), delay: 0.012, gain: 0.8),
                        Layer(hit: note(g3 * 1.498, decay: 0.9), delay: 0.024, gain: 0.8)]
            case .backspace: return [Layer(hit: note(g3 * 0.75, gain: 0.8, decay: 0.4))]
            case .modifier: return [Layer(hit: note(g3 * 4, gain: 0.35, decay: 0.25))]
            default: return [Layer(hit: note(g3))]
            }

        case .paws:
            let pat = Hit(modes: [(260, 1.5, 1), (720, 2, 0.3)], click: 0.05, clickHz: 2500, exciteMs: 4,
                          decay: 0.02, length: 0.08, gain: 0.6)
            if up { return [Layer(hit: pat.scaled(freq: 1.4, decay: 0.6, gain: 0.2))] }
            if k == .enter {
                let meow = Hit(tone: Tone(from: 470, to: 760, sweep: 0.17, gain: 1, end: 400, attack: 0.07,
                                          partials: [(1, 1), (2, 0.55), (3, 0.32), (4, 0.18), (5, 0.08)], vibrato: 0.015),
                               decay: 0.32, length: 0.75, gain: 0.55)
                return [Layer(hit: pat), Layer(hit: meow, delay: 0.04)]
            }
            return [Layer(hit: pat.scaled(freq: s.freq, decay: s.decay, gain: s.gain))]

        case .creamy:
            let base = Hit(modes: [(210, 3.5, 1), (480, 5, 0.55), (1250, 4, 0.22), (3100, 2, 0.08)],
                           click: 0.12, clickHz: 3500, exciteMs: 1.2, decay: 0.028, length: 0.13)
            let hit = base.scaled(freq: s.freq, decay: s.decay, gain: s.gain)
            if up { return [Layer(hit: hit.scaled(freq: 1.3, decay: 0.6, gain: 0.32, click: 0.06))] }
            var l = [Layer(hit: hit)]
            if k == .space { l.append(Layer(hit: hit.scaled(freq: 0.88), delay: 0.004, gain: 0.3)) }
            return l

        case .clacky:
            let base = Hit(modes: [(340, 3, 0.7), (1050, 7, 1), (2400, 6, 0.55), (4200, 4, 0.25)],
                           click: 0.35, clickHz: 4000, exciteMs: 0.8, decay: 0.022, length: 0.11)
            let hit = base.scaled(freq: s.freq, decay: s.decay, gain: s.gain)
            if up { return [Layer(hit: hit.scaled(freq: 1.15, decay: 0.7, gain: 0.45))] }
            var l = [Layer(hit: hit)]
            if k == .space { l.append(Layer(hit: hit.scaled(freq: 1.4, decay: 0.5), delay: 0.009, gain: 0.25)) }  // stabilizer rattle
            return l

        case .clicky:
            let click = Hit(modes: [(2900, 6, 1), (5200, 5, 0.6), (1500, 4, 0.35)],
                            click: 0.8, clickHz: 5000, exciteMs: 0.5, decay: 0.010, length: 0.05, gain: 0.85)
            let bottom = Pack.clacky.layers(k, up: up)[0].hit
            if up { return [Layer(hit: click.scaled(freq: 0.92), gain: 0.5), Layer(hit: bottom, delay: 0.006, gain: 0.6)] }
            return [Layer(hit: click.scaled(freq: 0.96 + 0.04 * s.freq)), Layer(hit: bottom, delay: 0.011, gain: 0.55)]

        case .typewriter:
            let thud = Hit(modes: [(140, 2.5, 1), (620, 8, 0.45)],
                           click: 0.1, clickHz: 2000, exciteMs: 2, decay: 0.03, length: 0.12, gain: 0.8)
            let strike = Hit(modes: [(1850, 60, 0.8), (2950, 70, 0.6), (4400, 50, 0.4)],
                             click: 0.6, clickHz: 3000, exciteMs: 0.6, decay: 0.06, length: 0.22)
            if up {
                return [Layer(hit: Hit(modes: [(3200, 20, 1)], click: 0.4, exciteMs: 0.4, decay: 0.01, length: 0.04, gain: 0.18))]
            }
            switch k {
            case .space:
                return [Layer(hit: thud.scaled(freq: 0.8, decay: 1.4, gain: 1.25)),
                        Layer(hit: strike.scaled(freq: 1.2, decay: 0.4), delay: 0.03, gain: 0.25)]
            case .enter:
                let bell = Hit(tone: Tone(from: 2637, to: 2637, sweep: 0, gain: 1), decay: 0.45, length: 1.4, gain: 0.5)
                let overtone = Hit(tone: Tone(from: 5274, to: 5274, sweep: 0, gain: 1), decay: 0.25, length: 0.9, gain: 0.15)
                return [Layer(hit: strike), Layer(hit: thud, delay: 0.002),
                        Layer(hit: bell, delay: 0.06), Layer(hit: overtone, delay: 0.06)]
            default:
                return [Layer(hit: strike.scaled(freq: s.freq, gain: s.gain)), Layer(hit: thud.scaled(freq: s.freq), delay: 0.002)]
            }

        case .bubble:
            let pop = Hit(modes: [(900, 3, 0.12)], click: 0.04, exciteMs: 0.5,
                          tone: Tone(from: 420, to: 980, sweep: 0.022, gain: 1), decay: 0.03, length: 0.09, gain: 0.9)
            if up {
                return [Layer(hit: Hit(tone: Tone(from: 720, to: 1300, sweep: 0.012, gain: 1), decay: 0.012, length: 0.04, gain: 0.22)
                    .scaled(freq: s.freq))]
            }
            return [Layer(hit: pop.scaled(freq: k == .space ? 0.62 : s.freq, decay: s.decay, gain: s.gain))]
        }
    }
}

enum Synth {
    static func render(_ h: Hit, detune: Float, rng: inout Rng) -> [Float] {
        let n = max(1, Int(h.length * sampleRate))
        var noise = [Float](repeating: 0, count: n)
        let en = max(1, Int(h.exciteMs / 1000 * sampleRate))
        for i in 0..<min(en, n) { noise[i] = rng.next() * expf(-Float(i) / Float(en) * 4) }
        var excite = noise
        excite[0] += 1

        var out = [Float](repeating: 0, count: n)
        func add(_ s: [Float], _ g: Float) {
            let peak = s.reduce(0) { max($0, abs($1)) }
            guard peak > 1e-9 else { return }
            let k = g / peak
            for i in 0..<n { out[i] += s[i] * k }
        }
        for m in h.modes {
            var bq = Biquad.bandpass(min(m.freq * detune, sampleRate * 0.45), m.q)
            add(excite.map { bq.run($0) }, m.gain)
        }
        if h.click > 0 {
            var hp = Biquad.highpass(h.clickHz, 0.7)
            add(noise.map { hp.run($0) }, h.click)
        }
        if let t = h.tone {
            var phase: Float = 0
            var s = [Float](repeating: 0, count: n)
            let rest = max(h.length - t.sweep, 0.001)
            for i in 0..<n {
                let time = Float(i) / sampleRate
                var f: Float
                if t.sweep > 0 && time < t.sweep {
                    f = t.from * powf(t.to / t.from, time / t.sweep)
                } else if let end = t.end {
                    f = t.to * powf(end / t.to, min((time - t.sweep) / rest, 1))
                } else {
                    f = t.to
                }
                f *= detune * (1 + t.vibrato * sinf(2 * Float.pi * 6 * time))
                phase += 2 * Float.pi * f / sampleRate
                var v: Float = 0
                for p in t.partials where f * p.ratio < sampleRate * 0.45 { v += sinf(phase * p.ratio) * p.gain }
                s[i] = v * min(1, time / t.attack)
            }
            add(s, t.gain)
        }
        let fade = Int(0.004 * sampleRate)
        for i in 0..<n {
            var e = expf(-Float(i) / sampleRate / h.decay)
            if i > n - fade { e *= Float(n - i) / Float(fade) }
            out[i] *= e
        }
        let peak = out.reduce(0) { max($0, abs($1)) }
        if peak > 1e-9 { let k = h.gain / peak; for i in 0..<n { out[i] *= k } }
        return out
    }

    static func render(_ layers: [Layer], detune: Float, seed: UInt64) -> [Float] {
        var rng = Rng(s: seed)
        let n = layers.map { Int(($0.delay + $0.hit.length) * sampleRate) }.max() ?? 1
        var out = [Float](repeating: 0, count: max(1, n))
        for l in layers {
            let s = render(l.hit, detune: detune, rng: &rng)
            let off = Int(l.delay * sampleRate)
            for i in 0..<s.count where off + i < out.count { out[off + i] += s[i] * l.gain }
        }
        let peak = out.reduce(0) { max($0, abs($1)) }
        if peak > 0.98 { let k = 0.98 / peak; for i in 0..<out.count { out[i] *= k } }
        return out
    }
}

// Eight slightly different versions of every sound, so fast typing never sounds like a machine gun.
struct Bank {
    let pack: Pack
    var down: [Kind: [[Float]]] = [:]
    var up: [Kind: [[Float]]] = [:]

    init(_ pack: Pack) {
        self.pack = pack
        for k in Kind.allCases {
            for isUp in [false, true] {
                let layers = pack.layers(k, up: isUp)
                // Piano's bigger keys play fixed notes, so they need just one version.
                let count = pack == .piano && k != .normal ? 1 : pack.variants
                let sounds = (0..<count).map { v in
                    Synth.render(layers, detune: pack.detune(v),
                                 seed: UInt64(v * 7919 + (isUp ? 104_729 : 0) + 1))
                }
                if isUp { up[k] = sounds } else { down[k] = sounds }
            }
        }
    }
}

// The keys of a Mac keyboard, row by row (key codes), from the number row down.
let keyboardRows: [[Int]] = [
    [50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24, 51],
    [48, 12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30, 42],
    [57, 0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39, 36],
    [56, 6, 7, 8, 9, 11, 45, 46, 43, 47, 44, 60],
    [63, 59, 58, 55, 49, 54, 61, 123, 125, 124],
]

// Rough left-to-right position of each key (-1 ... 1), used to pan the sound and to lay out the piano.
let keyPosition: [Int: Float] = {
    var map: [Int: Float] = [:]
    for row in keyboardRows {
        for (i, code) in row.enumerated() { map[code] = Float(i) / Float(row.count - 1) * 2 - 1 }
    }
    map[49] = 0          // space bar sits in the middle
    map[126] = 0.85      // up arrow
    return map
}()

// Which row a key is on, 0 = number row.
let keyRow: [Int: Int] = {
    var map: [Int: Int] = [:]
    for (r, row) in keyboardRows.enumerated() { for code in row { map[code] = r } }
    return map
}()

// A short typed phrase, used for the preview when you pick a sound and for --render.
func demoTyping() -> [(time: Double, code: Int, up: Bool)] {
    let codes = [17, 4, 14, 49, 12, 32, 34, 8, 40, 49, 11, 15, 31, 13, 45, 49, 3, 31, 7, 51, 51, 7, 36]
    var rng = Rng(s: 42)
    var t = 0.0, out: [(Double, Int, Bool)] = []
    for c in codes {
        out.append((t, c, false))
        out.append((t + 0.065 + Double(rng.next()) * 0.015, c, true))
        t += 0.125 + Double(rng.next()) * 0.04 + (c == 49 ? 0.05 : 0)
    }
    return out
}
