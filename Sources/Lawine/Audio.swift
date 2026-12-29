import AVFoundation

/// Musik und Effekte liegen als Dateien in "audio"; fehlen sie, springt ein Synthesizer ein.
/// Eigene Lieder aus dem Ordner "mp3" neben der App kommen ans Ende der Abspielliste.
final class Audio {
    struct Voice { var on = false, t: Float = 0, dur: Float = 0, f0: Float = 0, f1: Float = 0, noise: Float = 0, amp: Float = 0, ph: Float = 0 }
    struct S { var wind: Float = 0, carve: Float = 0, grind: Float = 0, boost: Float = 0; var w: Float = 0, c: Float = 0, g: Float = 0, b: Float = 0
        var l1: Float = 0, l2: Float = 0, l3: Float = 0, ph: Float = 0, seed: UInt32 = 1 }
    private let engine = AVAudioEngine(), player = AVAudioPlayerNode(), eq = AVAudioUnitEQ(numberOfBands: 1), fx = AVAudioMixerNode(), hall = AVAudioUnitReverb()
    private let s = UnsafeMutablePointer<S>.allocate(capacity: 1), v = UnsafeMutablePointer<Voice>.allocate(capacity: 12)
    private var next = 0, files: [URL] = [], track = 0, cut: Float = 20000
    private var menuFile: URL?, inMenu = true, token = 0, running = false
    private var loops: [String: AVAudioPlayerNode] = [:], shots: [String: AVAudioPCMBuffer] = [:], pool: [AVAudioPlayerNode] = [], poolNext = 0
    private var calls: [String: AVAudioPCMBuffer] = [:], talkUntil = Date.distantPast
    private let speaker = AVAudioPlayerNode(), echo = AVAudioUnitDelay()
    var voice = UserDefaults.standard.object(forKey: "stimme") as? Bool ?? true { didSet { UserDefaults.standard.set(voice, forKey: "stimme"); if !voice { speaker.stop(); talkUntil = .distantPast } } }
    private let shotFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    private var crowdLevel: Float = 0
    /// Feste Liedwahl aus dem Menü; nil = automatischer Mix
    private var chosen: URL?, musicDir: URL?, ownFiles: [URL] = []
    static let types = ["mp3", "m4a", "wav", "aiff", "aif", "flac"]
    private static var titles: [String: String] { ["musik1": "Big Beat", "musik2": "Punk Rock", "musik3": "Drum and Bass", "musik4": "Industrial Metal", "musik5": "Funk Hip-Hop", "musik6": "Electro House", "musik7": "Ska Punk", "musik8": tr("Orchester-Jagd", "Orchestral Chase"), "musik9": tr("Spuk-Beats", "Haunted Beats"), "musik10": tr("Koto-Bass", "Koto Bass"), "musik11": "Bubblegum Pop", "menue": tr("Menü-Groove", "Menu Groove")] }
    /// Zufallsmusik: bei jeder Fahrt ein anderes Lied, auch aus dem Ordner mp3; erst wenn alle dran waren, geht es von vorn los
    var shuffle = UserDefaults.standard.object(forKey: "zufall") as? Bool ?? (UserDefaults.standard.string(forKey: "musik") == nil) { didSet { UserDefaults.standard.set(shuffle, forKey: "zufall") } }
    private var bag: [URL] = [], lastDrawn: URL?
    func draw() -> URL? {
        rescan(); bag.removeAll { !files.contains($0) }
        if bag.isEmpty { bag = files.shuffled(); if bag.count > 1 && bag.last == lastDrawn { bag.swapAt(0, bag.count - 1) } }
        lastDrawn = bag.popLast(); return lastDrawn
    }
    func toggleShuffle() {
        shuffle.toggle(); if shuffle { chosen = nil; UserDefaults.standard.removeObject(forKey: "musik"); if !music { music = true } }
        if inMenu || shuffle { inMenu ? playCurrent() : play(draw()) }
    }
    var musicName: String {
        if shuffle { return tr("Zufall · \(files.count) Lieder", "Shuffle · \(files.count) songs") }
        guard let c = chosen else { return tr("Automatischer Mix", "Automatic mix") }
        let n = c.deletingPathExtension().lastPathComponent
        return ownFiles.contains(c) || c == menuFile ? (Self.titles[n] ?? n) : n
    }
    private static func list(_ d: URL?, _ ext: [String]) -> [URL] {
        guard let d, let l = try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil) else { return [] }
        return l.filter { ext.contains($0.pathExtension.lowercased()) }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
    /// Ordner neu einlesen, damit frisch hineingelegte Lieder sofort auftauchen
    private func rescan() { files = ownFiles + Self.list(musicDir, Self.types); if files.isEmpty { track = 0 } else { track %= files.count } }
    func chooseMusic(_ step: Int) {
        rescan()
        let all: [URL?] = [nil] + files.map { $0 } + (menuFile.map { [$0] } ?? [])
        let i = all.firstIndex { $0 == chosen } ?? 0
        if shuffle { shuffle = false } else { chosen = all[(i + step + all.count) % all.count] }
        UserDefaults.standard.set(chosen?.lastPathComponent, forKey: "musik")
        if !music { music = true }
        playCurrent()
    }
    /// Spielt das gewählte Lied, sonst Menümusik oder den Mix
    private func playCurrent() {
        if let c = chosen { if playing != c || !player.isPlaying { play(c) } }
        else if inMenu { play(menuFile ?? files.first) } else if !files.isEmpty { play(files[track]) }
    }
    private var playing: URL?
    var music = true { didSet { player.volume = music ? 0.55 : 0 } }

    init(audioDir: URL?, musicDir: URL?) {
        s.initialize(to: S()); v.initialize(repeating: Voice(), count: 12)
        let sr = Float(44100), fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let s = s, v = v
        let src = AVAudioSourceNode(format: fmt) { _, _, n, abl in
            let bufs = UnsafeMutableAudioBufferListPointer(abl)
            for i in 0..<Int(n) {
                s.pointee.w += (s.pointee.wind - s.pointee.w) * 0.0004; s.pointee.c += (s.pointee.carve - s.pointee.c) * 0.0015
                s.pointee.g += (s.pointee.grind - s.pointee.g) * 0.003; s.pointee.b += (s.pointee.boost - s.pointee.b) * 0.001
                s.pointee.seed = s.pointee.seed &* 1664525 &+ 1013904223
                let r = Float(Int32(bitPattern: s.pointee.seed)) / 2147483648
                s.pointee.l1 += (r - s.pointee.l1) * (0.015 + 0.07 * s.pointee.w); s.pointee.l2 += (r - s.pointee.l2) * 0.32; s.pointee.l3 += (s.pointee.l2 - s.pointee.l3) * 0.08
                s.pointee.ph += 1 / sr; if s.pointee.ph > 100 { s.pointee.ph -= 100 }
                let p = s.pointee.ph * 2 * .pi
                var o = s.pointee.l1 * s.pointee.w * 0.8 + (s.pointee.l2 - s.pointee.l3) * s.pointee.c * 0.32
                o += (sin(p * 740) * 0.35 + sin(p * 1187) * 0.25 + r * 0.4) * s.pointee.g * 0.11 + s.pointee.l1 * sin(p * 55) * s.pointee.b * 1.4
                for k in 0..<12 where v[k].on {
                    let u = v[k].t / v[k].dur
                    if u >= 1 { v[k].on = false; continue }
                    v[k].ph += (v[k].f0 + (v[k].f1 - v[k].f0) * u) / sr; if v[k].ph > 1 { v[k].ph -= 1 }
                    let e = (1 - u) * (1 - u) * min(1, v[k].t * 300)
                    o += (sin(v[k].ph * 2 * .pi) * (1 - v[k].noise) + s.pointee.l2 * v[k].noise * 1.6) * e * v[k].amp
                    v[k].t += 1 / sr
                }
                o = tanh(o)
                for b in bufs { b.mData!.assumingMemoryBound(to: Float.self)[i] = o }
            }
            return noErr
        }
        engine.attach(src); engine.connect(src, to: engine.mainMixerNode, format: fmt)
        eq.bands[0].filterType = .lowPass; eq.bands[0].frequency = 20000; eq.bands[0].bypass = false
        engine.attach(player); engine.attach(eq)
        self.musicDir = musicDir
        func list(_ d: URL?, _ e: [String]) -> [URL] { Self.list(d, e) }
        let own = list(audioDir, ["m4a"])
        menuFile = own.first { $0.lastPathComponent.hasPrefix("menue") }
        ownFiles = own.filter { $0 != menuFile }; rescan()
        if !shuffle, let n = UserDefaults.standard.string(forKey: "musik") { chosen = (files + (menuFile.map { [$0] } ?? [])).first { $0.lastPathComponent == n } }
        engine.connect(player, to: eq, format: fmt); engine.connect(eq, to: engine.mainMixerNode, format: fmt)
        for u in list(audioDir, ["wav"]) {
            guard let f = try? AVAudioFile(forReading: u), f.processingFormat == shotFormat, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { print("Klang nicht lesbar:", u.lastPathComponent); continue }
            shots[u.deletingPathExtension().lastPathComponent] = b
        }
        engine.attach(fx); engine.attach(hall); hall.loadFactoryPreset(.cathedral); hall.wetDryMix = 0
        engine.connect(fx, to: hall, format: shotFormat); engine.connect(hall, to: engine.mainMixerNode, format: shotFormat)
        func node() -> AVAudioPlayerNode { let n = AVAudioPlayerNode(); engine.attach(n); engine.connect(n, to: fx, format: shotFormat); return n }
        for n in ["carve", "glide", "ice", "wind", "grind", "boost", "crowd", "lava", "wasser", "pulver", "lawine", "sturm", "meer", "fruehling", "spuk"] where shots[n] != nil { loops[n] = node() }
        for u in list(audioDir?.appendingPathComponent("voice"), ["m4a", "wav"]) {
            guard let f = try? AVAudioFile(forReading: u), f.processingFormat == shotFormat, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: b)) != nil else { continue }
            calls[u.deletingPathExtension().lastPathComponent] = b
        }
        echo.delayTime = 0.27; echo.feedback = 38; echo.wetDryMix = 30; echo.lowPassCutoff = 3200
        engine.attach(speaker); engine.attach(echo); engine.connect(speaker, to: echo, format: shotFormat); engine.connect(echo, to: fx, format: shotFormat)
        if !shots.isEmpty { pool = (0..<14).map { _ in node() } }
        do { try engine.start() } catch { print("Audio nicht verfügbar:", error); return }
        running = true
        for (n, p) in loops { p.volume = 0; p.scheduleBuffer(shots[n]!, at: nil, options: .loops); p.play() }
        pool.forEach { $0.play() }
        player.volume = 0.55
        playCurrent()
        print("Audio: \(shots.count) Effekte, \(files.count) Lieder, \(calls.count) Ansagen")
    }
    private func play(_ u: URL?) {
        guard running, let u else { return }
        guard let f = try? AVAudioFile(forReading: u) else { print("Lied nicht lesbar:", u.lastPathComponent); return }
        playing = u
        token += 1; let mine = token
        player.stop()
        if player.outputFormat(forBus: 0) != f.processingFormat {
            engine.disconnectNodeOutput(player); engine.disconnectNodeOutput(eq)
            engine.connect(player, to: eq, format: f.processingFormat); engine.connect(eq, to: engine.mainMixerNode, format: f.processingFormat)
        }
        player.scheduleFile(f, at: nil, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async { guard let self, self.token == mine else { return }; if self.chosen != nil { self.play(self.chosen) } else if self.inMenu { self.playCurrent() } else { self.nextTrack() } }
        }
        player.play()
    }
    var status: String { "Engine \(engine.isRunning), Musik \(player.isPlaying), Auswahl: \(musicName), spielt: \(playing?.lastPathComponent ?? "-")" }
    func nextTrack() { guard !files.isEmpty else { return }; if shuffle { play(draw()); return }; chosen = nil; track = (track + 1) % files.count; play(files[track]) }
    private func shot(_ n: String, _ vol: Float, rate: Float = 1) -> Bool {
        guard running, let b = shots[n] else { return false }
        let p = pool[poolNext]; poolNext = (poolNext + 1) % pool.count
        p.stop(); p.volume = vol; p.scheduleBuffer(b, at: nil); p.play(); return true
    }
    private var lastRocket = Date.distantPast, lastCheer = Date.distantPast
    /// Zuschauer jubeln und kreischen
    private func cheer(_ v: Float) {
        guard Date().timeIntervalSince(lastCheer) > 4 else { return }
        lastCheer = Date(); crowdLevel = max(crowdLevel, 0.55 * v); _ = shot(["jubel1", "jubel2", "jubel3"].randomElement()!, 0.5 * v)
    }
    private var lastCart: Float = 0
    private var lastScream = Date.distantPast
    /// Jubel in großen Sprüngen, Aufschrei bei Stürzen; nicht pausenlos. Taste V schaltet beides mit dem Ansager ab
    private func scream(_ kind: String, _ vol: Float) {
        let l = shots.keys.filter { $0.hasPrefix(kind) }
        guard voice, let n = l.randomElement(), Date().timeIntervalSince(lastScream) > (kind == "sturz" ? 1.5 : 6) else { return }
        lastScream = Date(); _ = shot(n, vol)
    }
    /// Spricht die Teile nacheinander; ein neuer Trick unterbricht die alte Ansage
    @discardableResult func say(_ parts: [String]) -> Double {
        let l = parts.compactMap { calls[$0] }
        guard running, voice, !l.isEmpty else { return 0 }
        speaker.stop(); speaker.volume = 1
        for b in l { speaker.scheduleBuffer(b, at: nil) }
        speaker.play()
        let t = l.reduce(0.0) { $0 + Double($1.frameLength) / 44100 }; talkUntil = Date() + t; return t
    }
    var missingCalls: [String] {
        var want: [String] = ["bigair", "slide", "grind", "perfect", "boost", "endless", "insane"]
        for i in 1...10 { want.append("g\(i)") }
        for i in 1...4 { want.append("u\(i)") }
        for i in 1...3 { want.append("b\(i)"); want.append("f\(i)") }
        for i in 2...12 { want.append("s\(i * 180)") }
        return want.filter { calls[$0] == nil }
    }
    private func hit(_ f0: Float, _ f1: Float, _ d: Float, _ n: Float, _ a: Float) { v[next] = Voice(on: true, t: 0, dur: d, f0: f0, f1: f1, noise: n, amp: a); next = (next + 1) % 12 }
    func beep(_ go: Bool) { hit(go ? 880 : 440, go ? 880 : 440, go ? 0.6 : 0.2, 0, 0.3) }
    func event(_ e: GameEvent) {
        switch e {
        case .jump(let c): if !shot("jump", 0.25 + 0.25 * c) { hit(160, 420, 0.22, 0.45, 0.25 + 0.15 * c) }
        case .land(let i): if !shot("land", min(1.3, 0.5 + i * 0.05)) { hit(110, 45, 0.3, 0.6, min(0.8, 0.25 + i * 0.03)) }
        case .shortcut: scream("schrei", 0.6); _ = shot("uber", 0.4)
        case .slideStart: _ = shot("knack", 1.2); _ = shot("donner2", 0.7); scream("sturz", 0.8)
        case .buried: _ = shot("crash", 1); _ = shot("knack", 0.8); scream("sturz", 0.8)
        case .escaped: _ = shot("uber", 0.8); scream("schrei", 0.8); crowdLevel = 1
        case .boing: _ = shot("boing", 0.8)
        case .thunder(let m): let v = 1.2 * smooth(260, 20, m) + 0.25; DispatchQueue.main.asyncAfter(deadline: .now() + Double(min(m, 250)) / 340) { [weak self] in _ = self?.shot(m < 80 ? "donner1" : "donner2", v) }
        case .cart: _ = shot("lore", 0.8)
        case .whale: _ = shot("wal", 0.9)
        case .rocket(let m): if Date().timeIntervalSince(lastRocket) > 0.28 { lastRocket = Date(); _ = shot(Bool.random() ? "rakete1" : "rakete2", 0.4 * smooth(130, 10, m) + 0.05) }
        case .boom(let m, let crackle): let v = 0.75 * smooth(190, 15, m) + 0.08; _ = shot(crackle ? "knall2" : ["knall1", "knall1", "knall3"].randomElement()!, v, rate: 1)
        case .fans(let v): cheer(v)
        case .splash: _ = shot("land", 1.3); scream("sturz", 0.7)
        case .bigAir: scream("schrei", 0.6)
        case .burn: scream("sturz", 0.8); _ = shot("boost", 0.9); _ = shot("land", 1)
        case .sketchy: if !shot("land", 1.2) { hit(150, 60, 0.4, 0.7, 0.6) }
        case .crash: if !shot("crash", 0.75) { hit(90, 30, 0.8, 0.75, 0.95) }
        case .trick(_, let p): if !shot("trick", p > 2500 ? 0.4 : 0.25) { hit(620, p > 2500 ? 1400 : 980, 0.25, 0, 0.16) }
        case .bank: hit(980, 1320, 0.3, 0, 0.08)
        case .scrape(let v): if !shot("railhit", 0.2 + v * 0.05) { hit(1200, 600, 0.15, 0.2, 0.2) }
        case .clang: if !shot("railhit", 0.9) { hit(900, 400, 0.25, 0.4, 0.4) }
        case .railOn: if !shot("railhit", 0.45) { hit(1500, 700, 0.18, 0.3, 0.3) }
        case .uberReady: if !shot("uber", 0.4) { hit(440, 1760, 0.6, 0.1, 0.24) }
        case .letter: if !shot("uber", 0.65) { hit(440, 1760, 0.6, 0.1, 0.24) }
        case .avalanche: hit(60, 30, 2, 0.6, 0.7); _ = shot("uber", 0.9); crowdLevel = 1
        case .perfect: hit(660, 1320, 0.35, 0, 0.14); crowdLevel = max(crowdLevel, 0.6); cheer(0.8)
        case .bigAir: break
        }
    }
    func update(_ g: Game) {
        if music { player.volume += ((talkUntil > Date() ? 0.26 : 0.55) - player.volume) * 0.12 }      // Musik macht der Ansage Platz
        hall.wetDryMix += (38 * g.cave - hall.wetDryMix) * 0.15
        let r = g.player, live = g.phase == .race || g.phase == .finished || g.phase == .title
        let q: Float = g.phase == .title ? 0.25 : 1
        let wind = live ? q * smooth(3, 50, r.speed) : 0, glide = live && r.mode == .ground ? q * smooth(2, 25, r.speed) : 0
        let carve = glide * smooth(0.2, 0.9, abs(r.steerS)), grind: Float = live && r.mode == .rail ? q : 0, boost: Float = live && r.boosting ? q : 0
        func ramp(_ n: String, _ v: Float, _ rate: Float = 0.18) -> Bool { guard let p = loops[n] else { return false }; p.volume += (v - p.volume) * rate; return true }
        s.pointee.wind = ramp("wind", wind * (r.mode == .air ? 0.75 : 0.5)) ? 0 : wind
        s.pointee.carve = ramp("glide", glide * 0.4 * (1 - 0.85 * r.ice)) && ramp("carve", carve * 0.6 * (1 - 0.7 * r.ice)) ? 0 : glide * (0.25 + abs(r.steerS) * 0.8)
        // Eis: Kante kratzt, beim Lenken deutlich härter, dazu unregelmäßiges Knirschen
        let grit = 0.75 + 0.25 * sin(g.time * 23) * sin(g.time * 9.1 + 1)
        let scrape = glide * r.ice * (0.7 + 0.3 * smooth(0.1, 0.8, abs(r.steerS))) * grit
        if !ramp("ice", scrape, 0.4) { _ = ramp("carve", max(carve * 0.6, scrape * 0.5)) }
        s.pointee.grind = ramp("grind", grind * 0.6, 0.35) ? 0 : grind
        s.pointee.boost = ramp("boost", max(boost * 0.5, glide * r.ice * 0.22)) ? 0 : boost
        // Lava brodelt, in der Höhle von allen Seiten
        var heat: Float = 0
        for p in g.course.lava where r.d > p.d0 - 30 && r.d < p.d1 + 30 { heat = max(heat, 0.45 + 0.55 * g.cave) }
        _ = ramp("lava", live ? q * heat : 0, 0.05)
        var river: Float = 0
        for w in g.course.track.rivers { let far: Float = abs(w.d - r.d) / 130; river = max(river, 1 - far) }
        _ = ramp("wasser", live ? q * river * river * 1.5 : 0, 0.08); _ = ramp("pulver", glide * r.powder * 0.8)
        let th = g.course.track.theme, amb: Float = live ? q * (1 - 0.6 * g.cave) : 0
        _ = ramp("lawine", live && g.slide.fade > 0 ? g.slide.fade * (0.3 + 1.1 * smooth(95, 8, g.slide.gap)) : 0, 0.08)
        _ = ramp("sturm", th == .storm ? amb * (0.3 + 0.07 * abs(g.course.wind(g.course.time))) : amb * 0.3 * g.weather.y, 0.06); _ = ramp("spuk", th == .mine ? (live ? q * 0.6 : 0) : 0, 0.05)
        _ = ramp("fruehling", th == .blossom ? amb * 0.55 : 0, 0.05); _ = ramp("meer", g.course.strait(r.d, 60) != nil ? amb * 0.7 : 0, 0.05)
        if r.wet > 0.4 { _ = ramp("wasser", q * 0.9, 0.5) }
        if live, let k = g.course.carts.first(where: { $0.d > r.d && $0.d - r.d < 60 }), k.d != lastCart { lastCart = k.d; if g.phase == .race { event(.cart) } }
        if g.phase == .countdown { lastCart = 0 }
        // Publikum an Start, Ziel und großen Schanzen
        let spots = [Float(50), g.course.length] + g.course.kickers.filter { $0.h > 4.5 && !$0.alt }.map(\.d)
        let near = spots.map { max(0, 1 - abs($0 - r.d) / ($0 < 100 || $0 >= g.course.length ? 110 : 50)) }.max() ?? 0
        crowdLevel *= 0.99
        _ = ramp("crowd", g.phase == .paused ? 0 : (g.phase == .title ? 0.12 : 1) * min(1, near + crowdLevel) * 0.45, 0.06)
        if (g.phase == .title) != inMenu && g.phase != .paused {
            inMenu = g.phase == .title
            if !inMenu, shuffle { play(draw()) } else if !inMenu, chosen == nil, let n = g.course.track.song, let f = ownFiles.first(where: { $0.deletingPathExtension().lastPathComponent == n }) { play(f) } else { playCurrent() }      // Welten mit eigenem Lied
            if inMenu && !files.isEmpty { track = (track + 1) % files.count }      // nächstes Rennen, nächstes Lied
        }
        // In langen Flügen wird die Musik dumpf und öffnet sich bei der Landung
        let want: Float = g.phase == .paused ? 500 : (r.mode == .air && r.airTime > 0.35 && g.phase == .race ? 900 : 20000)
        cut += (want - cut) * 0.12; eq.bands[0].frequency = cut
    }
}
