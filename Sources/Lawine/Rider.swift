import simd
import Foundation

struct Controls {
    var steer: Float = 0      // -1 links, +1 rechts
    var pitch: Float = 0      // +1 vorwärts (Hocke / Frontflip), -1 zurück (Bremse / Backflip)
    var jump = false
    var boost = false
    var grab = 0              // 0 = keiner, 1...4
    var uber = false
}
enum Mode { case ground, air, rail, crash }
enum GameEvent { case jump(Float), land(Float), sketchy, crash, clang, scrape(Float), trick(String, Int), bank(Int), railOn, uberReady, letter(Int), avalanche, bigAir, perfect, burn, splash, shortcut, slideStart, buried, escaped, boing, thunder(Float), cart, whale, rocket(Float), boom(Float, Bool), fans(Float) }

/// Griffe: 1-4 mit einer Taste, 5-10 mit zwei Tasten gleichzeitig
let grabNames = ["", "Indy", "Melon", "Nose Grab", "Tail Grab", "Mute", "Stalefish", "Crail", "Seatbelt", "Truck Driver", "Rocket Air"]
let grabBase = [0, 250, 250, 350, 350, 500, 600, 700, 700, 900, 800]
/// Tasten je Griff: 1 = J/R1, 2 = K/L1, 4 = L/L2, 8 = I/R2
let grabKeys = [0, 1, 2, 4, 8, 6, 9, 5, 10, 3, 12]
func grabFor(_ mask: Int) -> Int {
    if let g = grabKeys.firstIndex(of: mask) { return g }
    for m in [3, 12, 6, 9, 5, 10] where mask & m == m { return grabKeys.firstIndex(of: m)! }      // drei Tasten: ein passendes Paar
    return 0
}
var uberNames: [String] { ["", "PROPELLER", tr("SUPERFLUG", "SUPERFLIGHT"), tr("UMLAUFBAHN", "ORBIT"), tr("LUFTLÄUFER", "AIRWALKER")] }
let uberWord = Array("LAWINE")

final class Rider {
    static let g: Float = 14, comboTime: Float = 2.6
    /// Stilbonus: Drehungen kurz vor der Landung sind riskant und zählen extra
    var style: Float = 0
    /// Schwebezeit: am Scheitelpunkt zieht die Schwerkraft schwächer
    static func airG(_ vy: Float) -> Float { 12.2 + 4.6 * smooth(2, 14, abs(vy)) }
    var course: Course

    var pos = V3(), prevPos = V3(), vel = V3()
    private var prevQ = Quat(ix: 0, iy: 0, iz: 0, r: 1), snap = V3(), snapT: Float = 1
    /// Gezeigte Lage zwischen zwei Rechenschritten; auf eine Stange gleitet die Figur weich, statt zu springen
    func shown(_ al: Float) -> V3 { let u = 1 - smooth(0, 0.2, snapT); return simd_mix(prevPos, pos, V3(repeating: al)) + snap * u }
    func shownQ(_ al: Float) -> Quat { simd_slerp(prevQ, q, al) }
    var heading: Float = 0
    var q = Quat(ix: 0, iy: 0, iz: 0, r: 1)
    var normal = UP
    var mode = Mode.ground
    var switchStance = false
    /// Vorspannung: beim Aufladen gelenkte Richtung wird zu Startdrehung
    var ice: Float = 0, iceOn = true
    var prewind: Float = 0, freeBoost: Float = 0
    var steerS: Float = 0, charge: Float = 0, slip: Float = 0
    var tuck: Float = 0, boosting = false, wobble: Float = 0
    // Luft
    var airTime: Float = 0, tti: Float = 1, spinRate: Float = 0, flipRate: Float = 0
    var spinAcc: Float = 0, flipAcc: Float = 0
    var grab = 0, grabTimes = [Float](repeating: 0, count: 11), grabSeen = Set<Int>(), grabBlend: Float = 0
    var uber = 0, uberT: Float = 0, uberBlend: Float = 0, uberReleasing = false, ubersDone: [Int] = []
    var airBlend: Float = 0
    private var launchYaw: Float = 0
    // Rail
    private var rail = -1, railS: Float = 0, railV: Float = 0, railTime: Float = 0, railCooldown: Float = 0
    var railYaw: Float = 0
    var crashT: Float = 0
    private var crashSpin = V3()
    private var jumpHeld = false, prewindHeld: Float = 0
    // Punkte
    var score = 0, comboPts = 0, comboCount = 0, comboTimer: Float = 0
    var meter: Float = 0.25, uberReady = false, letters = 0
    var perfects = 0
    private var perfectNow = false
    var crashes = 0, bestAir: Float = 0, tricksLanded = 0
    var events: [GameEvent] = []

    /// 0 = Piste, 1 = Tiefschnee
    private(set) var powder: Float = 0, wet: Float = 0
    var speed: Float { simd_length(vel) }
    var d: Float { -pos.z }
    var avalanche: Bool { letters >= uberWord.count }

    init(course: Course) { self.course = course; reset() }

    func reset() {
        place(d: 6, speed: 0)
        score = 0; comboPts = 0; comboCount = 0; meter = 0.25; uberReady = false; letters = 0
        crashes = 0; perfects = 0; freeBoost = 0; bestAir = 0; tricksLanded = 0; switchStance = false; events = []
    }
    /// Nächste Etappe: neue Strecke, aber Punkte, Boost und Tempo bleiben
    func enter(_ c: Course) {
        let v = clamp(speed, 12, 32); bankCombo(); course = c; letters = 0; switchStance = false; lastCrash = -999; stuck = 0
        place(d: 8, speed: v)
    }
    func place(d: Float, speed: Float) {
        let x = course.center(d)
        pos = V3(x, course.terrain(x, d), -d); prevPos = pos
        heading = course.heading(d)
        normal = course.normal(x, d, kicker: -1)
        let f = yawDir(heading)
        vel = safeNorm(f - normal * simd_dot(f, normal), f) * speed
        mode = .ground; charge = 0; jumpHeld = false; grab = 0; uber = 0; uberBlend = 0; wobble = 0
        railCooldown = 0; steerS = 0
        clearOfRails(); pos.y = course.terrain(pos.x, d); prevPos = pos
        q = groundQuat()
    }
    private func groundQuat() -> Quat {
        basisQuat(forward: yawDir(heading + (switchStance ? .pi : 0)), up: normal)
    }

    /// Bewegung in der gebogenen Welt: die Strecke dreht sich unter dem Fahrer weg. follow < 1: im Flug zieht es ihn mit in die Kurve
    private func move(_ dt: Float, _ follow: Float = 1) {
        let sp = speed; if sp > 57 { let over: Float = (sp - 57) / sp, f: Float = 1 - over * min(1, 3 * dt); vel *= f }      // Ausreißer über 205 km/h einfangen
        let k = course.path.kappa(d); guard k != 0 else { pos += vel * dt; return }
        let fwd = -vel.z * dt / max(course.pinch, 1 - k * pos.x)
        pos.x += vel.x * dt; pos.y += vel.y * dt; pos.z -= fwd; rotate(-k * fwd * follow)
    }
    private func rotate(_ a: Float) {
        let r = Quat(angle: -a, axis: UP); heading += a; launchYaw += a; vel = r.act(vel); q = simd_normalize(r * q); prevQ = simd_normalize(r * prevQ); snap = r.act(snap); normal = r.act(normal)
    }
    /// Wechsel auf einen anderen Streckenteil (Querfeldein zwischen zwei Kehren)
    private(set) var warp = (n: 0, from: Float(0), to: Float(0), turn: Float(0))
    private var stuck: Float = 0, lastCrash: Float = -999
    private func crossOver(_ dt: Float) {
        let s: Float = pos.x < 0 ? -1 : 1, L = course.path.lim(d, s)
        guard L < Path.far, abs(pos.x) > L else { return }
        if course.flow {      // das Gelände ist hier eine einzige Fläche: ein Stück über die Grenze, dann genau an derselben Stelle weiter, ohne Hin und Her
            guard abs(pos.x) > L + 0.6 else { return }
            let was = d, here = course.path.bend(pos), w = course.path.unbend(here, near: course.path.mate(d, s)), back = course.path.bend(V3(w.x, 0, -w.d))
            guard abs(w.d - was) > 3, abs(w.x) < course.path.lim(w.d, w.x) + 0.3, simd_length(V2(back.x - here.x, back.z - here.z)) < 0.15 else { if abs(pos.x) > L + 4 { pos.x -= s * min(abs(pos.x) - L - 4, 10 * dt) }; return }
            let a = course.path.theta(was) - course.path.theta(w.d); pos = V3(w.x, pos.y, -w.d); rotate(a); prevPos = pos - vel * dt
            warp = (warp.n + 1, was, w.d, warp.turn + a); if w.d - was > 70 { events.append(.shortcut) }
            return
        }
        let was = d, w = course.path.unbend(course.path.bend(pos), near: course.path.mate(d, s))
        guard abs(w.d - was) > 12 else { pos.x = s * max(L - 0.2, abs(pos.x) - 22 * dt); return }      // Rand rückt näher: gleiten statt springen
        let L2 = course.path.lim(w.d, w.x) - 0.3, a = course.path.theta(was) - course.path.theta(w.d)
        pos = V3(clamp(w.x, -L2, L2), pos.y, -w.d); rotate(a); prevPos = pos - vel * dt
        if mode == .ground { pos.y = course.terrain(pos.x, d) }
        warp = (warp.n + 1, was, w.d, warp.turn + a); if w.d - was > 70 { events.append(.shortcut) }
    }

    func step(_ dt: Float, _ c: Controls) {
        prevPos = pos; prevQ = q; snapT += dt
        steerS += (c.steer - steerS) * damp(9, dt)
        railCooldown = max(0, railCooldown - dt); scrapeT -= dt
        wobble = max(0, wobble - dt * 1.6)
        boosting = false
        switch mode {
        case .ground: ground(dt, c)
        case .air: air(dt, c)
        case .rail: grind(dt, c)
        case .crash: tumble(dt)
        }
        // Schanzen sind massiv: seitlich prallt man ab und gleitet an der Wand entlang
        if mode != .rail, let w = course.kickerWall(pos) {
            pos.x = w.x
            let ch = course.heading(d), out = V3(cos(ch), 0, sin(ch)) * w.side, vn = simd_dot(vel, out)
            if vn < 0 { vel -= out * vn * 1.15; if vn < -4 && mode == .ground { wobble = 0.5; events.append(.land(min(-vn, 8))) } }
            if mode == .ground { heading = ch + clamp(wrapAngle(heading - ch), -0.1, 0.1) }
        }
        // Höhle: Wände leiten ab, die Decke bremst nur nach oben
        if mode != .rail, course.nearCave(d, 0), !course.onRoof(pos.x, d, pos.y) {
            let cx = course.center(d), o = pos.x - cx, lim = course.caveR(d) - 0.9
            if abs(o) > lim && abs(o) < lim + 3 {
                let s: Float = o < 0 ? -1 : 1, ch = course.heading(d), out = V3(cos(ch), 0, sin(ch)) * s, vn = simd_dot(vel, out)
                pos.x = cx + s * lim
                if vn > 0 { vel -= out * vn * 1.2; if vn > 4 { events.append(.land(min(vn, 8))) } }
                if mode == .ground { heading = ch + clamp(wrapAngle(heading - ch), -0.12, 0.12) }
            }
            let top = course.ceiling(pos.x, d) - 1.9
            if mode == .air && pos.y > top && abs(o) < lim + 3 { pos.y = max(top, course.terrain(pos.x, d)); vel.y = min(vel.y, -1) }
        }
        if let w = course.track.rivers.first(where: { abs(d - $0.d) < 14 }), pos.y < course.waterY(w, pos.x) + 0.4 {      // Platsch: am anderen Ufer geht es weiter
            crashes += 1; comboPts = 0; comboCount = 0; events.append(.splash); place(d: w.d + 14, speed: 14); return
        }
        if let t = course.splash(pos) { crashes += 1; comboPts = 0; comboCount = 0; events.append(.splash); place(d: t, speed: 17); return }
        if mode != .crash, !course.carts.isEmpty, let k = course.cartHit(pos) {      // von der Lore gerammt
            let push: Float = course.cartX(k, course.time + 0.1) > course.cartX(k, course.time) ? 1 : -1
            vel = V3(push * 6, 5, vel.z * 0.35); crash()
        }
        if !course.jellies.isEmpty, mode == .ground || mode == .air && vel.y < 0, let j = course.jellyAt(pos.x, d), pos.y < course.terrain(pos.x, d) + 0.9 {
            if mode == .air { land(course.normal(pos.x, d, kicker: -1)) }
            if mode == .ground { vel.y += 8.5; pos.y += 0.95; course.jellyHit[j] = course.time; events.append(.boing); startAir() }
        }
        wet += ((mode == .ground ? course.wetAt(pos.x, d) : 0) - wet) * damp(20, dt)
        powder += ((mode == .ground && onSnow ? course.powderAt(pos.x, d) : 0) - powder) * damp(9, dt)
        if mode != .ground { ice *= exp(-10 * dt) }
        airBlend += ((mode == .air ? 1 : 0) - airBlend) * damp(9, dt)
        let grabbing = mode == .air && grab > 0 && uber == 0
        grabBlend += ((grabbing ? 1 : 0) - grabBlend) * damp(11, dt)
        uberBlend += ((uber > 0 && !uberReleasing ? 1 : 0) - uberBlend) * damp(12, dt)

        if mode != .rail { crossOver(dt) }
        if mode == .ground {
            comboTimer -= dt
            if comboTimer <= 0 && comboCount > 0 { bankCombo() }
        }
        freeBoost = max(0, freeBoost - dt)
        if avalanche { meter = 1; uberReady = true }
        if mode == .ground || mode == .air {
            // Lava: heiß! Wirft hoch und zurück zur Piste
            if mode == .ground && !course.lava.isEmpty && course.lavaAt(pos.x, d) > 0.6 {
                let s: Float = pos.x > course.center(d) ? -1 : 1
                vel.x = s * 7; vel.y = max(vel.y, 0) + 7.5; vel.z *= 0.85; events.append(.burn); startAir()
            }
            if let t = course.treeHit(pos) {
                let away = safeNorm(V3(pos.x - t.pos.x, 0, pos.z - t.pos.z), V3(1, 0, 0))
                vel = away * min(speed * 0.3, 7) + UP * 3
                pos += away * 0.4
                crash()
            } else {
                let t = course.offTrack(pos.x, d)
                if course.path.lim(d, pos.x) >= Path.far { worldEdge(t, dt) }
                // hängt man neben der Piste fest: erst anschieben, nur im Notfall zurücksetzen
                stuck = t > 6 && speed < 4 ? stuck + dt : max(0, stuck - dt * 0.4)
                if stuck > 5 { stuck = 0; if guided { place(d: d, speed: 12) } else if !resume() { place(d: d + 7, speed: 12) } } else if stuck > 1.5 && mode == .ground && !(course.flow && abs(steerS) > 0.2) { heading = course.heading(d); vel += yawDir(heading) * 14 * dt }
            }
        }
    }

    /// Computerfahrer werden nach einem Sturz neben der Piste zurückgesetzt, Menschen nicht
    var guided = false
    private var buried = false, tight = 0
    /// Nach mehreren Stürzen hintereinander: weiter an der nächsten freien Stelle, nicht zurück auf die Pistenmitte
    private func resume() -> Bool {
        var found: (x: Float, d: Float)? = nil
        search: for a in [Float(7), 3, 12, 18] {
            let e = d + a, m = course.center(e)
            if course.nearCave(e, 8) || course.nearRiver(e, 20) || course.strait(e, 10) != nil { continue }
            let room = max(course.path.lim(e, pos.x) - 4, 0), x0 = clamp(pos.x, -room, room), toward: Float = x0 > m ? -1 : 1
            for i in 0..<30 { let x = x0 + toward * (course.flow ? Float((i + 1) / 2) * (i % 2 == 0 ? 1 : -1) : Float(i)) * 1.5      // auf dem offenen Berg zählt die nächste freie Stelle
                if course.treeHit(V3(x, course.terrain(x, e), -e), 2.2) == nil { found = (x, e); break search } }
        }
        guard let (x, e) = found else { return false }
        place(d: e, speed: 12); pos.x = x; clearOfRails(); pos.y = course.terrain(pos.x, e); prevPos = pos; return true
    }
    private var onSnow = true
    /// Rand der Welt: kein Zurücksetzen. Je weiter man hinausfährt, desto stärker dreht einen der Hang
    /// in die Richtung, in der die Strecke weitergeht; das Tempo bleibt erhalten.
    static func edge(_ c: Course) -> Float { lerp(58, 105, c.track.open) }
    private func worldEdge(_ t: Float, _ dt: Float) {
        let limit = Self.edge(course), k = smooth(limit - 22, limit, t)
        if course.flow {      // offener Berg: nur das Hinausfahren wird gebremst, zurück zur Piste lenken geht immer
            guard t > limit - 16 else { return }
            let s: Float = pos.x > course.center(d) ? 1 : -1, ch = course.heading(d) - s * 0.25, g = smooth(limit - 16, limit + 10, t)
            let f = yawDir(ch), out = V3(-f.z, 0, f.x) * s, vn = simd_dot(vel, out), sp = speed
            if vn > 0 { vel -= out * vn * damp(7 * g, dt); if speed > 0.5 { vel *= min(sp / speed, 1.02) } }
            if mode == .ground { let turn = wrapAngle(heading - ch); if turn * s > 0 { heading = ch + turn * (1 - damp(3 * g, dt)) } }
            if mode == .ground && speed < 10 { vel += yawDir(heading) * 9 * dt }
            if t > limit + 12 { pos.x -= s * min((t - limit - 12) * 2, 8) * dt }
            return
        }
        // weit draußen bremsen Buckel nicht bis zum Stillstand: sanfter Schub entlang der Strecke
        let push = smooth(limit - 42, limit - 14, t)
        if mode == .ground && speed < 15 && push > 0 { vel += yawDir(course.heading(d)) * 15 * push * dt }
        guard k > 0 else { return }
        let s: Float = pos.x > course.center(d) ? 1 : -1, ch = course.heading(d) - s * 0.10 * k      // leicht zurück zur Piste
        let f = yawDir(ch), out = V3(-f.z, 0, f.x) * s, vn = simd_dot(vel, out)
        if vn > 0 {
            let sp = speed; vel -= out * vn * min(1, damp(lerp(1, 14, k), dt))
            if speed > 0.5 { vel *= min(sp / speed, 1.02) }
        }
        let turn = wrapAngle(heading - ch)
        if mode == .ground && (turn * s > 0 || k > 0.9) { heading = ch + turn * (1 - damp(lerp(0.8, 9, k), dt)) }
        if t > limit { pos.x -= s * min((t - limit) * 4, 14) * dt }
    }
    // MARK: Boden
    private func ground(_ dt: Float, _ c: Controls) {
        if c.jump { charge = min(1, charge + dt / 0.6); prewind += (c.steer - prewind) * damp(3.5, dt) } else { prewind = 0 }
        let release = jumpHeld && !c.jump
        if release { prewind = prewindHeld }; prewindHeld = prewind
        jumpHeld = c.jump
        let sp0 = speed
        heading += steerS * (2.1 - 1.0 * min(sp0 / 42, 1)) * (charge > 0 ? 0.45 : 1) * dt
        tuck += ((c.pitch > 0.3 ? 1 : 0) - tuck) * damp(6, dt)

        let g3 = V3(0, -Self.g, 0)
        let hd = yawDir(heading)
        let f = safeNorm(hd - normal * simd_dot(hd, normal), hd)
        vel -= normal * simd_dot(vel, normal)
        var sp = speed
        let vd = safeNorm(vel, f)
        let align = simd_dot(vd, f)
        slip = sp > 2 ? 1 - align : 0
        // Eis: weniger Halt, kaum Reibung, zusätzlicher Schub
        ice += ((iceOn ? course.iceAt(pos.x, d) : 0) - ice) * damp(14, dt)
        let nd = align > -0.2 ? safeNorm(vd + (f - vd) * damp(lerp(3.6, 2.1, ice), dt), f) : vd
        sp -= sp * min(slip, 1) * 0.9 * dt
        sp -= ((tuck > 0.5 ? 0.0032 : 0.0040) * (1 - 0.45 * ice) * (1 + 0.10 * powder) * (course.flow ? 0.78 : 1) * sp * sp + 0.3) * dt
        if sp < 50 { sp += 5.5 * ice * dt }
        if sp > 44 { sp -= (sp - 44) * 1.1 * dt }        // weiche Obergrenze um 170 km/h
        if c.pitch < -0.3 { sp -= 11 * dt }
        sp = max(sp, 0)
        vel = nd * sp
        // Schwerkraft wirkt vor allem entlang des Boards; quer hält die Kante
        let gt = g3 - normal * simd_dot(g3, normal)
        let along = f * simd_dot(gt, f)
        vel += (along + (gt - along) * 0.35) * dt
        if sp < 6 && c.pitch > -0.3 { vel += f * 5 * dt }
        if c.boost && meter > 0 {
            boosting = true
            if sp < 44 { vel += f * 9 * dt }
            if !avalanche && freeBoost <= 0 {
                meter = max(0, meter - dt * 0.16)
                if meter < 0.3 { uberReady = false }
            }
        }
        if release { doJump(); return }

        move(dt)
        let gr = course.ground(pos.x, d, pos.y)
        onSnow = gr.kicker == -1
        if gr.kicker == -3 {      // Brückengeländer
            let c = course.center(d), lim = course.deckHalf(d) - 0.5, o = pos.x - c
            if abs(o) > lim { pos.x = c + (o < 0 ? -lim : lim); let ch = course.heading(d), out = V3(cos(ch), 0, sin(ch)) * (o < 0 ? -1 : 1), vn = simd_dot(vel, out); if vn > 0 { vel -= out * vn * 1.2 }; heading = ch + clamp(wrapAngle(heading - ch), -0.1, 0.1) }
        }
        let n = course.normal(pos.x, d, kicker: gr.kicker)
        let gap = pos.y - gr.h
        // Abheben, wenn der Boden schneller wegfällt, als Schwerkraft + Anpressen erlauben
        // am offenen Berg klebt das Board über kleine Wellen hinweg, sonst hüpft die Figur ständig; Rampen und selbst abspringen bleiben
        let smoothRide = course.flow && charge <= 0.05 && course.mounds(pos.x, d) < 0.05 && course.mounds(pos.x, d - 2) < 0.05
        if gap > (smoothRide ? 0.3 : 0.12) || simd_dot(vel, n) > (Self.g * n.y + (smoothRide ? 34 : 12)) * dt {
            if charge > 0.05 { doJump() } else { startAir() }
            if course.flow { tryRail() }      // auch im Moment des Abhebens darf keine Stange durchrutschen
            return
        }
        pos.y = gr.h
        let before = speed
        vel -= n * simd_dot(vel, n)
        vel = safeNorm(vel, f) * lerp(speed, before, 0.8)     // Kompressionen kosten kaum Tempo
        normal = safeNorm(normal + (n - normal) * damp(30, dt), n)
        let lean = Quat(angle: wobble * sin(wobble * 26) * 0.35, axis: V3(0, 0, 1))
        q = simd_slerp(q, groundQuat() * lean, damp(22, dt))
        tryRail()
    }
    private func doJump() {
        let p = 4.2 + 6.3 * charge
        vel += safeNorm(normal + UP, UP) * p
        events.append(.jump(charge))
        let wind = prewind * (0.4 + 0.6 * charge)
        startAir(); hopped = true
        spinRate = wind * 9.5; prewind = 0; prewindHeld = 0
    }
    private func startAir() {
        mode = .air; airTime = 0; charge = 0; jumpHeld = false; hopped = false
        spinRate = 0; flipRate = 0; spinAcc = 0; flipAcc = 0
        grab = 0; grabTimes = [Float](repeating: 0, count: 11); uber = 0; uberT = 0; uberReleasing = false; ubersDone = []; style = 0
        launchYaw = yawOf(vel); slip = 0
        tti = timeToGround()
        if tti > 2 { events.append(.bigAir) }
    }
    private var hopped = false      // selbst abgesprungen, nicht nur über eine Kante gerollt
    private var landing = V2()
    func timeToGround() -> Float {
        var p = pos, v = vel, t: Float = 0
        let h: Float = 0.08; defer { landing = V2(p.x, -p.z) }
        while t < 9 {
            v.y -= Self.airG(v.y) * h; t += h
            let k = course.path.kappa(-p.z), fwd = -v.z * h / max(course.pinch, 1 - k * p.x)
            p += V3(v.x * h, v.y * h, -fwd)
            if k != 0 { let a = k * fwd * 0.3, c = cos(a), s = sin(a); v = V3(v.x * c + v.z * s, v.y, v.z * c - v.x * s) }
            if p.y <= (course.onRoof(p.x, -p.z, p.y) ? course.roofY(p.x, -p.z) : course.deck(p.x, -p.z) ?? course.terrain(p.x, -p.z)) { return t }
        }
        return t
    }

    // MARK: Luft
    private func air(_ dt: Float, _ c: Controls) {
        airTime += dt
        vel.y -= Self.airG(vel.y) * dt
        vel.x += course.wind(course.time) * dt
        move(dt, 0.3)
        tti = timeToGround()
        // Flugbahn sanft so biegen, dass die Landung auf der Piste liegt
        if airTime > 0.2 && tti > 0.15 {
            let lx = landing.x, ld = landing.y
            var c = course.center(ld), w = course.halfW(ld) - 4
            if let a = course.altCenter(ld), abs(lx - a) < abs(lx - c) { c = a; w = 3.5 }
            if course.nearRiver(ld, 14) { w = course.deckHalf(ld) - 1.5 }
            let off = course.path.lim(ld, lx) < Path.far && abs(lx - c) > w + 24 || course.flow && abs(lx - c) > w && course.cutZone(lx, ld)      // Absicht: hinüber zur nächsten Kehre
            let miss = off ? 0 : lx - clamp(lx, c - w, c + w)
            let lim: Float = course.flow ? (abs(miss) > 3 ? 30 : 14) : abs(miss) > 6 ? 17 : 9            // weit daneben: kräftiger zurückholen
            vel.x -= clamp(miss / max(tti, 0.4) * 1.6, -lim, lim) * dt
        }

        let ctl: Float = airTime > 0.08 ? 1 : 0
        // Vorgespannte Drehung ist schneller und baut sich nur langsam ab
        let fast = abs(spinRate) > 7.0 && c.steer * spinRate > 0
        spinRate += (c.steer * 7.0 * ctl - spinRate) * damp(c.steer == 0 ? 5 : fast ? 0.6 : 7, dt)
        flipRate += (c.pitch * 5.8 * ctl - flipRate) * damp(c.pitch == 0 ? 6 : 7, dt)
        spinAcc += spinRate * dt; flipAcc += flipRate * dt
        // Salto um die Querachse der Flugrichtung, Drehung um die Körperachse
        let right = simd_cross(yawDir(launchYaw), UP)
        q = simd_normalize(Quat(angle: -flipRate * dt, axis: right) * q * Quat(angle: -spinRate * dt, axis: UP))

        if tti < 0.95 && tti > 0.12 && airTime > 0.8 { style += max(0, abs(spinRate) - 2.5) * dt * 130 + max(0, abs(flipRate) - 2) * dt * 190 }
        // Landehilfe
        let up = q.act(UP)
        let n = course.normal(pos.x, d, kicker: -1)
        let target = simd_normalize(simd_mix(UP, n, V3(repeating: smooth(1.2, 0.2, tti))))
        let cosA = clamp(simd_dot(up, target), -1, 1)
        if abs(c.pitch) < 0.15 && (cosA > 0 || tti < 0.6) {
            let ang = acos(cosA)
            let ax = simd_cross(up, target)
            if ang > 0.001 && simd_length(ax) > 1e-4 {
                q = simd_normalize(Quat(angle: min(ang, (cosA > 0 ? 3.6 : 2.2) * dt), axis: simd_normalize(ax)) * q)
            }
        }
        if abs(c.steer) < 0.15 && tti < 0.4 {
            var dl = wrapAngle(yawOf(q.act(V3(0, 0, -1))) - yawOf(vel))
            if abs(dl) > .pi / 2 { dl = wrapAngle(dl - .pi) }
            q = simd_normalize(q * Quat(angle: clamp(dl, -4 * dt, 4 * dt), axis: UP))
        }

        // Grabs und Über-Tricks
        if uber > 0 {
            uberT += dt
            let held = c.uber || (c.grab == uber)
            if uberT > 0.75 && !held && !uberReleasing { uberReleasing = true; ubersDone.append(uber) }
            if uberReleasing && uberBlend < 0.12 { uber = 0; uberReleasing = false }
        } else if c.uber && uberReady && airTime > 0.12 {
            uber = c.grab > 0 ? (c.grab - 1) % 4 + 1 : 1 + (tricksLanded + ubersDone.count) % 4
            uberT = 0; uberReleasing = false; grab = 0
        } else {
            grab = c.grab
            if grab > 0 { grabTimes[grab] += dt }
        }

        let gr = course.ground(pos.x, d, pos.y)
        if pos.y <= gr.h { pos.y = gr.h; land(course.normal(pos.x, d, kicker: gr.kicker)); if mode == .ground && course.flow { tryRail() }; return }
        tryRail()
    }

    private func land(_ n: V3) {
        let up = q.act(UP)
        let impact = max(0, -simd_dot(vel, n))      // nie negativ: man kann den Hang auch im Steigen berühren
        bestAir = max(bestAir, airTime)
        let uberFail = uber > 0 && !uberReleasing && uberT < 0.75
        if simd_dot(up, n) < 0.3 || uberFail {
            vel -= n * simd_dot(vel, n)
            crash(); return
        }
        if uber > 0 && !uberReleasing { ubersDone.append(uber) }
        vel -= n * simd_dot(vel, n)
        normal = n
        let vy = yawOf(vel)
        var dl = wrapAngle(yawOf(q.act(V3(0, 0, -1))) - vy)
        switchStance = abs(dl) > .pi / 2
        if switchStance { dl = wrapAngle(dl - .pi) }
        heading = vy + clamp(dl, -0.45, 0.45)
        mode = .ground; uber = 0; grab = 0
        if abs(dl) > 0.95 && airTime > 0.5 {
            vel *= 0.72; wobble = 1; events.append(.sketchy)
        } else if airTime > 0.35 {
            events.append(.land(impact))
            // Sauber in Fahrtrichtung und passend zum Hang gelandet: Tempobonus
            if airTime > 1.0 && abs(dl) < 0.22 && simd_dot(up, n) > 0.95 && (abs(spinAcc) > 2.8 || abs(flipAcc) > 5) {
                vel += safeNorm(vel, yawDir(heading)) * 3.5; perfects += 1; perfectNow = true; events.append(.perfect)
            }
        }
        scoreAir()
    }

    private func scoreAir() {
        defer { perfectNow = false }
        guard airTime > 0.35 else { return }
        var names: [String] = [], pts = 0
        let flips = Int((abs(flipAcc) / (2 * .pi)) + 0.35)
        let spins = Int((abs(spinAcc) / .pi) + 0.3) * 180
        for u in ubersDone {
            names.append(uberNames[u]); pts += 3500
            if letters < uberWord.count {
                letters += 1; events.append(.letter(letters))
                if avalanche { events.append(.avalanche) }
            }
        }
        if flips > 0 {
            names.append((flips > 1 ? "\(flips)× " : "") + (flipAcc > 0 ? "Frontflip" : "Backflip"))
            pts += 900 * flips * flips
        }
        if spins >= 180 { names.append("\(spins)"); pts += spins * 2 + (spins / 360) * (spins / 360) * 250 }
        let held = heldGrabs
        names += held.map { grabNames[$0] }; pts += grabPoints; grabSeen.formUnion(held)
        if names.isEmpty {
            guard airTime > 1.4 else { return }
            names = ["Big Air"]; pts = Int(airTime * 150)
        }
        if style > 60 { pts += Int(style) }
        if perfectNow { pts += pts / 4 }
        if !ubersDone.isEmpty { freeBoost = 5; meter = 1 }     // gelandeter Über-Trick: kurz endloser Boost
        call = ubersDone.suffix(1).map { "u\($0)" }
        if let g = held.max(by: { grabBase[$0] < grabBase[$1] }) { call.append("g\(g)") }
        if flips > 0 { call.append((flipAcc > 0 ? "f" : "b") + "\(min(flips, 3))") }
        if spins >= 360 { call.append(spins > 2160 ? "insane" : "s\(spins)") }
        if call.isEmpty && names == ["Big Air"] { call = ["bigair"] }
        call = Array(call.prefix(2))
        if !ubersDone.isEmpty { call.append(avalanche ? "endless" : "boost") } else if perfectNow { call.append("perfect") }
        add(names.joined(separator: " + "), pts / 10 * 10)
    }
    static let newGrab = 400
    /// Ansage zum letzten Trick: höchstens zwei Namen, dazu Boost oder Perfect
    private(set) var call: [String] = []
    var heldGrabs: [Int] { (1...10).filter { grabTimes[$0] > 0.25 } }
    /// Grundwert + Haltezeit + Bonus für jeden im Rennen neuen Griff; jeder weitere Griff im selben Sprung +50 % auf alles
    var grabPoints: Int {
        let h = heldGrabs
        let sum = h.reduce(0) { $0 + grabBase[$1] + Int(grabTimes[$1] * 500) + (grabSeen.contains($1) ? 0 : Self.newGrab) }
        return sum * (1 + max(h.count, 1)) / 2
    }
    /// Punktestand des laufenden Flugs für die Live-Anzeige
    var airPoints: Int {
        var p = Float(ubersDone.count) * 3500 + (uber > 0 ? min(uberT / 0.75, 1) * 3500 : 0) + style
        let f = abs(flipAcc) / (2 * .pi), s = abs(spinAcc) / .pi * 180
        p += 900 * f * max(f, 1) + s * 2 + (s / 360) * (s / 360) * 250
        p += Float(grabPoints)
        return Int(p) / 10 * 10
    }
    private func add(_ name: String, _ pts: Int) {
        comboPts += pts; comboCount += 1; comboTimer = Self.comboTime; tricksLanded += 1
        events.append(.trick(name, pts))
        meter = min(1, meter + Float(pts) / 6500)
        if meter >= 1 && !uberReady { uberReady = true; events.append(.uberReady) }
    }
    var multiplier: Int { min(max(comboCount, 1), 8) }
    func bankCombo() {
        guard comboCount > 0 else { return }
        let t = comboPts * multiplier
        score += t; events.append(.bank(t)); comboPts = 0; comboCount = 0
    }

    // MARK: Rail
    /// Aufs Rail kommt man nur gerade über den ansteigenden Anfang oder mit einem Sprung von oben.
    /// Wer es sonst berührt, stürzt.
    static let railRamp: Float = 8
    /// Probefahrt: kommt man in jedem üblichen Tempo geradeaus auf die Stange?
    static func reaches(_ r: Rail, _ c: Course) -> Bool {
        let t = r.pts[1] - r.pts[0], h = atan2(t.x, -t.z), d = r.d0 - 3
        return [Float(13), 20, 28].allSatisfy { v in
            let p = Rider(course: c); p.place(d: d, speed: v); p.pos.x = r.pts[0].x - t.x; p.pos.y = c.ground(p.pos.x, d, c.terrain(p.pos.x, d)).h
            p.prevPos = p.pos; p.heading = h; p.vel = yawDir(h) * v
            for _ in 0..<240 { p.step(1 / 240, Controls()); if p.mode == .rail { return true }; if p.mode == .crash || p.d > r.d0 + railRamp + 2 { return false } }
            return false
        }
    }
    private func tryRail() {
        guard railCooldown <= 0 else { return }
        for (i, r) in course.rails.enumerated() where d >= r.d0 && d < r.d1 {
            let k = Int((d - r.d0) / 3)
            guard k + 1 < r.pts.count else { continue }
            let a = r.pts[k], b = r.pts[k + 1]
            let t = clamp((d + a.z) / 3, 0, 1)
            let p = a + (b - a) * t, dir = simd_normalize(b - a)
            let dy = pos.y - p.y
            let off = pos.x - p.x
            guard abs(off) < 1.25 + r.r, dy < 0.35, dy > -2 else { continue }
            let flat = safeNorm(V3(vel.x, 0, vel.z), dir), along = simd_dot(flat, safeNorm(V3(dir.x, 0, dir.z), dir))
            var on = speed > 5 && d < r.d1 - 3
            let ramp = d - r.d0 < Self.railRamp && along > 0.9 && abs(off) < 0.7 + r.r && dy > -1.15      // auch, wenn man kurz davor abhebt
            if mode == .ground || ramp && vel.y < dir.y * speed + 3 && q.act(UP).y >= 0.25 && uber == 0 { on = on && ramp }
            else {
                let own = hopped || airTime > 0.4      // über eine Bodenwelle gerollt ist kein Sprung aufs Rail
                on = on && along > 0.7 && dy > (own ? -0.45 : course.flow ? 0 : -0.1) && abs(off) < (own ? 1.25 : 0.5) + r.r && vel.y < dir.y * speed + 3 && q.act(UP).y >= 0.25 && !(uber > 0 && uberT < 0.75) }
            if !on {
                let hop = hopped && mode == .air && airTime < 0.35 && !(r.log && dy < -0.7)      // gerade abgesprungen: zählt als Sprung aufs Rail
                if !hop && abs(off) < r.r + 0.32 && dy < (mode == .air ? (r.log || course.flow ? 0.04 : -0.12) : 0.1) { hitRail(off, prevPos.x - p.x - (course.flow ? dir.x / dir.z * (prevPos.z - pos.z) : 0), dir, r.r, r.guide); return }
                continue
            }
            if mode == .air {
                if uber > 0 && !uberReleasing { ubersDone.append(uber) }
                scoreAir()
            }
            rail = i; railS = Float(k) + t; railV = max(speed * 0.99, 12); railTime = 0
            var y = wrapAngle(yawOf(q.act(V3(0, 0, -1))) - yawOf(dir))
            switchStance = abs(y) > .pi / 2
            if switchStance { y = wrapAngle(y - .pi) }
            railYaw = y; mode = .rail; uber = 0; grab = 0; charge = 0; jumpHeld = false
            snap = pos - p; snapT = 0; prevPos = p; pos = p; events.append(.railOn)
            return
        }
    }
    /// Seitlich gegen die Stange: wer sie nur streift, wird wie von einer Leitplanke abgelenkt;
    /// wer schnell und quer dagegenfährt, stürzt.
    static let railCrash: (speed: Float, sine: Float) = (7, 0.24)
    private var scrapeT: Float = 0
    private func hitRail(_ off: Float, _ before: Float, _ dir: V3, _ rad: Float, _ guide: Bool = false) {
        let s: Float = (abs(before) > 0.02 ? before : off) < 0 ? -1 : 1
        let f = safeNorm(V3(dir.x, 0, dir.z), dir), out = V3(-f.z, 0, f.x) * s, into = -simd_dot(vel, out)
        let behind = course.flow && abs(course.offTrack(pos.x, d) - course.fenceT) < 2.5 && (s > 0) == (pos.x > course.center(d))      // von außen an eine Pfeilwand: nur abgeleitet
        if !behind && !guide && into > Self.railCrash.speed && into > Self.railCrash.sine * speed {
            vel.x = s * max(3, abs(vel.x) * 0.5); vel.z *= 0.75; pos.x += s * 0.25
            events.append(.clang); crash(); return
        }
        pos.x += s * (rad + 0.34) - off
        if into > 0 { vel += out * into * 1.25; vel -= f * min(into * 0.25, 1.5) }
        if mode == .ground { let rh = yawOf(f), away = wrapAngle(heading - rh) * s; heading = rh + s * clamp(away, 0.03, 0.6) }
        if scrapeT <= 0 && into > 0.6 { events.append(.scrape(min(into, 8))); wobble = min(0.2 + into * 0.05, 0.5) }
        scrapeT = 0.22
    }
    /// nächste freie Stelle neben einem Rail, damit man nach dem Sturz nicht gleich wieder dranhängt
    private func clearOfRails() {
        for r in course.rails where d > r.d0 - 3 && d < r.d1 + 2 {
            let k = min(max(Int((d - r.d0) / 3), 0), r.pts.count - 1), off = pos.x - r.pts[k].x, need = 2.4 + r.r
            if abs(off) < need { pos.x = r.pts[k].x + (off < 0 ? -need : need) }
        }
    }
    private func grind(_ dt: Float, _ c: Controls) {
        let r = course.rails[rail]
        railTime += dt
        let k = min(Int(railS), r.pts.count - 2)
        let seg = r.pts[k + 1] - r.pts[k], len = simd_length(seg), dir = seg / len
        railV += (-Self.g * dir.y - 0.0025 * railV * railV) * dt
        if c.boost && meter > 0 && railV < 44 { railV += 8 * dt; boosting = true; if !avalanche && freeBoost <= 0 { meter = max(0, meter - dt * 0.16) } }
        railV = max(railV, 8)
        railS += railV * dt / len
        vel = dir * railV
        railYaw += (steerS * 1.45 - railYaw) * damp(6, dt)
        heading = yawOf(dir)
        normal = UP
        q = simd_slerp(q, basisQuat(forward: yawDir(heading + railYaw + (switchStance ? .pi : 0)),
                                    up: simd_normalize(simd_cross(simd_cross(dir, UP), dir))), damp(18, dt))
        comboTimer = Self.comboTime
        if c.jump { charge = min(1, charge + dt / 0.5) }
        let release = jumpHeld && !c.jump
        jumpHeld = c.jump
        let end = railS >= Float(r.pts.count - 1)
        if !end {
            let kk = Int(railS); pos = r.pts[kk] + (r.pts[kk + 1] - r.pts[kk]) * (railS - Float(kk))
        }
        if end || release {
            if railTime > 0.25 {
                call = [abs(railYaw) > 0.8 ? "slide" : "grind"]
                add(r.log ? "Log Slide" : r.wall ? "Wall Slide" : abs(railYaw) > 0.8 ? "Boardslide" : "50-50 Grind", 200 + Int(railTime * 600) / 10 * 10)
            }
            railCooldown = 0.45
            pos.y += 0.05
            if release || charge > 0.05 { doJump() } else { vel.y += 2.5; startAir() }
        }
    }

    // MARK: Sturz
    /// Von der Lawine erwischt
    func bury() { if mode != .crash { crash() }; buried = true; meter = 0; if !avalanche { uberReady = false } }
    private func crash() {
        if args.contains("--why") { print("WHY", Int(d), mode, "quer", Int(pos.x - course.center(d)), "t", Int(course.offTrack(pos.x, d)), "v", Int(speed), "luft", airTime, course.treeHit(pos) != nil ? "Baum/Fels" : "Stange/Landung", guided) }
        mode = .crash; crashT = 0; crashes += 1
        comboPts = 0; comboCount = 0; grab = 0; uber = 0; charge = 0
        if !avalanche { meter = max(0, meter - 0.25); if meter < 0.3 { uberReady = false } }
        vel = vel * 0.6 + UP * 3.5
        crashSpin = V3(-6, 2.5, 3)
        events.append(.crash)
    }
    private func tumble(_ dt: Float) {
        crashT += dt
        vel.y -= Self.g * dt
        move(dt)
        let gr = course.ground(pos.x, d, pos.y), h = (gr.kicker <= -2 ? gr.h : course.terrain(pos.x, d)) + 0.25
        if pos.y < h {
            pos.y = h
            let n = course.normal(pos.x, d, kicker: gr.kicker <= -2 ? gr.kicker : -1)
            let vn = simd_dot(vel, n)
            if vn < 0 { vel -= n * vn * 1.25 }
            vel *= exp(-1.5 * dt); crashSpin *= exp(-1.8 * dt)
        }
        let a = simd_length(crashSpin)
        if a > 0.01 { q = simd_normalize(q * Quat(angle: a * dt, axis: crashSpin / a)) }
        if crashT > 1.7 && (pos.y < h + 0.6 || crashT > 8) {
            let again = d - lastCrash < 60 && d >= lastCrash
            if buried || guided && course.offTrack(pos.x, d) > 0.5 { buried = false; place(d: d + 6, speed: 12); lastCrash = d } else if again && guided { place(d: d + 6, speed: 12); lastCrash = d } else if again && resume() { lastCrash = d; tight = 0 } else if again && tight > 4 { tight = 0; place(d: d + 7, speed: 12); lastCrash = d } else {
                // an Höhle, Fluss oder Meer ist daneben kein Platz zum Versetzen: an Ort und Stelle weiter
                tight = again ? tight + 1 : 0; lastCrash = d
                switchStance = false; mode = .ground
                clearOfRails(); pos.y = course.ground(pos.x, d, pos.y).h
                normal = course.normal(pos.x, d, kicker: gr.kicker <= -2 ? gr.kicker : -1)
                heading = course.heading(d)
                let f = yawDir(heading)
                vel = safeNorm(f - normal * simd_dot(f, normal), f) * max(10, min(speed, 16))
            }
            wobble = 0.5
        }
    }
}

/// Fährt selbst: für den Titelbildschirm und die Selbsttests.
struct Autopilot {
    mutating func forget() { choice = (0, -1); wait = 0; hit = 9; wasAir = false }
    static var force = 0          // nur für die Griff-Bilder
    var g = RNG(99), plan = 0, wasAir = false, useAlt = true, lane: Float = 0
    private var choice: (u: Float, rail: Int) = (0, -1), wait = 0, hit: Float = 9      // hit: Sekunden bis zum unvermeidbaren Kontakt
    /// Lenken mit Vorausschau: rechnet mehrere Linien rund zwei Sekunden voraus und nimmt die beste,
    /// die an allen Stangen vorbeiführt oder den Anfang einer Stange gerade trifft.
    private mutating func steer(_ r: Rider, tx: Float, look: Float, alt: Bool) -> Float {
        let co = r.course, d = r.d, v = max(r.speed, 6), rate: Float = 2.1 - min(v / 42, 1)
        func law(_ x: Float, _ h: Float, _ to: Float, _ dist: Float, _ kap: Float) -> Float { clamp(wrapAngle(atan2(to - x, dist) - h) * 3.5 + kap * v / rate, -1, 1) }
        let near = co.rails.indices.filter { co.rails[$0].d1 > d - 1 && co.rails[$0].d0 < d + 95 }
        if near.isEmpty { choice = (0, -1); wait = 0; hit = 9; return law(r.pos.x, r.heading, tx, look - d, co.path.kappa(d + 4)) }
        func rx(_ i: Int, _ e: Float) -> Float {
            let q = co.rails[i], f = clamp((e - q.d0) / 3, 0, Float(q.pts.count) - 1.01), n = Int(f), a = q.pts[n].x
            return a + (q.pts[n + 1].x - a) * (f - Float(n))
        }
        if choice.rail >= 0 && co.rails[choice.rail].d0 < d - Rider.railRamp { choice = (0, -1); wait = 0 }
        if wait <= 0 {
            wait = 12
            var line = [Float](), kap = [Float](), i: Float = 0
            while i < 150 { let e = d + i; line.append((alt ? co.altCenter(e) : nil) ?? co.center(e)); kap.append(co.path.kappa(e)); i += 3 }
            func base(_ e: Float) -> Float { let f = clamp((e - d) / 3, 0, Float(line.count) - 1.01), n = Int(f); return line[n] + (line[n + 1] - line[n]) * (f - Float(n)) }
            let u0 = tx - base(look), ahead = 10 + v * 0.55, dt: Float = 0.05
            /// Kosten einer Linie: Zusammenstoß zählt am meisten, dann knapper Abstand, dann Abweichung
            var crashAt: Float = 9
            func cost(_ u: Float, _ goal: Int) -> Float {
                crashAt = 9
                var x = r.pos.x, h = r.heading, a = atan2(r.vel.x, max(-r.vel.z, 1)), st = r.steerS, e = d, t: Float = 0, bad: Float = goal >= 0 ? 0 : abs(u - u0) * 0.35
                while t < 2.1 {
                    let kp = kap[min(Int((e - d) / 3), kap.count - 1)]
                    let to: Float, dist: Float
                    if goal >= 0 { let g0 = co.rails[goal].d0; dist = max(min(ahead, g0 + 5 - e), 9); to = rx(goal, e + dist) } else { dist = ahead; to = base(e + dist) + u }
                    st += (law(x, h, to, dist, kp) - st) * 9 * dt
                    h += (st * rate - kp * v) * dt; a += ((h - a) * 3.6 - kp * v) * dt
                    let step = v * cos(a) * dt, x0 = x; x += v * sin(a) * dt; e += step; t += dt
                    for q in near where e > co.rails[q].d0 && e - step < co.rails[q].d1 {
                        let R = co.rails[q], p = rx(q, e), o = x - p, o0 = x0 - rx(q, e - step), slope = (rx(q, e + 1.5) - rx(q, e - 1.5)) / 3
                        let ramp = e - R.d0 < Rider.railRamp - 2 && abs(o) < 0.45 + R.r && abs(tan(a) - slope) < 0.3
                        if ramp && (q == goal || goal < 0) { return bad + (q == goal ? -2.5 : 1) }
                        let gap = abs(o) - R.r - 0.32
                        if gap < 0 || o * o0 < 0 && e - step > R.d0 { crashAt = t; return bad + 60 - t * 15 }
                        if gap < 1 { bad += (1 - gap) * 0.5 }
                    }
                }
                return bad + (goal >= 0 ? 8 : 0)
            }
            var best = Float.infinity
            for o in [Float(0), 1.2, -1.2, 2.5, -2.5, 4, -4, 6, -6, 9, -9, 13, -13] { let k = cost(u0 + o, -1); if k < best - 0.01 { best = k; choice = (o, -1); hit = crashAt } }
            for q in near where co.rails[q].d0 > d + 1 && co.rails[q].d0 < d + 70 { let k = cost(0, q); if k < best { best = k; choice = (0, q); hit = crashAt } }
        }
        wait -= 1; hit -= 1 / 240
        let kp = co.path.kappa(d + 4)
        if choice.rail >= 0 { let dist = max(min(10 + v * 0.55, co.rails[choice.rail].d0 + 5 - d), 9); return law(r.pos.x, r.heading, rx(choice.rail, d + dist), dist, kp) }
        return law(r.pos.x, r.heading, tx + choice.u, look - d, kp)
    }
    mutating func controls(_ r: Rider) -> Controls {
        var c = Controls()
        let d = r.d
        switch r.mode {
        case .ground:
            wasAir = false
            let look = d + 10 + r.speed * 0.55
            let sway = lane + (r.course.flow ? 9 * sin(look / 63 + lane) : 0)      // in den Rinnen von Wand zu Wand
            var tx = r.course.center(look) + sway
            // im Doppel-S abwechselnd ausfahren und quer durchschneiden
            let useAlt = r.course.ess(look).map { e in self.useAlt && Int((look - e.a) / (e.period / 2)) % 2 == 1 } ?? self.useAlt
            if useAlt, let a = r.course.altCenter(look) { tx = a }
            for k in r.course.kickers where k.d > d + 4 && k.d - k.len < look + 12 && k.alt == (useAlt && r.course.altCenter(k.d) != nil) {
                tx = r.course.kickerX(k, min(look, k.d)); break
            }
            if tx == r.course.center(look) + sway, let p = r.course.ice.first(where: { look > $0.d0 && look < $0.d1 - 6 && (g.s & 3) != UInt64(Int($0.d0) & 3) }) {
                tx = r.course.iceX(p, look) - p.edge * 1.2            // Eis mitnehmen
            }
            // Brücke: rechtzeitig in die Mitte
            if let q = r.course.track.rivers.first(where: { d > $0.d - 75 && d < $0.d + 11 }) { tx = r.course.center(min(look, q.d + 20)) + clamp(lane, -3, 3) }
            // Loren ausweichen: vorausrechnen, wo sie beim Kreuzen steht
            if let q = r.course.carts.first(where: { $0.d > d + 3 && $0.d < d + 55 }) {
                let x = r.course.cartX(q, r.course.time + (q.d - d) / max(r.speed, 8)), c0 = r.course.center(q.d)
                if abs(x - tx) < 5.5 { tx = x + (x > c0 ? -7 : 7) }
            }
            c.pitch = 1
            c.steer = steer(r, tx: tx, look: look, alt: useAlt)
            for k in r.course.kickers where k.d > d && k.d - d < 22 && abs(r.pos.x - r.course.kickerX(k, k.d)) < k.halfW + 1 { c.jump = k.d - d > r.speed * 0.03 }
            if hit < 0.7 { c.jump = hit > 0.22 || r.charge <= 0 }      // Ausweichen geht nicht mehr: draufspringen
            c.boost = r.meter > 0.6 && !r.uberReady
        case .air:
            hit = 9; wait = 0
            if !wasAir { wasAir = true; plan = Int(g.next() * 5.99) }
            if Self.force > 0 { c.grab = r.airTime > 0.25 ? Self.force : 0; return c }
            let safe: Float = 0.75
            if r.tti > safe {
                let long = r.tti + r.airTime > 1.7
                if plan % 3 == 0 && long && abs(r.flipAcc) < 5.6 { c.pitch = plan == 0 ? -1 : 1 }
                if plan % 3 != 0 || !long { c.steer = plan % 2 == 0 ? 1 : -1 }
                if r.uberReady && (r.tti > 1.25 || r.uber > 0) { c.uber = true; c.grab = r.uber > 0 ? r.uber : 1 + plan % 4 }
                else if r.airTime > 0.25 { c.grab = 1 + (plan * 3 + r.tricksLanded + Int(r.airTime / 0.9) * 4) % 10 }
            }
        case .rail: c.steer = plan % 2 == 0 ? 1 : 0
        case .crash: break
        }
        return c
    }
}
