import simd
import Foundation

enum Phase { case title, countdown, race, finished, paused }

final class Game {
    private(set) var course: Course, world: World
    private var cache: [Int: World] = [:]
    private(set) var trackIndex = 0, loading = false
    var onWorld: ((World) -> Void)?
    var trackT: Float = 9
    let player: Rider
    var rivals: [Rider] = []
    private var pilots: [Autopilot] = []
    var demo = Autopilot()
    private let figures = outfits.map { Figure($0) }
    var phase = Phase.title, resume = Phase.race
    var moodIndex = 0
    var time: Float = 0, clock: Float = 0, count: Float = 0
    var input = Controls()
    var autoplay = false
    /// Vorführmodus: startet nach Leerlauf im Titel, jede Eingabe beendet ihn
    private(set) var demoMode = false
    var musicName = "", musicT: Float = 9
    /// Titelbild beim Start: läuft rückwärts bis 0, jede Eingabe kürzt es ab
    var splash: Float = 0
    static let splashTime: Float = 4.5, splashFade: Float = 0.6
    var idle: Float = 0, demoKeys = Controls()
    static let demoDelay: Float = 15
    private var orbit: Float = 0, orbitSide: Float = 1
    var cam = Camera()
    private var drift = V2()
    private var camDir = V3(0, 0, -1), camPos = V3(), camAt = V3(), camLift: Float = 0, camSlope = V2(-0.3, -0.3), camWant = V3(0, 0, -1), shake: Float = 0, camInit = false, fov: Float = 1.05
    private var acc: Float = 0
    var pad: Pad.Kind?
    var popup = "", popupPts = 0, popupT: Float = 9, banner = "", bannerT: Float = 9
    var phaseT: Float = 0, placeT: Float = 9, moodT: Float = 0, letterT: Float = 9
    private var lastPhase = Phase.title, lastPlace = 4
    var place = 1, finalPlace = 1, best: Float?, newRecord = false
    private var finishTimes: [Int: Float] = [:]
    var onEvent: ((GameEvent) -> Void)?
    var onBeep: ((Bool) -> Void)?

    private struct P { var p: V3; var v: V3; var life: Float; var max: Float; var size: Float; var c: V4; var grav: Float }
    private var ps: [P] = []
    private var ribbon: [[V3]] = [[], []]
    private var rng = RNG(5)
    var slide = Slide(), bolt = Bolt(), nextBolt: Float = 4, whaleN = -1, whaleD: Float = 0, whaleWet: Float = 0
    var party = Party()
    /// Blick zurück, solange die Taste gehalten wird
    var lookBack = false
    func roll(_ a: Float, _ b: Float) -> Float { rng.range(a, b) }
    func notify(_ e: GameEvent) { handle(e) }
    func impact(_ p: V3) { for _ in 0..<70 { let d = rng.dir(); emit(p, V3(d.x * 7, abs(d.y) * 12, d.z * 7), rng.range(0.4, 1.1), rng.range(0.05, 0.16), V4(0.6, 0.75, 1, -0.9), 9) }; if simd_length(p - player.pos) < 90 { shake = max(shake, 0.35) } }
    func water(_ p: V3, _ n: Int) { for _ in 0..<max(0, n) { let a = rng.range(0, 6.28), s = rng.range(1, 6); emit(p + V3(cos(a) * 1.5, 0, sin(a) * 2.5), V3(cos(a) * s, rng.range(3, 11), sin(a) * s), rng.range(0.7, 1.7), rng.range(0.2, 0.75), V4(0.8, 0.92, 1, 0.4), 9) } }
    private struct Spark { var p: V3, v: V3, life: Float, max: Float }
    private var sparks: [Spark] = []
    /// 0 = draußen, 1 = in der Eishöhle
    private(set) var cave: Float = 0
    private var trail: [[(p: V3, side: V3, on: Bool, glow: Float, deep: Float)]] = [[], [], [], []]

    init(track: Int = 0) {
        trackIndex = track; moodIndex = Self.moodOf(track)
        if track >= Track.all.count { stages = Self.build(Tour.all[track - Track.all.count]); world = stages[0]; course = world.course } else { course = Course(track); world = World(course) }
        player = Rider(course: course)
        for i in 0..<3 {
            rivals.append(Rider(course: course)); var a = Autopilot(); a.g = RNG(UInt64(i * 77 + 3)); a.useAlt = i == 1; a.lane = [-5, 5, -9][i]; pilots.append(a)
        }
        if track < Track.all.count { cache[track] = world }; best = Self.best(track)
        setup()
    }
    // MARK: Lange Rennen
    static var entries: Int { Track.all.count + Tour.all.count }
    static func moodOf(_ t: Int) -> Int { t < Track.all.count ? Track.all[t].mood : Tour.all[t - Track.all.count].legs[0].mood }
    var tour: Tour? { trackIndex < Track.all.count ? nil : Tour.all[trackIndex - Track.all.count] }
    /// Etappe des Spielers, gebaute Welten, Etappe je Fahrer, Zwischenzeiten; veil: Schneewolke beim Übergang
    private(set) var stage = 0, stages: [World] = [], splits: [Float] = [], veil: Float = 0, stageT: Float = 9
    private var legOf = [0, 0, 0, 0]
    var onStages: (([World]) -> Void)?
    private func way(_ i: Int) -> Float { stages.prefix(tour == nil ? 0 : legOf[i]).reduce(0) { $0 + $1.course.exitD } + riders[i].d }
    /// Gefahrene Meter über alle Etappen
    var progress: Float { way(0) }
    /// Nebel und Schneefall an dieser Stelle
    var weather: V2 { tour.map { $0.legs[stage].weather(player.d / course.length) } ?? V2() }
    static func build(_ t: Tour) -> [World] {
        var w = [World?](repeating: nil, count: t.legs.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: w.count) { i in let x = World(Course(t.legs[i].track, leg: t.legs[i], exit: i < t.legs.count - 1)); lock.lock(); w[i] = x; lock.unlock() }
        return w.map { $0! }
    }
    private func nextStage() {
        let old = tour!.legs[stage].mood
        splits.append(clock - splits.reduce(0, +)); stage += 1; legOf[0] = stage; show(stages[stage]); player.enter(course); demo.forget()
        if moodIndex == old { moodIndex = tour!.legs[stage].mood }      // selbst gewähltes Licht bleibt
        freshCourse(); veil = 1; stageT = 0; onBeep?(true)
    }
    private func show(_ w: World) { if world !== w { world = w; course = w.course; onWorld?(w) } }
    /// Spuren, Funken und Ereignisse gehören zur Strecke
    private func freshCourse() {
        ps = []; sparks = []; cave = 0; ribbon = [[], []]; trail = [[], [], [], []]; camInit = false
        party = Party(); slide = Slide(); bolt = Bolt(); nextBolt = 4; whaleN = -1; course.time = 0; course.jellyHit = course.jellyHit.map { _ in -99 }
    }
    static func key(_ t: Int) -> String { t >= Track.all.count ? "best-" + Tour.all[t - Track.all.count].key : t == 0 ? "best" : "best\(t)" }
    static func best(_ t: Int) -> Float? { let b = UserDefaults.standard.float(forKey: key(t)); return b > 0 ? b : nil }
    /// Streckenwahl im Titel; neue Strecken werden im Hintergrund gebaut
    func select(_ step: Int) {
        if phase == .paused { pauseItem = (pauseItem + step + 3) % 3; return }
        guard phase == .title else { return }
        trackIndex = (trackIndex + step + Self.entries) % Self.entries; stage = 0
        moodIndex = Self.moodOf(trackIndex); moodT = 0; trackT = 0; best = Self.best(trackIndex)
        let want = trackIndex
        if let t = tour {
            loading = true
            DispatchQueue.global(qos: .userInitiated).async {
                let w = Self.build(t)
                DispatchQueue.main.async { [weak self] in guard let self, self.trackIndex == want, self.phase == .title else { return }; self.stages = w; self.onStages?(w); self.use(w[0]) }
            }
            return
        }
        if !stages.isEmpty { stages = []; onStages?([]) }
        if let w = cache[want] { use(w); return }
        if cache.count > 5 { cache = cache.filter { abs($0.key - want) < 3 } }      // höchstens ein paar Welten im Speicher halten
        loading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let w = World(Course(want))
            DispatchQueue.main.async { [weak self] in guard let self else { return }; self.cache[want] = w; if self.trackIndex == want && self.phase == .title { self.use(w) } }
        }
    }
    private func use(_ w: World) {
        loading = false; world = w; course = w.course
        setup(); onWorld?(w)
    }
    var riders: [Rider] { [player] + rivals }
    var mood: Mood { Mood.all[moodIndex] }

    private func setup() {
        if let t = tour { if stage > 0 && moodIndex == t.legs[stage].mood { moodIndex = t.legs[0].mood }; stage = 0; show(stages[0]) }
        legOf = [0, 0, 0, 0]; splits = []; veil = 0; stageT = 9; for r in riders { r.course = course }
        demo.forget(); for i in pilots.indices { pilots[i].forget() }
        player.reset()
        for (i, r) in rivals.enumerated() {
            r.reset(); r.meter = 0.6
            r.pos.x += [-4, 3.6, -7.5][i]; r.pos.y = course.terrain(r.pos.x, r.d); r.prevPos = r.pos
        }
        clock = 0; finishTimes = [:]; ps = []; sparks = []; cave = 0; ribbon = [[], []]; trail = [[], [], [], []]; camInit = false; popupT = 9; bannerT = 9; newRecord = false; acc = 0
        party = Party(); slide = Slide(); bolt = Bolt(); nextBolt = 4; whaleN = -1; course.time = 0; course.jellyHit = course.jellyHit.map { _ in -99 }
    }
    func start() { setup(); phase = .countdown; count = 3.2 }
    func toTitle() { setup(); phase = .title }
    func startDemo() { demoMode = true; autoplay = true; demo = Autopilot(); demo.g = RNG(UInt64(time * 1000) | 1); start(); player.meter = 1; player.uberReady = true }
    /// Vorführung direkt aus dem Startmenü
    func demoFromMenu() { if phase == .title && !loading { startDemo() } }
    /// true, wenn die Eingabe nur den Vorführmodus beendet hat
    func wake() -> Bool {
        idle = 0
        if splash > 0 { splash = min(splash, Self.splashFade); return true }
        guard demoMode else { return false }
        demoMode = false; autoplay = false; toTitle(); return true
    }
    func confirm() { switch phase { case .title: if !loading { start() }; case .finished: toTitle(); case .paused: switch pauseItem { case 1: start(); case 2: demoMode = false; autoplay = false; idle = 0; toTitle(); default: phase = resume }; default: break } }
    /// Auswahl in der Pause: 0 weiter, 1 neu starten, 2 Hauptmenü
    private(set) var pauseItem = 0
    func pause() {
        switch phase { case .paused: phase = resume; case .race, .countdown: resume = phase; phase = .paused; pauseItem = 0; case .finished: toTitle(); case .title: break }
    }
    func respawn() { if phase == .race { player.place(d: player.d, speed: 10) } }

    func update(_ dtIn: Float) {
        guard phase != .paused else { return }
        let dt = min(dtIn, 0.05)
        time += dt; popupT += dt; stageT += dt; veil = max(0, veil - dt * 1.3)
        if phase == .race && tour != nil && stage < stages.count - 1 { veil = max(veil, smooth(course.exitD - 45, course.exitD - 6, player.d)) }
        bannerT += dt; phaseT += dt; placeT += dt; moodT += dt; trackT += dt; musicT += dt; letterT += dt
        if phase != lastPhase { if lastPhase != .paused { phaseT = 0 }; lastPhase = phase }
        if splash > 0 { splash -= dt; idle = 0; if splash > Self.splashFade * 0.6 { phaseT = 0 } }
        if place != lastPlace { lastPlace = place; placeT = 0 }
        if phase == .countdown {
            let o = ceil(count); count -= dt
            if ceil(count) != o { onBeep?(count <= 0) }
            if count <= 0 { phase = .race; for r in riders { r.vel = yawDir(r.heading) * 9 } } else { camera(dt); return }
        }
        if phase == .title && !loading { idle += dt; if idle > Self.demoDelay { startDemo(); return } }
        if demoMode && phase == .finished && phaseT > 6 {        // nächste Strecke vorführen
            demoMode = false; autoplay = false; toTitle(); select(trackIndex >= Track.all.count - 1 ? Self.entries - trackIndex : 1); idle = Self.demoDelay - 1.5; return
        }
        acc += dt
        let h: Float = 1 / 240
        while acc >= h { acc -= h; fixed(h) }
        effects(dt); celebrate(dt); camera(dt)
    }

    private func fixed(_ h: Float) {
        hazards(h)
        var c = input
        if autoplay || phase == .title || phase == .finished { c = demo.controls(player); demoKeys = c }
        if phase == .finished { c.boost = false; c.jump = false; c.pitch = player.d > course.length + 60 ? -1 : 0 }
        if phase == .race { clock += h }
        player.guided = autoplay || phase == .title || phase == .finished
        player.step(h, c)
        for (i, r) in rivals.enumerated() {
            var c = pilots[i].controls(r)
            let ahead = way(i + 1) - way(0), last = legOf[i + 1] >= stages.count - 1 || tour == nil
            // sanftes Gummiband, damit das Rennen spannend bleibt
            if phase == .race && ahead > 45 + Float(i) * 25 { c.pitch = r.mode == .ground ? 0 : c.pitch; c.boost = false }
            if ahead < -50 { r.meter = max(r.meter, 0.7); c.boost = r.mode == .ground }
            if last && r.d > r.course.length + 50 { c = Controls(); c.pitch = -1 }
            r.guided = true; r.step(h, c); r.events.removeAll()
            if last { if r.d > r.course.length && finishTimes[i] == nil { finishTimes[i] = clock } }
            else if r.d > r.course.exitD { legOf[i + 1] += 1; r.enter(stages[legOf[i + 1]].course); pilots[i].forget(); trail[i + 1] = [] }
        }
        // Rempler
        let all = riders
        for i in 0..<4 { for j in i + 1..<4 where all[i].mode == .ground && all[j].mode == .ground && all[i].course === all[j].course {
            let v = all[i].pos - all[j].pos, l = simd_length(v)
            if l < 0.9 && l > 0.01 { all[i].vel.x += v.x / l * 0.4; all[j].vel.x -= v.x / l * 0.4 }
        } }
        if phase == .race { place = 1 + rivals.indices.filter { way($0 + 1) > way(0) }.count }
        for e in player.events { handle(e) }
        player.events.removeAll()
        if tour != nil && stage < stages.count - 1 {
            if phase == .race && player.d >= course.exitD && (player.mode == .ground || player.d > course.exitD + 80) { nextStage() }
        } else if phase == .race && player.d >= course.length {
            if tour != nil { splits.append(clock - splits.reduce(0, +)) }
            player.bankCombo(); phase = .finished; finalPlace = 1 + finishTimes.count
            if !autoplay && (best == nil || clock < best!) { best = clock; newRecord = true; UserDefaults.standard.set(clock, forKey: Self.key(trackIndex)) }
        }
        if phase == .title && player.d > course.length - 60 { setup() }
    }

    private func handle(_ e: GameEvent) {
        if phase == .title { return }
        onEvent?(e)
        func say(_ s: String) { banner = s; bannerT = 0 }
        switch e {
        case .trick(let n, let p): popup = n; popupPts = p; popupT = 0
        case .land(let i): shake = max(shake, min(0.22, max(0, i - 5) * 0.018));      // nur harte Landungen, sonst wackelt das Bild bei jeder Welle
            burst(player.pos, Int(10 + i * 4), 5, V3(1, 1, 1))
        case .railOn: spray(player, 70)
        case .scrape(let v): spray(player, 20 + Int(v * 5)); shake = max(shake, v * 0.04)
        case .bigAir: if player.tti > 2.6 { fireworks() }
        case .perfect: say(tr("PERFEKTE LANDUNG!", "PERFECT LANDING!")); fireworks(near: true)
        case .crash: shake = 0.6; burst(player.pos, 90, 7, V3(1, 1, 1)); say(tr("STURZ!", "CRASH!"))
        case .sketchy: say(tr("WACKLIG!", "SKETCHY!")); burst(player.pos, 40, 5, V3(1, 1, 1))
        case .uberReady: say(tr("ÜBER-TRICKS BEREIT!", "UBER TRICKS READY!"))
        case .shortcut: say(tr("ABKÜRZUNG!", "SHORTCUT!"))
        case .slideStart: shake = 1.4; say(tr("DER HANG BRICHT! FAHR!", "THE SLOPE IS BREAKING! RIDE!"))
        case .buried: shake = 1; say(tr("VON DER LAWINE ERWISCHT!", "CAUGHT BY THE AVALANCHE!")); burst(player.pos, 260, 9, V3(1, 1, 1))
        case .escaped: say(slide.caught == 0 ? tr("DER LAWINE ENTKOMMEN! +10.000", "OUTRAN THE AVALANCHE! +10,000") : tr("GESCHAFFT!", "MADE IT!")); fireworks(near: true)
        case .boing: burst(player.pos, 30, 5, V3(1, 0.5, 0.7))
        case .splash: shake = 0.5; say(tr("PLATSCH!", "SPLASH!")); burst(player.pos, 160, 8, V3(0.6, 0.85, 1))
        case .burn: shake = 0.5; say(tr("HEISS!", "HOT!")); embers(player.pos, 90, 7)
        case .letter(let n): letterT = 0; if n < 6 { say(tr("BUCHSTABE", "LETTER") + " \(uberWord[n - 1])!") }
        case .avalanche: say(tr("LAWINE! BOOST OHNE ENDE", "LAWINE! ENDLESS BOOST"))
        default: break
        }
    }

    // MARK: Effekte
    private func burst(_ p: V3, _ n: Int, _ s: Float, _ c: V3) {
        for _ in 0..<min(max(0, n), 400) { let d = rng.dir(); emit(p, player.vel * 0.45 + V3(d.x * s, abs(d.y) * s, d.z * s), rng.range(0.4, 1.0), rng.range(0.08, 0.35), V4(c, 0.55), 7) }
    }
    private func embers(_ p: V3, _ n: Int, _ s: Float) {
        for _ in 0..<max(0, n) { let d = rng.dir(); emit(p, V3(d.x * s, abs(d.y) * s * 1.4, d.z * s) + player.vel * 0.3, rng.range(0.5, 1.4), rng.range(0.05, 0.16), V4(1, rng.range(0.2, 0.5), 0.03, -0.9), 6) }
    }
    /// Lava blubbert: Spritzer in der Nähe, Flammen in den Feuerschalen
    private func volcanic(_ dt: Float) {
        guard course.track.theme == .lava, phase != .paused else { return }
        for _ in 0..<2 where rng.next() < dt * 14 {
            let d = player.d + rng.range(-10, 90)
            guard let q = course.lava.first(where: { d > $0.d0 + 6 && d < $0.d1 - 6 && rng.next() < 0.6 }) else { continue }
            let x = course.center(d) + q.edge * (course.halfW(d) + q.u), p = V3(x, course.terrain(x, d) + 0.1, -d)
            for _ in 0..<14 { emit(p + V3(rng.range(-0.6, 0.6), 0, rng.range(-0.6, 0.6)), V3(rng.range(-1.4, 1.4), rng.range(2.5, 7), rng.range(-1.4, 1.4)), rng.range(0.6, 1.3), rng.range(0.07, 0.2), V4(1, rng.range(0.18, 0.42), 0.02, -0.9), 8) }
        }
        if mood.night > 0 { for f in world.torches where abs(f.z - player.pos.z) < 110 && rng.next() < dt * 30 {
            emit(f + V3(rng.range(-0.12, 0.12), 0.25, rng.range(-0.12, 0.12)), V3(rng.range(-0.25, 0.25), rng.range(1.2, 2.8), rng.range(-0.25, 0.25)), rng.range(0.35, 0.8), rng.range(0.16, 0.42), V4(1, rng.range(0.25, 0.5), 0.04, -0.5), -1)
        } }
        for f in world.fires where abs(f.z - cam.eye.z) < 130 { for _ in 0..<2 where rng.next() < dt * 40 { emit(f + V3(rng.range(-0.6, 0.6), 0, rng.range(-0.6, 0.6)), V3(rng.range(-0.3, 0.3), rng.range(2, 4.5), rng.range(-0.3, 0.3)), rng.range(0.4, 0.9), rng.range(0.2, 0.5), V4(1, rng.range(0.25, 0.5), 0.04, -0.5), -1) } }
    }
    /// Feuerwerk links und rechts der Piste
    private func fireworks(near: Bool = false) {
        for s in [Float(-1), 1] {
            let d = player.d + (near ? 22 : 34), x = course.center(d) + s * (course.halfW(d) + 1), c = V3(x, course.terrain(x, d) + (near ? 6 : 11), -d)
            let col = [V4(1, 0.35, 0.05, -1), V4(0.1, 0.7, 1, -1), V4(1, 0.15, 0.6, -1)][Int(rng.next() * 2.99)]
            for _ in 0..<110 { let v = safeNorm(rng.dir(), UP) * rng.range(5, 12); emit(c, v, rng.range(0.7, 1.6), rng.range(0.07, 0.17), col, 4) }
        }
    }
    func emit(_ p: V3, _ v: V3, _ l: Float, _ s: Float, _ c: V4, _ g: Float) {
        if ps.count < 4200 { ps.append(P(p: p, v: v, life: l, max: l, size: s, c: c, grav: g)) }
    }
    /// Funken unter dem Board auf der Schiene
    private func spray(_ r: Rider, _ n: Int) {
        let f = safeNorm(r.vel, yawDir(r.heading)), side = safeNorm(simd_cross(f, UP), V3(1, 0, 0))
        for _ in 0..<max(0, n) where sparks.count < 1100 {
            let s: Float = rng.next() < 0.5 ? -1 : 1, l = rng.range(0.25, 0.85)
            let v = r.vel * rng.range(0.25, 0.75) + side * s * rng.range(0.6, 5.5) + UP * rng.range(0.4, 5) + rng.dir() * 1.2
            sparks.append(Spark(p: r.pos + f * rng.range(-0.45, 0.35) + side * s * 0.06, v: v, life: l, max: l))
        }
    }
    private func effects(_ dt: Float) {
        cave += ((course.inCave(player.pos) ? 1 : 0) - cave) * damp(5, dt)
        for i in sparks.indices {
            var k = sparks[i]; k.life -= dt; k.v.y -= 13 * dt; k.v *= 1 - 0.7 * dt; k.p += k.v * dt
            if k.v.y < 0 { let h = course.terrain(k.p.x, -k.p.z) + 0.02; if k.p.y < h { k.p.y = h; k.v.y *= -0.42; k.v.x *= 0.7; k.v.z *= 0.8 } }
            sparks[i] = k
        }
        sparks.removeAll { $0.life <= 0 }
        volcanic(dt)
        for q in course.track.rivers where abs(q.d - player.d) < 170 {      // Gischt am Wasserfall
            let x = course.center(q.d) + q.side * (course.halfW(q.d) + Course.fallT - 2.5), y = course.base(q.d) - 11.4
            for _ in 0..<3 where rng.next() < dt * 30 { emit(V3(x + rng.range(-1.5, 1.5), y, -q.d + rng.range(-4.5, 4.5)), V3(-q.side * rng.range(0.5, 3.5), rng.range(1.5, 6), rng.range(-1, 1)), rng.range(1.2, 2.6), rng.range(0.7, 1.7), V4(0.85, 0.93, 1, 0.20), 1.3) }
        }
        for (k, r) in riders.enumerated() where r.course === course && simd_length(r.pos - player.pos) < 160 {
            if r.wet > 0.3 && r.speed > 5 { for _ in 0..<Int(r.speed * 14 * dt + rng.next()) { let s: Float = rng.next() < 0.5 ? -1 : 1, sd = simd_cross(safeNorm(r.vel, V3(0, 0, -1)), UP); emit(r.pos + sd * s * 0.3, r.vel * rng.range(0.4, 0.8) + sd * s * rng.range(1.5, 6) + UP * rng.range(1.5, 5.5), rng.range(0.4, 0.9), rng.range(0.06, 0.2), V4(0.72, 0.9, 1, 0.5), 9) } }
            let f = safeNorm(r.vel, yawDir(r.heading)), side = simd_normalize(simd_cross(f, r.normal))
            if r.mode == .ground && r.speed > 5 {
                let carve = (abs(r.steerS) * smooth(6, 26, r.speed) + r.slip * 3) * (1 - 0.9 * smooth(0.55, 0.9, course.melt(r.pos.x, r.d)))
                if r.powder > 0.2 {      // Pulverfahne: hoch, weich, hängt in der Luft
                    var m = (r.speed * 3.2 + carve * 170) * r.powder * dt + rng.next()
                    while m > 1 { m -= 1; let sd: Float = rng.next() < 0.5 ? -1 : 1, out: Float = r.steerS > 0 ? -1 : 1
                        let v = r.vel * rng.range(0.25, 0.6) + side * (sd * rng.range(0.6, 2.4) + out * carve * rng.range(1, 5)) + r.normal * rng.range(1, 3.4 + carve * 3)
                        emit(r.pos - r.vel * (rng.next() * dt) - f * rng.range(0.2, 0.9), v, rng.range(0.6, 1.5), rng.range(0.16, 0.5), V4(1, 1, 1, 0.26), 2.6) }
                }
                var n = (carve * 260 + r.speed * 1.4) * dt + rng.next()
                while n > 1 {
                    n -= 1
                    let out: Float = r.steerS > 0 ? -1 : 1
                    let v = r.vel * rng.range(0.35, 0.7) + side * out * carve * rng.range(1, 6) + r.normal * rng.range(0.5, 1.5 + carve * 3.5)
                    emit(r.pos - r.vel * (rng.next() * dt) + f * rng.range(-0.7, 0.3) + side * out * 0.12, v, rng.range(0.3, 0.95), rng.range(0.05, 0.13 + carve * 0.22) * (1 - 0.6 * r.ice), V4(V3(1 - 0.45 * r.ice, 1 - 0.1 * r.ice, 1) * (1 - 0.5 * cave), 0.42), 6)
                }
            }
            if r.boosting && r.mode != .air {
                for _ in 0..<5 { emit(r.pos - r.vel * (rng.next() * dt) - f * 0.8 + rng.dir() * 0.15 + UP * 0.12, r.vel * 0.6 + rng.dir(), 0.3, rng.range(0.05, 0.14), r.avalanche ? V4(1, 0.35, 0.05, -0.7) : V4(0.1, 0.65, 1, -0.7), 0) }
            }
            if r.mode == .rail {
                spray(r, Int((k == 0 ? 720 : 220) * dt + rng.next()))
                emit(r.pos + UP * 0.05, r.vel, 0.06, rng.range(0.35, 0.6), V4(1, 0.5, 0.12, -0.32), 0)
            }
            if r.mode == .air && r.uber > 0 { for _ in 0..<2 { emit(r.pos + UP * 0.9 + rng.dir() * 0.7 - r.vel * 0.02, r.vel * 0.45, 0.45, rng.range(0.025, 0.06), V4(1, 0.4, 0.05, -0.7), 1) } }
            if r.mode == .crash && r.crashT < 1.2 { emit(r.pos, r.vel * 0.5 + rng.dir() * 3 + UP, 0.7, 0.3, V4(1, 1, 1, 0.4), 5) }
            // Spur im Schnee
            let on = r.mode == .ground
            if trail[k].isEmpty || simd_distance(trail[k].last!.p, r.pos) > 0.7 {
                let bd = r.q.act(V3(0, 0, -1)), w = lerp(lerp(0.11, 0.5, min(1, abs(simd_dot(bd, side)) * 1.2)), 0.72 + 0.35 * abs(r.steerS), r.powder)
                trail[k].append((r.pos + r.normal * (0.035 + 0.05 * r.powder), side * w, on, r.boosting ? 1 : 0, r.powder)); if trail[k].count > (course.track.theme == .powder ? 650 : 150) { trail[k].removeFirst(10) }
            }
        }
        for i in ps.indices { ps[i].life -= dt; ps[i].v.y -= ps[i].grav * dt; ps[i].v *= 1 - 0.9 * dt; ps[i].p += ps[i].v * dt }
        ps.removeAll { $0.life <= 0 }
        // Lichtbänder an Hand und Board während des Flugs
        let fly = player.mode == .air && player.airTime > 0.15 && phase != .title, src = [figures[0].handPos, figures[0].tailPos].map { course.path.squeeze(player.pos.x, player.d) < 0.75 ? course.path.rigid($0, about: player.pos) : $0 }
        for i in 0..<2 {
            if fly && phase != .paused { ribbon[i].append(src[i]) }
            if !ribbon[i].isEmpty && (!fly || ribbon[i].count > 42) { ribbon[i].removeFirst(min(ribbon[i].count, fly ? 1 : 2)) }
        }
    }

    // MARK: Kamera
    private var seenWarp = [0, 0, 0, 0], seenTurn: [Float] = [0, 0, 0, 0]      // turn: Summe aller Drehungen, auch wenn mehrere Wechsel in ein Bild fallen
    private func camera(_ dt: Float) {
        for (k, r) in riders.enumerated() where r.warp.n != seenWarp[k] {      // Fahrer hat den Streckenteil gewechselt: Kamera und Spuren mitnehmen
            seenWarp[k] = r.warp.n; if !trail[k].isEmpty { trail[k][trail[k].count - 1].on = false }
            let by = r.warp.turn - seenTurn[k]; seenTurn[k] = r.warp.turn; guard k == 0 else { continue }
            let turn = Quat(angle: -by, axis: UP), now = r.shown(clamp(acc * 240, 0, 1))
            camPos = now + turn.act(camPos - camAt); camAt = now
            camDir = turn.act(camDir); camWant = turn.act(camWant); ribbon = [[], []]
        }
        let r = player, p = r.shown(clamp(acc * 240, 0, 1))
        var want = safeNorm(V3(r.vel.x, 0, r.vel.z), yawDir(r.heading))
        if r.mode == .ground { want = safeNorm(want * 0.65 + yawDir(r.heading) * 0.35, want) }
        if !camInit { camInit = true; camDir = want; camWant = want; camPos = p - want * 6 + UP * 3; camAt = p }
        // Innen in einer Kehre dreht sich die gerade gerechnete Welt schnell unter dem Fahrer weg: Kamera fest an ihm führen
        let sq = course.path.squeeze(p.x, -p.z), tight: Float = course.flow ? 1 : max(smooth(0.75, 0.4, sq), smooth(1.4, 1.9, sq)), was = camAt; camAt = p
        let spin = simd_distance(was, p) < 40 ? Quat(angle: -(course.path.theta(-p.z) - course.path.theta(-was.z)) * tight, axis: UP) : World.still
        if tight > 0 { camDir = spin.act(camDir); camWant = spin.act(camWant) }
        camWant = safeNorm(camWant + (want - camWant) * damp(16, dt), want)
        camDir = safeNorm(camDir + (camWant - camDir) * damp(5.2, dt), camWant)
        let sf = smooth(8, 50, r.speed), air = r.airBlend
        // die Neigung springt bei jeder Landung und Welle: zweifach geglättet, sonst zuckt das ganze Bild
        let steep = r.speed > 5 && r.mode != .crash ? clamp(r.vel.y / r.speed, -0.6, 0.2) : -0.3
        camSlope.x += (steep - camSlope.x) * damp(9, dt); camSlope.y += (camSlope.x - camSlope.y) * damp(9, dt); let slope = camSlope.y
        let dist = 4.9 + 1.0 * sf + 1.7 * air, hgt: Float = 2.15 + 0.5 * air
        var goal = p - camDir * dist + UP * (hgt - slope * dist * (0.8 - 0.35 * air))
        // Vorführmodus: große Flüge von der Seite zeigen
        let show = demoMode && r.mode == .air && (r.airTime > 0.25 || orbit > 0.1) && r.tti > 0.55 && r.tti + r.airTime > 2.2
        if show && orbit < 0.02 { orbitSide = -orbitSide }
        orbit += ((show ? 1 : 0) - orbit) * damp(show ? 3 : 5, dt)
        if orbit > 0.02 {
            let side = simd_cross(camDir, UP) * orbitSide, a = 0.5 + r.airTime * 0.5
            let out: V3 = side * (sin(a) * 6), back: V3 = camDir * (cos(a) * 6), spot: V3 = p + out - back + UP * 0.9
            goal = simd_mix(goal, spot, V3(repeating: smooth(0, 1, orbit)))
        }
        if phase == .title {
            let a = time * 0.13; goal = p + V3(sin(a) * 6.5, 2.4 + sin(time * 0.2), cos(a) * 6.5)
        }
        var rel = camPos + r.vel * dt
        if tight > 0 { rel = simd_mix(rel, p + spin.act(camPos - was), V3(repeating: tight)) }
        camPos = rel + (goal - rel) * damp(phase == .title ? 3 : 10, dt)
        let cd = -camPos.z
        if course.nearCave(cd, 0) && abs(camPos.x - course.center(cd)) < course.caveR(cd) + Course.caveWall {
            if course.onRoof(camPos.x, cd, p.y + 1) { camPos.y = max(camPos.y, course.roofY(camPos.x, cd) + 0.9) }
            else {
                let c = course.center(cd), w = course.caveR(cd) - 2.2; camPos.x = clamp(camPos.x, c - w, c + w)
                camPos.y = max(min(camPos.y, course.ceiling(camPos.x, cd) - 0.8), course.terrain(camPos.x, cd) + 0.9)
            }
        } else { camPos.y = max(camPos.y, course.ground(camPos.x, cd, camPos.y + 3).h + 0.9) }
        shake *= exp(-6 * dt)
        cam.eye = camPos + V3(sin(time * 71), cos(time * 83), 0) * shake * 0.25
        cam.target = p + UP * 1.25 + (phase == .title ? V3() : (camDir * 3.5 + UP * (slope * 3.0)) * (1 - orbit))
        cam.up = simd_normalize(UP + simd_cross(camDir, UP) * r.steerS * 0.05 * (r.mode == .ground ? 1 : 0))
        fov += ((phase == .title ? 0.95 : 1.02 + 0.2 * sf + (r.boosting ? 0.14 : 0)) - fov) * damp(4, dt)
        if slide.on && !slide.over { shake = max(shake, 0.42 * smooth(55, 5, slide.gap)) }
        if lookBack && phase == .race {
            let w = course.path.kappa(p.z * -1), e = p + camDir * 5.5 + UP * 2.6; _ = w
            cam.eye = V3(e.x, max(e.y, course.ground(e.x, -e.z, e.y + 3).h + 1), e.z) + V3(sin(time * 71), cos(time * 83), 0) * shake * 0.25; cam.target = p - camDir * 9 + UP * 2.4; cam.up = UP
        }
        if tight > 0 {
            let up = course.path.turn(cam.up, -p.z)
            let path = course.path, a = path.bend(p), e0 = cam.eye, t0 = cam.target
            func exact(_ q: V3) -> V3 { let w = a + path.turn(q - p, -p.z); return w + (path.bend(q) - w) * (1 - tight) }
            cam.eye = course.path.rigid(cam.eye, about: p, tight); cam.target = course.path.rigid(cam.target, about: p, tight)
            let need = max(0, course.ground(cam.eye.x, -cam.eye.z, cam.eye.y + 3).h + 0.9 - cam.eye.y)
            camLift += (need - camLift) * damp(need > camLift ? 14 : 5, dt); cam.eye.y += camLift      // weich über Kanten im Schnee
            var we = exact(e0); we.y = cam.eye.y; cam.world = (we, exact(t0))
            let t = course.path.theta(-cam.eye.z), c = cos(t), s = sin(t); cam.up = V3(up.x * c + up.z * s, up.y, up.z * c - up.x * s)
        }
        if tight == 0 { camLift = 0; cam.world = nil }
        updateGuide(dt)
        cam.fov = fov
    }

    /// Wegweiser neben der Piste: Richtung zur Strecke, gemessen ab Blickrichtung (0 = geradeaus, rechts positiv)
    private(set) var guide: (show: Float, angle: Float) = (0, 0)
    private func updateGuide(_ dt: Float) {
        let r = player, path = course.path, d = r.d, t = course.offTrack(r.pos.x, d), here = path.bend(r.pos)
        guide.show += ((phase == .race && !demoMode && t > 28 ? 1 : 0) - guide.show) * damp(t > 28 ? 5 : 9, dt)
        guard guide.show > 0.01 else { return }
        let look = path.turn(camDir, d)
        func to(_ e: Float) -> (a: Float, l: Float) { let e = min(e, course.length), w = path.bend(V3(course.center(e), 0, -e)) - here; return (atan2(look.x * w.z - look.z * w.x, look.x * w.x + look.z * w.z), simd_length(V2(w.x, w.z))) }
        var best = to(d + 55)
        // beim Abkürzen zeigt er auf das nächste Pistenstück, wenn man schon dorthin fährt
        if path.lim(d, r.pos.x) < Path.far { let m = path.mate(d, r.pos.x); if m > d + 30 { let q = to(m + 30); if abs(q.a) < 1.2 || q.l < best.l { best = q } } }
        guide.angle += wrapAngle(best.a - guide.angle) * (guide.show < 0.1 ? 1 : damp(8, dt))
    }

    /// Entfernte Fahrer bekommen weniger Polygone
    private func figureDetail(_ r: Rider) -> Float { if r === player { return 1 }; let d = simd_length(r.pos - cam.eye); return d < 14 ? 1 : d < 35 ? 0.65 : 0.4 }

    func frame(_ dt: Float) -> Frame {
        var f = Frame()
        let al = clamp(acc * 240, 0, 1), dt = phase == .paused ? 0 : min(dt, 0.05)
        let sky = weather; f.cam = cam; f.focus = player.pos; f.mood = mood.with(sky); f.time = time
        f.blur = phase == .race ? smooth(24, 52, player.speed) * 0.7 + (player.boosting ? 0.6 : 0) + player.ice * 0.35 : 0
        f.dim = phase == .paused ? 0.45 : 0
        for (i, r) in riders.enumerated() where r.course === course {
            let p = r.shown(al) - UP * 0.2 * r.powder, from = f.list.fig.v.count
            figures[i].build(r, pos: p, q: r.shownQ(al), time: time, dt: dt, detail: figureDetail(r), into: &f.list)
            // Figuren werden als Ganzes in die gebogene Welt gesetzt, nicht Punkt für Punkt verbogen
            let path = course.path, o = path.bend(p), t = path.theta(-p.z), c = cos(t), s = sin(t)
            for j in from..<max(from, f.list.fig.v.count) {
                let v = f.list.fig.v[j].p, n = f.list.fig.v[j].n, x = v.x - p.x, z = v.z - p.z
                f.list.fig.v[j].p = V4(o.x + x * c - z * s, v.y, o.z + x * s + z * c, v.w); f.list.fig.v[j].n = V4(n.x * c - n.z * s, n.y, n.x * s + n.z * c, n.w)
            }
        }
        f.parts.reserveCapacity(ps.count + 900)
        for p in ps { let k = p.life / p.max; f.parts.append(Part(ps: V4(p.p, p.size * (1.7 - 0.7 * k)), c: V4(p.c.x, p.c.y, p.c.z, p.c.w * min(1, k * 1.6)))) }
        // Schneefall, umlaufend um die Kamera
        var g = RNG(1)
        let hot = course.track.theme == .lava, th = course.track.theme, gust = course.wind(course.time)
        f.flash = flash; wonders(&f, dt); nightLights(&f); drawParty(&f)
        let flakes = th == .blossom ? 330 : th == .candy ? 420 : th == .mine ? 260 : 800, fall: Float = th == .storm ? 9 : th == .avalanche ? 3.2 : th == .blossom ? 0.9 : 1.5
        drift += V2((th == .storm ? 2 + gust * 1.3 : th == .avalanche ? 4 : 0.8) * dt, 0)
        if th == .storm || th == .avalanche || th == .blossom || th == .candy || th == .mine {
            for i in 0..<flakes {
                let b: Float = 36, q = V3(g.next() * b + drift.x + (th == .blossom ? 1.5 * sin(time * 0.9 + Float(i)) : 0), g.next() * b - time * fall, g.next() * b) - cam.eye
                let w = V3(q.x - floor(q.x / b) * b, q.y - floor(q.y / b) * b, q.z - floor(q.z / b) * b) - b / 2, near = smooth(18, 11, simd_length(w)) * smooth(1, 3, simd_length(w)), p = cam.eye + w, k = g.next()
                switch th {
                case .storm:        // Graupel als Striche, von der Böe schräg gestellt
                    let v = V3(2 + gust * 1.3, -fall, 0) * 0.045, s = safeNorm(simd_cross(v, w), UP) * 0.011, col = V4(1.1, 1.2, 1.4, 0.55 * near * (1 - cave)), A = Part(ps: V4(p - s, -1), c: col), B = Part(ps: V4(p + s, 1), c: col), C = Part(ps: V4(p - v - s, -1), c: col), D = Part(ps: V4(p - v + s, 1), c: col)
                    f.trails += [A, B, C, B, D, C]
                case .blossom: f.parts.append(Part(ps: V4(p, 0.035 + 0.03 * k), c: V4(1.15, 0.55 + 0.25 * k, 0.72, 0.9 * near)))
                case .candy: f.parts.append(Part(ps: V4(p, 0.034), c: V4(World.sweets[i % 5] * 1.3, 0.9 * near)))
                case .mine: f.parts.append(Part(ps: V4(p, k < 0.25 ? 0.03 : 0.018), c: k < 0.25 ? V4(0.15, 0.9, 0.5, -0.6 * near) : V4(0.6, 0.7, 0.7, 0.45 * near)))
                default: f.parts.append(Part(ps: V4(p, 0.03), c: V4(1, 1, 1, 0.8 * near * (1 - cave))))
                }
            }
        } else { for _ in 0..<800 {
            let b: Float = 36, q = V3(g.next() * b + time * 0.8, g.next() * b - time * (hot ? -0.9 : 1.5), g.next() * b) - cam.eye
            let w = V3(q.x - floor(q.x / b) * b, q.y - floor(q.y / b) * b, q.z - floor(q.z / b) * b) - b / 2
            let near = smooth(18, 11, simd_length(w)) * smooth(1, 3, simd_length(w))
            if hot {      // Asche und glimmende Funken steigen auf
                let glim = g.next() < 0.3; f.parts.append(Part(ps: V4(cam.eye + w, glim ? 0.026 : 0.018), c: glim ? V4(1, 0.32, 0.04, -0.8 * near) : V4(0.35, 0.32, 0.32, 0.5 * near * (1 - cave)))); continue
            }
            f.parts.append(Part(ps: V4(cam.eye + w, 0.022), c: V4(1, 1, 1, 0.75 * (1 - cave) * near)))
        } }
        if sky.y > 0.02 {      // dichtes Schneetreiben auf einem Abschnitt
            for _ in 0..<Int(1500 * sky.y) {
                let b: Float = 30, q = V3(g.next() * b + time * 3.2, g.next() * b - time * 6, g.next() * b + time * 1.1) - cam.eye
                let w = V3(q.x - floor(q.x / b) * b, q.y - floor(q.y / b) * b, q.z - floor(q.z / b) * b) - b / 2, l = simd_length(w), k = g.next()
                f.parts.append(Part(ps: V4(cam.eye + w, 0.022 + 0.026 * k), c: V4(1, 1, 1, 0.9 * (1 - cave) * smooth(15, 9, l) * smooth(0.8, 2.5, l))))
            }
        }
        if hot {          // Rauchfahne über dem Vulkan, relativ zur Kamera (Größe über 100)
            for i in 0..<26 { let u = (time * 0.012 + Float(i) / 26).truncatingRemainder(dividingBy: 1), a = Float(i) * 2.4
                let p = V3(420 + sin(a) * 60 + u * u * 700, 500 + u * 760, -1750 + cos(a) * 60), low = 1 - smooth(0, 0.3, u)
                f.parts.append(Part(ps: V4(p, 110 + u * 260), c: V4(0.22 + 0.9 * low, 0.13 + 0.2 * low, 0.13, 0.42 * (1 - u) * smooth(0, 0.06, u)))) }
        }
        for k in sparks {      // Funken als glühende Striche
            let q = k.life / k.max, tail = k.p - k.v * 0.022, w = safeNorm(simd_cross(k.v, cam.eye - k.p), UP) * (0.010 + 0.010 * q)
            let c = V4(1, lerp(0.16, 0.68, q), lerp(0.01, 0.22, q), -min(1, q * 1.8)), e = V4(c.x, c.y * 0.6, c.z * 0.4, c.w * 0.15)
            let a = Part(ps: V4(k.p - w, -1), c: c), b = Part(ps: V4(k.p + w, 1), c: c), g = Part(ps: V4(tail - w * 0.4, -1), c: e), h = Part(ps: V4(tail + w * 0.4, 1), c: e)
            f.trails += [a, b, g, b, h, g]
        }
        // Rauch aus den Kaminen
        for c in world.chimneys where abs(c.z - cam.eye.z) < 170 { for i in 0..<9 {
            let t = (time * 0.16 + Float(i) / 9 + c.x * 0.37).truncatingRemainder(dividingBy: 1), u = t < 0 ? t + 1 : t
            f.parts.append(Part(ps: V4(c + V3(u * u * 2.6 + sin(u * 5 + c.z) * 0.25, u * 5.5, sin(u * 4 + c.x) * 0.3), 0.35 + u * 1.5), c: V4(0.80, 0.82, 0.88, 0.30 * (1 - u) * min(1, u * 7))))
        } }
        for t in trail where t.count > 1 { for i in 1..<t.count where t[i].on && t[i - 1].on {
            let a = t[i - 1], b = t[i], k = min(1, Float(i) / 40)
            if b.deep > 0.2 {      // Rinne im Tiefschnee: Farbe trägt die Seitenrichtung, der Shader formt das Relief
                func part(_ q: (p: V3, side: V3, on: Bool, glow: Float, deep: Float), _ u: Float) -> Part { Part(ps: V4(q.p + q.side * u, u), c: V4(safeNorm(q.side, V3(1, 0, 0)) * 0.5 + 0.5, 1 + q.deep * k)) }
                let v = [part(a, -1), part(a, 1), part(b, -1), part(b, 1)]; f.trails += [v[0], v[1], v[2], v[1], v[3], v[2]]
                if b.glow <= 0 { continue }
            }
            let c = b.glow > 0 ? V4(1, 0.42, 0.06, -0.75 * k * k) : V4(0.75, 0.85, 1.0, 0.5 * k)
            let v = [Part(ps: V4(a.p - a.side, -1), c: c), Part(ps: V4(a.p + a.side, 1), c: c), Part(ps: V4(b.p - b.side, -1), c: c), Part(ps: V4(b.p + b.side, 1), c: c)]
            f.trails += [v[0], v[1], v[2], v[1], v[3], v[2]]
        } }
        for (k, rb) in ribbon.enumerated() where rb.count > 2 {
            let col = k == 0 ? V3(0.25, 0.75, 1) : (player.uberReady ? V3(1, 0.4, 0.05) : V3(0.75, 0.85, 1))
            func edge(_ i: Int) -> (Part, Part) {
                let p = rb[i], q = safeNorm(simd_cross(rb[min(i + 1, rb.count - 1)] - rb[max(i - 1, 0)], cam.eye - p), UP), t = Float(i) / Float(rb.count - 1), w = q * 0.06 * t
                let al = -0.5 * t * smooth(2.5, 6, simd_length(p - cam.eye)) - 0.0001      // nahe der Kamera ausblenden
                return (Part(ps: V4(p - w, -1), c: V4(col, al)), Part(ps: V4(p + w, 1), c: V4(col, al)))
            }
            for i in 1..<rb.count { let a = edge(i - 1), b = edge(i); f.trails += [a.0, a.1, b.0, a.1, b.1, b.0] }
        }
        return f
    }
}
