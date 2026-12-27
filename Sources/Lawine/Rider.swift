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
enum GameEvent { case jump(Float), land(Float), sketchy, crash, trick(String, Int), bank(Int), railOn, uberReady, letter(Int), avalanche, bigAir, perfect }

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
    static func airG(_ vy: Float) -> Float { 8.4 + 3.6 * smooth(2, 14, abs(vy)) }
    var course: Course

    var pos = V3(), prevPos = V3(), vel = V3()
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

    var speed: Float { simd_length(vel) }
    var d: Float { -pos.z }
    var avalanche: Bool { letters >= uberWord.count }

    init(course: Course) { self.course = course; reset() }

    func reset() {
        place(d: 6, speed: 0)
        score = 0; comboPts = 0; comboCount = 0; meter = 0.25; uberReady = false; letters = 0
        crashes = 0; perfects = 0; freeBoost = 0; bestAir = 0; tricksLanded = 0; switchStance = false; events = []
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
        q = groundQuat()
    }
    private func groundQuat() -> Quat {
        basisQuat(forward: yawDir(heading + (switchStance ? .pi : 0)), up: normal)
    }

    func step(_ dt: Float, _ c: Controls) {
        prevPos = pos
        steerS += (c.steer - steerS) * damp(9, dt)
        railCooldown = max(0, railCooldown - dt)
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
            if abs(o) > lim && abs(o) < lim + 14 {
                let s: Float = o < 0 ? -1 : 1, ch = course.heading(d), out = V3(cos(ch), 0, sin(ch)) * s, vn = simd_dot(vel, out)
                pos.x = cx + s * lim
                if vn > 0 { vel -= out * vn * 1.2; if vn > 4 { events.append(.land(min(vn, 8))) } }
                if mode == .ground { heading = ch + clamp(wrapAngle(heading - ch), -0.12, 0.12) }
            }
            let top = course.ceiling(pos.x, d) - 1.9
            if mode == .air && pos.y > top { pos.y = max(top, course.terrain(pos.x, d)); vel.y = min(vel.y, -1) }
        }
        if mode != .ground { ice *= exp(-10 * dt) }
        airBlend += ((mode == .air ? 1 : 0) - airBlend) * damp(9, dt)
        let grabbing = mode == .air && grab > 0 && uber == 0
        grabBlend += ((grabbing ? 1 : 0) - grabBlend) * damp(11, dt)
        uberBlend += ((uber > 0 && !uberReleasing ? 1 : 0) - uberBlend) * damp(12, dt)

        if mode == .ground {
            comboTimer -= dt
            if comboTimer <= 0 && comboCount > 0 { bankCombo() }
        }
        freeBoost = max(0, freeBoost - dt)
        if avalanche { meter = 1; uberReady = true }
        if mode == .ground || mode == .air {
            if let t = course.treeHit(pos) {
                let away = safeNorm(V3(pos.x - t.pos.x, 0, pos.z - t.pos.z), V3(1, 0, 0))
                vel = away * min(speed * 0.3, 7) + UP * 3
                pos += away * 0.4
                crash()
            } else if course.offTrack(pos.x, d) > 58 { place(d: d, speed: 12) }
        }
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
        sp -= ((tuck > 0.5 ? 0.0032 : 0.0040) * (1 - 0.45 * ice) * sp * sp + 0.3) * dt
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

        pos += vel * dt
        let fs = course.fenceSide(d)
        if fs != 0 {
            let over = (pos.x - course.center(d)) * fs - (course.halfW(d) + Course.fenceT - 0.35)
            if over > 0 && over < 1.2 {
                pos.x -= over * fs
                let ch = course.heading(d), t = yawDir(ch), out = V3(cos(ch), 0, sin(ch)) * fs, vn = simd_dot(vel, out)
                if vn > 0 { vel -= out * vn * 1.25; if vn > 3 { events.append(.land(min(vn, 8))) } }
                heading = ch + clamp(wrapAngle(heading - ch), -0.12, 0.12); _ = t
            }
        }
        let gr = course.ground(pos.x, d, pos.y)
        let n = course.normal(pos.x, d, kicker: gr.kicker)
        let gap = pos.y - gr.h
        // Abheben, wenn der Boden schneller wegfällt, als Schwerkraft + Anpressen erlauben
        if gap > 0.12 || simd_dot(vel, n) > (Self.g * n.y + 12) * dt {
            if charge > 0.05 { doJump() } else { startAir() }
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
        startAir()
        spinRate = wind * 9.5; prewind = 0; prewindHeld = 0
    }
    private func startAir() {
        mode = .air; airTime = 0; charge = 0; jumpHeld = false
        spinRate = 0; flipRate = 0; spinAcc = 0; flipAcc = 0
        grab = 0; grabTimes = [Float](repeating: 0, count: 11); uber = 0; uberT = 0; uberReleasing = false; ubersDone = []; style = 0
        launchYaw = yawOf(vel); slip = 0
        tti = timeToGround()
        if tti > 2 { events.append(.bigAir) }
    }
    func timeToGround() -> Float {
        var p = pos, v = vel, t: Float = 0
        while t < 9 {
            v.y -= Self.airG(v.y) * 0.08; p += v * 0.08; t += 0.08
            if p.y <= (course.onRoof(p.x, -p.z, p.y) ? course.roofY(p.x, -p.z) : course.terrain(p.x, -p.z)) { return t }
        }
        return t
    }

    // MARK: Luft
    private func air(_ dt: Float, _ c: Controls) {
        airTime += dt
        vel.y -= Self.airG(vel.y) * dt
        pos += vel * dt
        tti = timeToGround()
        // Flugbahn sanft so biegen, dass die Landung auf der Piste liegt
        if airTime > 0.2 && tti > 0.15 {
            let lx = pos.x + vel.x * tti, ld = d - vel.z * tti
            var c = course.center(ld), w = course.halfW(ld) - 4
            if let a = course.altCenter(ld), abs(lx - a) < abs(lx - c) { c = a; w = 3.5 }
            let miss = lx - clamp(lx, c - w, c + w)
            let lim: Float = abs(miss) > 6 ? 17 : 9            // weit daneben: kräftiger zurückholen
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
        if pos.y <= gr.h { pos.y = gr.h; land(course.normal(pos.x, d, kicker: gr.kicker)); return }
        tryRail()
    }

    private func land(_ n: V3) {
        let up = q.act(UP)
        let impact = -simd_dot(vel, n)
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
    private func tryRail() {
        guard railCooldown <= 0, speed > 5 else { return }
        for (i, r) in course.rails.enumerated() where d >= r.d0 && d < r.d1 - 3 {
            let k = Int((d - r.d0) / 3)
            guard k + 1 < r.pts.count else { continue }
            let a = r.pts[k], b = r.pts[k + 1]
            let t = clamp((d + a.z) / 3, 0, 1)
            let p = a + (b - a) * t, dir = simd_normalize(b - a)
            let dy = pos.y - p.y
            let reach: Float = mode == .air ? 1.25 : 0.7
            guard abs(pos.x - p.x) < reach, dy > -1.15, dy < (mode == .air ? 0.35 : 0.2) else { continue }
            guard mode == .ground || vel.y < dir.y * speed + 3 else { continue }
            guard simd_dot(safeNorm(vel, dir), dir) > 0.7 else { continue }
            if mode == .air {
                if q.act(UP).y < 0.25 || (uber > 0 && uberT < 0.75) { continue }
                if uber > 0 && !uberReleasing { ubersDone.append(uber) }
                scoreAir()
            }
            rail = i; railS = Float(k) + t; railV = max(speed * 0.99, 12); railTime = 0
            var y = wrapAngle(yawOf(q.act(V3(0, 0, -1))) - yawOf(dir))
            switchStance = abs(y) > .pi / 2
            if switchStance { y = wrapAngle(y - .pi) }
            railYaw = y; mode = .rail; uber = 0; grab = 0; charge = 0; jumpHeld = false
            pos = p; events.append(.railOn)
            return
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
                add(abs(railYaw) > 0.8 ? "Boardslide" : "50-50 Grind", 200 + Int(railTime * 600) / 10 * 10)
            }
            railCooldown = 0.45
            pos.y += 0.05
            if release || charge > 0.05 { doJump() } else { vel.y += 2.5; startAir() }
        }
    }

    // MARK: Sturz
    private func crash() {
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
        pos += vel * dt
        let gr = course.ground(pos.x, d, pos.y), h = (gr.kicker == -2 ? gr.h : course.terrain(pos.x, d)) + 0.25
        if pos.y < h {
            pos.y = h
            let n = course.normal(pos.x, d, kicker: gr.kicker == -2 ? -2 : -1)
            let vn = simd_dot(vel, n)
            if vn < 0 { vel -= n * vn * 1.25 }
            vel *= exp(-1.5 * dt); crashSpin *= exp(-1.8 * dt)
        }
        let a = simd_length(crashSpin)
        if a > 0.01 { q = simd_normalize(q * Quat(angle: a * dt, axis: crashSpin / a)) }
        if crashT > 1.7 {
            if course.offTrack(pos.x, d) > 0.5 { place(d: d, speed: 10) } else {
                switchStance = false; mode = .ground
                pos.y = h - 0.25
                normal = course.normal(pos.x, d, kicker: gr.kicker == -2 ? -2 : -1)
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
    static var force = 0          // nur für die Griff-Bilder
    var g = RNG(99), plan = 0, wasAir = false, useAlt = true, lane: Float = 0
    mutating func controls(_ r: Rider) -> Controls {
        var c = Controls()
        let d = r.d
        switch r.mode {
        case .ground:
            wasAir = false
            let look = d + 10 + r.speed * 0.55
            var tx = r.course.center(look) + lane
            if useAlt, let a = r.course.altCenter(look) { tx = a }
            for k in r.course.kickers where k.d > d + 4 && k.d - k.len < look + 12 && k.alt == (useAlt && r.course.altCenter(k.d) != nil) {
                tx = r.course.kickerX(k, min(look, k.d)); break
            }
            if tx == r.course.center(look) + lane, let p = r.course.ice.first(where: { look > $0.d0 && look < $0.d1 - 6 && (g.s & 3) != UInt64(Int($0.d0) & 3) }) {
                tx = r.course.iceX(p, look) - p.edge * 1.2            // Eis mitnehmen
            }
            let want = atan2(tx - r.pos.x, look - d)
            c.steer = clamp(wrapAngle(want - r.heading) * 3.5, -1, 1)
            c.pitch = 1
            for k in r.course.kickers where k.d > d && k.d - d < 22 && abs(r.pos.x - r.course.kickerX(k, k.d)) < k.halfW + 1 { c.jump = k.d - d > r.speed * 0.03 }
            c.boost = r.meter > 0.6 && !r.uberReady
        case .air:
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
