import AppKit
import MetalKit
import GameController
import simd
import ImageIO
import UniformTypeIdentifiers

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
if let l = args.firstIndex(of: "--lang"), l + 1 < args.count { Language.english = args[l + 1] == "en" }
func arg(_ n: String) -> String? { args.firstIndex(of: n).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

func savePNG(_ t: MTLTexture, _ path: String) {
    var b = [UInt8](repeating: 0, count: t.width * t.height * 4)
    t.getBytes(&b, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
    let c = CGContext(data: &b, width: t.width, height: t.height, bitsPerComponent: 8, bytesPerRow: t.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(d, c.makeImage()!, nil); CGImageDestinationFinalize(d)
}

// Durchfahrtstest: Schienen dürfen keine Schanze schneiden, Schanzen müssen von allen Seiten massiv sein
if args.contains("--solidtest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var cuts = 0, through = 0, runs = 0
        for r in c.rails { for k in c.kickers where !k.soft && r.pts.contains(where: { -$0.z > k.d - k.len && -$0.z < k.d && abs($0.x - c.kickerX(k, -$0.z)) < k.halfW + 0.3 }) { cuts += 1; print("  \(Track.all[ti].name): Schiene \(Int(r.d0))-\(Int(r.d1)) schneidet Schanze \(Int(k.d))") } }
        for k in c.kickers where !k.soft { for off in stride(from: Float(-9), through: 9, by: 1.5) { for ang in [Float(-0.5), -0.25, 0, 0.25, 0.5] {
            let r = Rider(course: c), d0 = k.d - k.len - 14; r.place(d: d0, speed: 28)
            r.pos.x = c.kickerX(k, k.d) + off - ang * 20; r.pos.y = c.ground(r.pos.x, d0, 1e9).h; r.prevPos = r.pos; r.heading += ang; r.vel = yawDir(r.heading) * 28 + UP * r.vel.y; runs += 1
            var hit = false
            for _ in 0..<240 {
                r.step(1 / 240, Controls())
                if r.d < k.d && r.d > k.d - k.len && abs(r.pos.x - c.kickerX(k, r.d)) < k.halfW - 0.1 && r.pos.y < c.kickerY(k, r.pos.x, r.d) - 0.55 { hit = true }
            }
            if hit { through += 1 }
        } } }
        print("\(Track.all[ti].name): \(c.rails.count) Schienen, \(cuts) Überschneidungen; \(runs) Anfahrten, \(through)-mal durch eine Schanze"); bad += cuts + through
    }
    exit(bad == 0 ? 0 : 1)
}
// Stangentest: gerade auffahren und aufspringen geht; seitlich gestreift lenkt sie ab, schnell und quer ist ein Sturz
if args.contains("--railtest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var n = 0, up = 0, drop = 0, side = 0, sides = 0, mount = 0, again = 0, through = 0, bent = 0, soft = 0
        for r in c.rails where r.pts.count > 7 {
            func rider(_ d: Float, _ off: Float, _ ang: Float, _ v: Float, _ lift: Float) -> Rider {
                let p = Rider(course: c), k = min(max(Int((d - r.d0) / 3 + 0.01), 0), r.pts.count - 2), t = r.pts[k + 1] - r.pts[k], h = atan2(t.x, -t.z) + ang
                p.place(d: d, speed: v); p.pos.x = r.pts[k].x + off - (d < r.d0 || c.flow ? t.x / 3 * (r.d0 + Float(k) * 3 - d) : 0); p.pos.y = c.ground(p.pos.x, d, c.terrain(p.pos.x, d)).h; p.prevPos = p.pos; p.heading = h
                p.vel = yawDir(h) * v; if lift > 0 { p.pos.y = r.pts[k].y + lift; p.mode = .air; p.vel.y = t.y / 3 * v - 1 }; return p
            }
            func run(_ p: Rider, _ s: Float) -> (rail: Bool, crash: Bool) { for _ in 0..<Int(s * 240) { p.step(1 / 240, Controls()); if p.mode == .rail { return (true, false) }; if p.mode == .crash { return (false, true) } }; return (false, false) }
            /// Abstand zur Stange, zwischen den Stützpunkten gemittelt; 0, wo keine Stange ist
            func gap(_ p: Rider) -> V2 {
                let f = (p.d - r.d0) / 3, k = Int(f); guard f >= 0, k + 1 < r.pts.count else { return V2() }
                let q = r.pts[k] + (r.pts[k + 1] - r.pts[k]) * (f - Float(k)); return V2(p.pos.x - q.x, p.pos.y - q.y)
            }
            n += 1
            if run(rider(r.d0 - 3, 0, 0, 20, 0), 1).rail { up += 1 } else { print("  \(c.track.name): kein Auffahren bei \(Int(r.d0))") }
            let m = r.pts.count / 2
            if [m, m / 2 + 1].contains(where: { run(rider(r.d0 + Float($0) * 3, 0.4, 0, 20, 0.5), 1).rail }) { drop += 1 } else { print("  \(c.track.name): kein Aufspringen bei \(Int(r.d0))") }
            for s in [Float(-1), 1] { for (a, v) in [(Float(0.12), Float(18)), (0.3, 14), (0.8, 18), (0.12, 36), (0.45, 36)] {
                let d = r.d0 + Float(m) * 3 - 1.6 / tan(a) - 1; if d < r.d0 + Rider.railRamp + 1 { continue }
                let p = rider(d, s * 1.8, -s * a, v, 0); sides += 1; var state = 0, clangs = 0, grazed = false, last = ""
                for _ in 0..<700 {
                    let g0 = gap(p), was = g0.x; if p.mode != .rail { last = "\(p.mode) \(g0) \(p.vel) \(p.airTime)" }
                    p.step(1 / 240, Controls())
                    if state == 0 && p.mode == .rail { let g = gap(p); state = p.d > r.d0 + Rider.railRamp && p.d < r.d1 && abs(g.x) < 0.3 && abs(g.y) < 0.3 && g0.y < -0.1 && p.airTime < 0.35 ? 2 : 4; break }; if state == 0 && p.mode == .crash { state = 1 }
                    if state == 0 { let g = gap(p); if g.x * was < 0 && g.y < 0 && g.y > -1.7 { state = 3; break } }
                    for e in p.events { if case .clang = e { clangs += 1 }; if case .scrape(let v) = e { grazed = true; if v > Rider.railCrash.speed && a > 0.7 && !(c.flow && r.wall && (s > 0) == (r.pts[0].x > c.center(r.d0))) { soft += 1; print("  \(c.track.name): quer dagegen ohne Sturz bei \(Int(p.d))") } } }; p.events.removeAll()
                }
                if state == 0 && grazed { bent += 1; }
                if state == 1 { side += 1; if clangs > 1 { again += 1 } }
                if state == 2 { mount += 1; print("  \(c.track.name): seitlich aufgestiegen bei \(Int(p.d)), Winkel \(a) Tempo \(v), Stange ab \(Int(r.d0)), vorher \(last)") }
                if state == 3 { through += 1; print("  \(c.track.name): durch die Stange \(Int(r.d0))-\(Int(r.d1)) gefahren bei \(p.d), \(p.mode), Abstand \(gap(p)), Tempo \(p.vel), Luft \(p.airTime)") }
            } }
        }
        print("\(c.track.name): \(n) Stangen, aufgefahren \(up), aufgesprungen \(drop), seitlich \(side) von \(sides) gestürzt, \(bent) abgelenkt, der Rest vorbei; \(mount)-mal aufgestiegen, \(through)-mal hindurch, \(again)-mal gleich wieder dagegen"); bad += mount + through + soft + (n - up) + (n - drop)
    }
    exit(bad == 0 ? 0 : 1)
}
// Randtest: schräg hinausfahren; niemand wird zurückgesetzt, alle kommen am Rand der Welt voran
if args.contains("--edgetest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var runs = 0, reset = 0, slow = 0, along: Float = 0
        for d0 in stride(from: Float(200), to: c.length - 500, by: 130) { for s in [Float(-1), 1] {
            if c.path.lim(d0, s) < Path.far { continue }
            let r = Rider(course: c); r.place(d: d0, speed: 25); r.pos.x += s * (c.halfW(d0) + Rider.edge(c) - 18); r.pos.y = c.terrain(r.pos.x, d0); r.prevPos = r.pos; r.heading += s * 0.6; r.vel = yawDir(r.heading) * 25; runs += 1
            var worst: Float = 0, least: Float = 999, last = r.pos, n = r.crashes, warp = r.warp.n, jumped = false, edge = 0, why = "", gain: Float = 0
            for i in 0..<Int(12 * 240) {
                let was = "\(r.mode)"; var k = Controls(); k.steer = i < 960 ? s * 0.25 : 0; k.pitch = 0.5; r.step(1 / 240, k)
                if r.warp.n == warp && r.crashes == n && simd_distance(r.pos, last) > 25 { jumped = true; if !why.isEmpty { why += ", " }; why += "\(Int(simd_distance(r.pos, last))) m bei \(Int(r.d)) \(r.mode) v=\(Int(r.speed)) von x=\(Int(last.x)) d=\(Int(-last.z)) nach x=\(Int(r.pos.x)), Grenze \(Int(c.path.lim(-last.z, last.x)))/\(Int(c.path.lim(r.d, r.pos.x))) vorher \(was)" }
                if let q = arg("--spur").flatMap({ Int($0) }), q == ti * 100000 + Int(d0) * 10 + (s > 0 ? 1 : 0), i % 24 == 0 || simd_distance(r.pos, last) > 25 { print("   \(i)", r.mode, "x", r.pos.x, "y", r.pos.y, "d", r.d, "h", c.terrain(r.pos.x, r.d), "v", r.vel, "t", c.offTrack(r.pos.x, r.d), "lim", c.path.lim(r.d, r.pos.x), "mate", c.path.mate(r.d, r.pos.x), "kopf", r.heading - c.heading(r.d)) }
                n = r.crashes; warp = r.warp.n; last = r.pos
                let t = c.offTrack(r.pos.x, r.d); if c.path.lim(r.d, r.pos.x) >= Path.far { let o = t - Rider.edge(c); if o > 0 { least = min(least, o); worst = max(worst, o - least) } else { least = 999 }; if t > Rider.edge(c) - 12 && r.mode == .ground { edge += 1; gain += -r.vel.z / 240 } }
            }
            if jumped { reset += 1; print("  \(c.track.name): versetzt, Start \(Int(d0)) Seite \(Int(s)), jetzt d=\(Int(r.d)): \(why)") }
            if edge > 480 && (gain < Float(edge) / 240 * 5 || worst > (c.flow ? 18 : 8)) { slow += 1; print("  \(c.track.name): am Rand zu langsam, Start \(Int(d0)) Seite \(Int(s)), \(Int(gain)) m in \(edge / 240) s, \(Int(worst)) m drüber") }
            along += Float(edge) / 240
        } }
        print("\(c.track.name): \(runs) Fahrten, \(reset)-mal versetzt, \(slow)-mal hängen geblieben, zusammen \(Int(along)) s am Rand"); bad += reset + slow
    }
    exit(bad == 0 ? 0 : 1)
}
// Dasselbe im ganzen Spiel, mit Gegnern, Zurücksetzen und ungleichmäßiger Bildrate: --wildgame --track N --seed S --runs R
if args.contains("--wildgame") {
    let g = Game(track: Int(arg("--track") ?? "0")!), s0 = Int(arg("--seed") ?? "1")!; var top: Float = 0, hit: Float = 0, bad = 0, log: [String] = []
    g.onEvent = { e in if case .land(let v) = e { hit = max(hit, v); if !(v < 110 && v >= 0) { print("Landung \(v)"); log.forEach { print("   ", $0) }; exit(1) } } }
    for seed in s0..<(s0 + Int(arg("--runs") ?? "4")!) {
        var r = RNG(UInt64(seed * 7919 + 5)), n: Float = 0, k = Controls(); g.start(); log = []; if args.contains("--demo") { g.startDemo(); g.demo.g = RNG(UInt64(seed * 104729) | 1) }
        while (g.phase != .finished || args.contains("--demo") && g.phaseT < 5.9) && g.clock < (args.contains("--demo") ? 400 : 100) {
            let dt = r.next() < 0.03 ? r.range(0.02, 0.05) : 1 / 60; n -= dt
            if n <= 0 { n = r.range(0.05, 1.2); k = Controls(); k.steer = r.next() < 0.35 ? 0 : r.next() < 0.5 ? -1 : 1; k.pitch = r.next() < 0.5 ? 1 : r.next() < 0.5 ? 0 : -1; k.jump = r.next() < 0.35; k.boost = r.next() < 0.5; k.grab = r.next() < 0.3 ? 1 + Int(r.next() * 9.9) : 0; k.uber = k.grab > 0 && r.next() < 0.3; if r.next() < 0.01 { g.respawn() } }
            g.input = k; g.update(dt); let p = g.player; top = max(top, p.speed)
            log.append("\(g.clock) \(p.mode) d \(p.d) quer \(p.pos.x - g.course.center(p.d)) hoch \(p.pos.y - g.course.terrain(p.pos.x, p.d)) v \(p.speed) \(p.vel) \(k)"); if log.count > 14 { log.removeFirst() }
            if !(p.speed < 110) { bad += 1; print("zu schnell, Lauf \(seed)"); log.forEach { print("   ", $0) }; break }
        }
    }
    print("\(g.course.track.name): Spitze \(Int(min(top, 9999) * 3.6)) km/h, härteste Landung \(Int(min(hit, 9999))), \(bad)-mal außer Rand und Band"); exit(bad == 0 ? 0 : 1)
}
// Wildes Fahren wie ein Mensch: zufällige Eingaben, das Tempo muss immer im Rahmen bleiben
if args.contains("--wildtest") {
    var bad = 0
    for ti in arg("--track").flatMap({ Int($0) }).map({ [$0] }) ?? Array(Track.all.indices) {
        let c = Course(ti); var top: Float = 0, hit: Float = 0, wild = 0
        for seed in 1...(Int(arg("--runs") ?? "8")!) {
            var g = RNG(UInt64(seed * 977 + ti)); let r = Rider(course: c); r.place(d: g.range(60, c.length * 0.8), speed: 15)
            var k = Controls(), n = 0, trail: [String] = [], t0: Float = 0
            for i in 0..<(90 * 240) {
                if n <= 0 { n = Int(g.range(20, 260)); k = Controls(); k.steer = g.next() < 0.3 ? 0 : g.range(-1, 1) * 1.6; k.steer = clamp(k.steer, -1, 1); k.pitch = g.range(-0.6, 1); k.jump = g.next() < 0.35; k.boost = g.next() < 0.4; k.grab = g.next() < 0.3 ? 1 + Int(g.next() * 9.9) : 0; k.uber = g.next() < 0.1 }
                n -= 1; r.meter = max(r.meter, 0.4)
                let was = r.speed, m = r.mode; r.step(1 / 240, k)
                var land: Float = 0; for e in r.events { if case .land(let v) = e { land = v < 0 ? 999 : max(land, v) } }; r.events.removeAll()
                top = max(top, r.speed); hit = max(hit, land); t0 = Float(i) / 240
                trail.append("\(m)>\(r.mode) d \(r.d) quer \(r.pos.x - c.center(r.d)) t \(c.offTrack(r.pos.x, r.d)) y-h \(r.pos.y - c.terrain(r.pos.x, r.d)) v \(was)>\(r.speed) \(r.vel) land \(land) n \(r.normal)"); if trail.count > 5 { trail.removeFirst() }
                if !r.speed.isFinite || !r.pos.y.isFinite || r.speed > 110 || land > 110 || r.speed > was + 25 { wild += 1; if wild <= 3 { print("  \(c.track.name): wild, Lauf \(seed), \(t0) s"); trail.forEach { print("     ", $0) } }; break }
                if r.d > c.length { break }
            }
        }
        print("\(c.track.name): Spitze \(Int(min(top, 9999) * 3.6)) km/h, härteste Landung \(Int(min(hit, 9999))), \(wild)-mal außer Rand und Band"); bad += wild
    }
    exit(bad == 0 ? 0 : 1)
}
if let q = arg("--height") {      // Geländehöhen quer: --height d:x --track N
    let v = q.split(separator: ":").compactMap { Float($0) }, c = Course(Int(arg("--track") ?? "0")!)
    for e in stride(from: v[0] - 6, through: v[0] + 6, by: 2) { print(Int(e), "Mitte", Int(c.center(e)), stride(from: v[1] - 40, through: v[1] + 40, by: 10).map { "\(Int($0)):\(Int(c.terrain($0, e)))" }.joined(separator: " ")) }
    exit(0)
}
if let q = arg("--start").flatMap({ Float($0) }) {      // Anfang einer Stange ansehen
    let c = Course(Int(arg("--track") ?? "0")!)
    for r in c.rails where abs(r.d0 - q) < 2 { print(r.wall ? "Wand" : r.log ? "Stamm" : "Schiene", r.d0, r.d1); for i in -6...4 { let e = r.d0 + Float(i) * 2, x = r.pts[0].x; print(e, "quer", x - c.center(e), "Boden", c.terrain(x, e) - c.terrain(x, r.d0), "seitlich", c.terrain(x + 1, e) - c.terrain(x - 1, e), "Gefälle", c.base(e) - c.base(r.d0)) }; for p in r.pts.prefix(4) { print("  Punkt", -p.z, p.y - c.terrain(r.pts[0].x, r.d0), p.x - r.pts[0].x) } }
    exit(0)
}
// Kurventest: genug Abstand zwischen den Streckenteilen, Umrechnung hin und zurück, Querfeldein-Sprünge
if args.contains("--fps") { setvbuf(stdout, nil, _IOLBF, 0) }
if let v = arg("--leap").flatMap({ Float($0) }) { Course.leapMax = v }
if args.contains("--bendtest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var tight: Float = 999, err: Float = 0, seam: Float = 0
        for d in stride(from: Float(0), to: c.length, by: 5) {
            for s in [Float(-1), 1] {
                let L = c.path.lim(d, s); tight = min(tight, L - (s * c.center(d) + c.halfW(d)))
                let p = V3(s * min(L * 0.85, 60), 0, -d), u = c.path.unbend(c.path.bend(p), near: d + 9); err = max(err, abs(u.x - p.x) + abs(u.d - d))
                if L < 150 && !c.path.turning(d, 6, 6) { let w = c.path.bend(V3(s * L, 0, -d)), o = c.path.unbend(w, near: c.path.mate(d, s)); if abs(o.d - d) > 12 { let v = abs(c.terrain(o.x, o.d) - c.terrain(s * L, d)); if v > 20 { print("  Naht \(Int(v)) m: d=\(Int(d)) x=\(Int(s * L)) -> d=\(Int(o.d)) x=\(Int(o.x)), Grenze dort \(Int(c.path.lim(o.d, o.x)))") }; seam = max(seam, v) } }
            }
        }
        var leap: Float = 0; for d in stride(from: Float(0), to: c.length, by: 4) { leap = max(leap, c.path.leap(d)) }
        if c.track.theme.code > 0 && leap > Course.leapMax + 60 { bad += 1 }
        if c.flow {      // offener Berg: nirgends eine Stufe im Schnee, solange man auf befahrbarem Gelände ist
            var worst: Float = 0, at = (d: Float(0), x: Float(0))
            for d in stride(from: Float(100), to: c.length - 60, by: 2) { for u in stride(from: Float(-110), through: 110, by: 5) {
                let x = c.center(d) + u; guard abs(x) < min(c.path.lim(d, x), c.path.lim(d + 2, x)) - 2, c.offTrack(x, d) < 60, c.mounds(x, d) == 0, c.mounds(x, d + 2) == 0 else { continue }
                let v = abs(c.terrain(x, d + 2) - c.terrain(x, d)) / 2; if v > worst { worst = v; at = (d, u) }; if v > 1.8 && args.contains("--why") { print("   ", d, u, v, c.path.lim(d, x), c.path.lim(d + 2, x)) }
            } }
            var worstSeam: Float = 0, seamAt: Float = 0, sum: Float = 0, cnt: Float = 0
            for d in stride(from: Float(100), to: c.length - 60, by: 4) { for s in [Float(-1), 1] {
                let L = c.path.lim(d, s); guard L < 184 else { continue }
                let w = c.path.bend(V3(s * L, 0, -d)), o = c.path.unbend(w, near: c.path.mate(d, s)); guard abs(o.d - d) > 12, abs(o.x) < c.path.lim(o.d, o.x) + 3 else { continue }
                let v = abs(c.terrain(o.x, o.d) - c.terrain(s * L, d)); sum += v; cnt += 1; if v > worstSeam { worstSeam = v; seamAt = d }
                if v > 3 && args.contains("--seams") { print("    S", d, s, "L", L, "mid", c.path.mid(d, s), "zu", o.d, o.x, "Lim", c.path.lim(o.d, o.x), "mid", c.path.mid(o.d, o.x), "Stufe", v) }
            } }
            print("  \(c.track.name): Naht im Mittel \(sum / max(cnt, 1)) m, höchstens \(worstSeam) m bei \(seamAt)")
            print("  \(c.track.name): steilste Stelle entlang der Fahrt \(worst) m je Meter bei \(at.d), quer \(at.x)"); if worst > 4 { bad += 1 }
        }
        var cross = 0, tried = 0
        for t in c.path.turns where abs(t.k) * (t.b - t.a) > 2.4 {      // von der oberen Geraden nach innen über den Hang
            for off in [Float(12), 30, 50] {
                let d = t.a - off, s: Float = t.k > 0 ? 1 : -1, r = Rider(course: c); guard c.path.lim(d, s) < 170 else { continue }
                r.place(d: d, speed: 26); r.pos.x = c.center(d) + s * (c.halfW(d) + 2); r.pos.y = c.terrain(r.pos.x, d); r.prevPos = r.pos; r.heading = s * 1.35; r.vel = yawDir(r.heading) * 26; tried += 1
                for _ in 0..<240 * 14 { r.step(1 / 240, Controls()); if r.warp.n > 0 { break } }
                if r.warp.n > 0 && r.warp.to > d { cross += 1 }
            }
        }
        let deg = c.path.turns.map { Int(($0.k * ($0.b - $0.a - Turn.ramp) * 180 / .pi).rounded()) }
        print("\(Track.all[ti].name): Kurven \(deg), engster Rand \(Int(tight)) m, Umrechnung ±\(err) m, Naht \(seam) m, größte Abkürzung \(Int(leap)) m, Querfeldein \(cross)/\(tried), \(c.kickers.count) Schanzen, \(c.rails.count) Schienen, \(c.caves.count) Höhlen")
        if tight < 2 || err > 0.6 || c.path.turns.count < 3 { bad += 1 }
    }
    exit(bad == 0 ? 0 : 1)
}
// Eistest: gleiche Abfahrt mit und ohne Eis
if args.contains("--icetest") {
    for ti in Track.all.indices {
        let c = Course(ti); var gain: [Float] = []
        for p in c.ice {
            var v: [Float] = []
            for on in [true, false] {
                let r = Rider(course: c); r.iceOn = on; r.place(d: p.d0, speed: 24); r.pos.x = c.iceX(p, p.d0); r.pos.y = c.terrain(r.pos.x, p.d0)
                while r.d < p.d1 && r.mode != .crash { var q = Controls(); q.steer = clamp(wrapAngle(atan2(c.iceX(p, r.d + 9) - r.pos.x, 9) - r.heading) * 3, -1, 1); r.step(1 / 240, q) }
                v.append(r.speed * 3.6)
            }
            gain.append(v[0] - v[1])
            if v[0] - v[1] < 3 { print("  schwach: \(Track.all[ti].name) d=\(Int(p.d0))-\(Int(p.d1)) Rand \(p.edge) mit \(Int(v[0])) ohne \(Int(v[1])), Schanze im Weg: \(c.kickers.contains { $0.d > p.d0 && $0.d - $0.len < p.d1 && abs(c.kickerX($0, $0.d) - c.iceX(p, $0.d)) < $0.halfW + 1 }), Bande: \(c.fenceSide((p.d0 + p.d1) / 2))") }
        }
        print("\(Track.all[ti].name): \(c.ice.count) Eisflächen, Tempogewinn \(Int(gain.min() ?? 0)) bis \(Int(gain.max() ?? 0)) km/h")
    }
    exit(0)
}
// Selbsttest: Autopilot fährt das Rennen, Ergebnis als Text
if args.contains("--selftest") {
    let g = Game(track: Int(arg("--track") ?? "0")!); g.autoplay = !args.contains("--idle"); g.start()
    var tricks = 0, rails = 0, letters = 0, vmax: Float = 0, air: Float = 0, lastCrash = 0, ld: Float = 0, way: Float = 0, jumps: [String] = []
    g.onEvent = { e in
        switch e { case .trick(let n, let p): tricks += 1; print(String(format: "%6.1fs  d=%4.0f  %@ (%d)", g.clock, g.player.d, n, p)); case .railOn: rails += 1; case .letter: letters += 1; case .crash: print("  STURZ d=\(Int(g.player.d)) quer=\(g.player.pos.x - g.course.center(g.player.d)) halbeBreite=\(g.course.halfW(g.player.d)) km/h=\(Int(g.player.speed * 3.6)) Abkürzung=\(g.course.altCenter(g.player.d) != nil) Eis=\(g.player.ice)"); default: break }
    }
    while g.phase != .finished && g.clock < (g.tour == nil ? 300 : 900) {
        g.update(1 / 60); vmax = max(vmax, g.player.speed); if g.player.mode == .air { air += 1 / 60 }
        if g.player.d - ld > 12 { jumps.append("\(Int(ld))->\(Int(g.player.d))") }; way += min(12, g.player.d - ld); ld = g.player.d
        if g.player.crashes != lastCrash { lastCrash = g.player.crashes; print(String(format: "%6.1fs  d=%4.0f  STURZ", g.clock, g.player.d)) }
        if g.player.pos.x.isNaN { print("NaN!"); exit(1) }
    }
    print("Fertig: \(g.phase == .finished) Zeit \(fmtTime(g.clock)) Platz \(g.finalPlace) Punkte \(g.player.score) Tricks \(tricks) Rails \(rails) Buchstaben \(letters) Stürze \(g.player.crashes) vmax \(Int(vmax * 3.6)) km/h Luft \(air)s längster \(g.player.bestAir)s")
    if args.contains("--idle") { print("  ohne Eingabe, Weg \(Int(way)) m, Sprünge in d: \(jumps)") }
    if g.tour != nil { print("Etappen:", g.splits.map(fmtTime), "Weg \(Int(g.progress)) m") }
    print("Gegner:", g.rivals.map { "d=\(Int($0.d)) Stürze=\($0.crashes)" })
    exit(g.phase == .finished ? 0 : 1)
}
// Vibration mit angeschlossenem Controller
if args.contains("--rumbletest") {
    NSApplication.shared.setActivationPolicy(.accessory); let rb = Rumble()
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
        rb.attach(GCController.controllers().first); print("Vibration:", rb.status)
        for (i, v) in [(Float(0.4), 0.15), (0.7, 0.15), (1.0, 0.4)].enumerated() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2 + Double(i) * 0.6) { print("  Stoß", v.0, rb.pulse(v.0, 0.5, v.1), rb.status) } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { exit(0) }
    }
    NSApplication.shared.run()
}
// Höhlentest: innen, über das Dach und schräg gegen die Wände
if args.contains("--cavetest") {
    var bad = 0
    for ti in Track.all.indices {
        let c = Course(ti); var inside = 0, roof = 0, n = 0, slid = 0
        for k in c.caves {
            for off in stride(from: Float(-8), through: 8, by: 2) { for ang in [Float(-0.4), 0, 0.4] {
                let r = Rider(course: c); r.place(d: k.a - 15, speed: 28); r.pos.x += off; r.pos.y = c.terrain(r.pos.x, r.d); r.prevPos = r.pos; r.heading += ang; r.vel = yawDir(r.heading) * 28 + UP * r.vel.y; n += 1
                var ok = true, t = 0
                while r.d < k.b + 5 && t < 240 * 25 { var q = Controls(); q.jump = t % 200 < 100; r.step(1 / 240, q); t += 1
                    if r.d > k.a + 1 && r.d < k.b - 1 && (abs(r.pos.x - c.center(r.d)) > c.caveR(r.d) || r.pos.y > c.ceiling(r.pos.x, r.d) + 0.2 || r.pos.y < c.terrain(r.pos.x, r.d) - 0.5) { ok = false } }
                if ok && r.d >= k.b + 5 { inside += 1 } else { print("  innen \(Int(k.a)) off \(off) ang \(ang): d=\(r.d) \(r.mode) v=\(r.speed) quer=\(r.pos.x - c.center(r.d)) t=\(Float(t) / 240)") }
            } }
            for off in [Float(-6), 0, 6] {
                let r = Rider(course: c), d = k.a + 10; r.place(d: d, speed: 28); r.pos.x += off; r.pos.y = c.roofY(r.pos.x, d) + 4; r.prevPos = r.pos; n += 1
                var ok = true, off2 = false, t = 0        // off2: seitlich über die Dachkante gerutscht oder gestürzt, das ist erlaubt
                while !off2 && r.d < k.b - 2 && t < 240 * 25 { let cr = r.crashes; var q = Controls(); q.steer = clamp(wrapAngle(atan2(c.center(r.d + 18) + off - r.pos.x, 18) - r.heading) * 3, -1, 1); r.step(1 / 240, q); t += 1; if r.crashes > cr && args.contains("--trace") { print("    Sturz auf dem Dach: d=\(r.d) quer=\(r.pos.x - c.center(r.d)) R=\(c.caveR(r.d)) \(r.mode)") }; if r.crashes > 0 || abs(r.pos.x - c.center(r.d)) > c.caveR(r.d) + 4 { off2 = true; slid += 1; break }; if r.d < k.b - 2 && r.pos.y < c.roofY(r.pos.x, r.d) - 0.8 { if ok && args.contains("--trace") { print("    durchs Dach: d=\(r.d) quer=\(r.pos.x - c.center(r.d)) y-Dach=\(r.pos.y - c.roofY(r.pos.x, r.d)) Decke-Dach=\(c.ceiling(r.pos.x, r.d) - c.roofY(r.pos.x, r.d)) R=\(c.caveR(r.d)) \(r.mode) vy=\(r.vel.y) crashes=\(r.crashes)") }; ok = false } }
                if ok && (off2 || r.d >= k.b - 2) { roof += 1 } else { print("  Dach \(Int(k.a)) off \(off): d=\(r.d) y-Dach=\(r.pos.y - c.roofY(r.pos.x, r.d)) \(r.mode) v=\(r.speed) quer=\(r.pos.x - c.center(r.d)) t=\(Float(t) / 240)") }
            }
        }
        print("\(Track.all[ti].name): Höhlen \(c.caves.map { "\(Int($0.a))-\(Int($0.b))" }), \(c.kickers.count) Schanzen, innen \(inside) + Dach \(roof) von \(n) sauber, davon \(slid) seitlich vom Dach"); bad += n - inside - roof; if slid * 2 > c.caves.count * 3 { bad += 1 }; if c.caves.isEmpty && c.track.caveN > 0 { bad += 1 }
    }
    exit(bad == 0 ? 0 : 1)
}
// Gefahren der neuen Welten: Lawine, Loren, Wasserspalten, Pudding, Gewitter, Wal
if args.contains("--hazardtest") {
    var bad = 0
    func check(_ ok: Bool, _ s: String) { print(ok ? "ok    " : "FEHLER", s); if !ok { bad += 1 } }
    func race(_ t: Int, auto: Bool, _ limit: Float = 300) -> (n: [String: Int], g: Game, near: Float) {
        let g = Game(track: t); var n: [String: Int] = [:], near: Float = 999; g.autoplay = auto
        g.onEvent = { e in let k = String("\(e)".prefix { $0 != "(" }); n[k, default: 0] += 1 }; g.start()
        while g.phase != .finished && g.clock < limit { g.update(1 / 60); if t == 10 { _ = g.frame(1 / 60) }; if g.slide.on && !g.slide.over { near = min(near, g.slide.gap) } }
        return (n, g, near)
    }
    let a = race(8, auto: true); print("  Lawine, guter Fahrer:", a.n["buried"] ?? 0, "x erwischt, kleinster Abstand", Int(a.near), "m, Zeit", fmtTime(a.g.clock))
    check(a.n["slideStart"] == 1 && a.n["escaped"] == 1 && a.g.phase == .finished && (a.n["buried"] ?? 0) <= 1, "zügige Fahrt entkommt der Lawine"); check(a.near < 60, "Lawine kommt spürbar nah")
    let b = race(8, auto: false); print("  Lawine, ohne Eingabe:", b.n["buried"] ?? 0, "x erwischt, d", Int(b.g.player.d), "Zeit", fmtTime(b.g.clock))
    check((b.n["buried"] ?? 0) >= 1, "wer trödelt, wird erwischt"); check(b.g.phase == .finished, "auch dann endet das Rennen")
    let m = race(9, auto: true), s = race(10, auto: true), w = race(11, auto: true), z = race(13, auto: true)
    print("  Mine", m.n.filter { ["crash", "cart"].contains($0.key) }, "Meer", s.n.filter { ["crash", "splash", "whale"].contains($0.key) }, "Sturm", w.n.filter { ["crash", "thunder"].contains($0.key) }, "Zucker", z.n.filter { ["crash", "boing"].contains($0.key) })
    check((s.n["whale"] ?? 0) > 0, "Wal springt"); check((w.n["thunder"] ?? 0) > 5, "Gewitter blitzt")
    let c = m.g.course; var hit = 0; for k in c.carts { let r = Rider(course: c); c.time = k.period / 4; r.place(d: k.d - 4, speed: 20); r.pos.x = c.cartX(k, c.time); r.pos.y = c.terrain(r.pos.x, r.d); r.prevPos = r.pos; for _ in 0..<90 { r.step(1 / 240, Controls()) }; if r.crashes > 0 { hit += 1 } }
    check(hit == c.carts.count, "Loren rammen: \(hit) von \(c.carts.count)")
    let e = s.g.course; var wet = 0; for q in e.gaps { let r = Rider(course: e); r.place(d: q - 8, speed: 7); var ev = 0; for _ in 0..<1400 { r.step(1 / 240, Controls()); if r.events.contains(where: { "\($0)".hasPrefix("splash") }) { ev = 1 }; r.events.removeAll(); if r.d > q + 12 { break } }; if r.d > q + 6 { wet += 1 }; _ = ev }
    check(wet == e.gaps.count, "langsam über die Spalten, danach geht es weiter: \(wet) von \(e.gaps.count)")
    let y = z.g.course; var hop = 0; for j in y.jellies { let r = Rider(course: y); r.place(d: j.d - j.r - 5, speed: 18); r.pos.x = y.center(r.d) + j.u; r.pos.y = y.terrain(r.pos.x, r.d) + 0.1; r.prevPos = r.pos; var up: Float = 0; for _ in 0..<240 { r.step(1 / 240, Controls()); up = max(up, r.pos.y - y.terrain(r.pos.x, r.d)) }; if up > 1.5 { hop += 1 } }
    check(hop >= y.jellies.count - 1, "Pudding federt: \(hop) von \(y.jellies.count)")
    exit(bad == 0 ? 0 : 1)
}
// Griffe: Tastenzuordnung, Controller-Belegung und Punkte
if args.contains("--grabtest") {
    var bad = 0
    func check(_ ok: Bool, _ s: String) { print(ok ? "ok    " : "FEHLER", s); if !ok { bad += 1 } }
    check(Set((1...10).map { grabFor(grabKeys[$0]) }).count == 10 && grabFor(0) == 0, "zehn Griffe, jeder mit eigener Tastenkombination")
    check((1..<16).allSatisfy { grabFor($0) > 0 }, "jede Tastenmenge ergibt einen Griff")
    for g in 1...10 {
        let m = grabKeys[g]; var c = Controls()
        padButtons(&c, jump: false, square: false, l1: m & 2 != 0, r1: m & 1 != 0, l2: m & 4 != 0, r2: m & 8 != 0)
        let ks = zip(["J/R1", "K/L1", "L/L2", "I/R2"], 0..<4).filter { m & (1 << $0.1) != 0 }.map { $0.0 }.joined(separator: " + ")
        check(c.grab == g && !c.uber, "\(ks) = \(grabNames[g]), Grundwert \(grabBase[g])")
    }
    var u = Controls(); padButtons(&u, jump: true, square: true, l1: true, r1: false, l2: false, r2: false)
    check(u.uber && u.boost && u.jump, "Quadrat + L1 = Über-Trick")
    for (name, kind, jump, boost, reset) in [("DualShock 4", Pad.Kind.standard, "a", "x", "y"), ("Switch Pro Controller", .nintendo, "b", "y", "x"), ("Nintendo Switch Joy-Con (L/R)", .nintendo, "b", "y", "x"), ("Nintendo Switch Joy-Con (L)", .single, "a", "b", "y"), ("Nintendo Switch Joy-Con (R)", .single, "a", "b", "y")] {
        func press(_ k: String) -> Pad { var p = Pad(kind: Pad.kind(name)); p.face(a: k == "a", b: k == "b", x: k == "x", y: k == "y"); return p }
        check(Pad.kind(name) == kind && press(jump).down && press(boost).left && press(reset).up, "\(name): unten springt, links boostet, oben setzt zurück")
    }
    let r = Rider(course: Course(0)); r.grabTimes[1] = 1; let one = r.grabPoints; r.grabTimes[5] = 1; let two = r.grabPoints; r.grabSeen = [1, 5]; let old = r.grabPoints
    check(one == 250 + 500 + 400, "ein neuer Griff, 1 s: \(one)"); check(two == (1150 + 1400) * 3 / 2, "zwei Griffe in einem Sprung: \(two)"); check(old < two, "wiederholt: \(old)")
    r.grabTimes[2] = 0.1; check(r.grabPoints == old, "zu kurz gehalten zählt nicht")
    GCController.startWirelessControllerDiscovery {}; RunLoop.main.run(until: Date() + 1.5)
    print("Controller verbunden:", GCController.controllers().map { ($0.vendorName ?? "?") + " / " + $0.productCategory })
    let pg = Game(track: 0); pg.start(); pg.count = 0.01; pg.update(0.05); pg.pause(); check(pg.phase == .paused && pg.pauseItem == 0, "Esc im Rennen: Pause")
    pg.confirm(); check(pg.phase == .race, "Pause, Weiterfahren"); pg.pause(); pg.pause(); check(pg.phase == .race, "Pause, Esc: weiter")
    pg.pause(); pg.select(1); pg.confirm(); check(pg.phase == .countdown, "Pause, Neu starten"); pg.pause(); pg.select(-1); pg.confirm(); check(pg.phase == .title, "Pause, Hauptmenü")
    exit(bad == 0 ? 0 : 1)
}
// Bild jedes Griffs: --grabsheet ordner
if let dir = arg("--grabsheet") {
    let g = Game(track: 0), R = try Renderer(world: g.world); g.autoplay = true
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: 800, height: 800, mipmapped: false); d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
    let t = R.dev.makeTexture(descriptor: d)!
    for n in 1...10 {
        Autopilot.force = n; g.start(); var f = Frame(), k = 0
        repeat { g.update(1 / 60); f = g.frame(1 / 60); k += 1 } while g.player.grabTimes[n] < 0.9 && k < 3000
        let r = g.player, h = yawOf(r.q.act(V3(0, 0, -1)))
        for (j, a) in [Float(1.1), 4.6].enumerated() {
            f.cam = Camera(eye: r.pos + yawDir(h + a) * 2.9 + UP * 1.1, target: r.pos + UP * 0.8, up: UP, fov: 0.75); f.focus = r.pos; f.blur = 0
            R.draw(f, to: t, wait: true); savePNG(t, String(format: "%@/g%02d_%d.png", dir, n, j))
        }
        print(grabNames[n], "gehalten:", r.grabTimes[n])
    }
    usleep(100_000); exit(0)
}
// Quer über die Innenseite jeder Kehre: bleibt die Kamera hinter dem Fahrer, ohne Sprung im Bild? Dazu Flüge von den großen Rampen
func placeInside(_ g: Game, _ d: Float, _ part: Float) {
    let p = g.course.path, s: Float = p.kappa(d) > 0 ? 1 : -1, r = g.player
    r.place(d: d, speed: 28); r.pos.x = s * p.lim(d, s) * part; r.pos.y = g.course.terrain(r.pos.x, d); r.prevPos = r.pos
}
if args.contains("--insidetest") {
    var bad = 0
    for ti in [arg("--track").flatMap { Int($0) } ?? 14] {
        let g = Game(track: ti), path = g.course.path; var near: Float = 999, far: Float = 0, jump: Float = 0, slow: Float = 999, runs = 0
        for t in path.turns { for part in [Float(0.55), 0.75, 0.9] { for f in [Float(0.2), 0.5] {
            g.start(); g.count = 0.01; g.update(0.02); placeInside(g, lerp(t.a, t.b, f), part)
            for _ in 0..<60 { g.update(1 / 60) }
            var eye = (g.cam.world?.eye ?? path.bend(g.cam.eye)), man = path.bend(g.player.pos), n = g.player.crashes; runs += 1
            for i in 0..<240 {
                g.update(1 / 60); _ = g.frame(1 / 60)
                let e = (g.cam.world?.eye ?? path.bend(g.cam.eye)), m = path.bend(g.player.pos), l = simd_distance(e, m), j = simd_distance(e, eye), v = simd_distance(m, man) * 60
                if g.player.crashes != n || g.player.mode == .crash { n = g.player.crashes; eye = e; man = m; continue }
                if simd_distance(m, man) > 2 { eye = e; man = m; continue }      // feststeckender Fahrer wurde versetzt
                near = min(near, l); far = max(far, l); if j > jump { jump = j }
                if g.player.mode == .ground && g.player.speed > 15 { slow = min(slow, v / g.player.speed) }
                if args.contains("--why"), l < 2.5 || l > 14 || j > 2.5 { print("  ", ti, "Kurve", Int(t.a), part, f, "Bild", i, "d", g.player.d, "x", g.player.pos.x, "Abstand", l, "Sprung", j, "davon hoch", e.y - eye.y, "Blick", g.cam.eye.x, -g.cam.eye.z, "eng", path.squeeze(g.player.pos.x, g.player.d), "warp", g.player.warp.n, "\(g.player.mode)") }
                eye = e; man = m
            }
        } } }
        print("\(g.course.track.name): \(runs) Fahrten innen, Kamera \(near) bis \(far) m entfernt, größter Bildsprung \(jump) m, langsamstes Bild \(slow) des Tempos")
        if near < 2 || far > 16 || jump > 3 { bad += 1 }
        let c = g.course
        for k in c.kickers where k.big { for v in [Float(20), 30, 40] {
            let r = Rider(course: c); r.place(d: k.d - 40, speed: v); r.pos.x = c.kickerX(k, k.d - 40); r.pos.y = c.terrain(r.pos.x, r.d); r.prevPos = r.pos
            r.heading = 0; r.vel = V3(0, 0, -v); var top: Float = 0, from: Float = 0, long: Float = 0, end: Float = 0
            for i in 0..<240 * 8 { let was = r.mode; let to = c.kickerX(k, k.d) - r.pos.x; var q = Controls(); q.jump = r.d > k.d - 16 && r.d < k.d - 1.2; q.steer = r.d < k.d ? clamp(to * 0.1 - r.heading, -1, 1) : 0
                r.step(1 / 240, q); if r.mode == .air && was != .air && r.d > k.d - 24 { from = r.d; if top == 0 { top = 0.01 } }; if top > 0 && r.mode == .air { top = max(top, r.pos.y - c.terrain(r.pos.x, r.d)); long = r.airTime; end = r.d - from } else if top > 1 { break }; if i > 1900 { break } }
            print(String(format: "  Rampe %.0f quer %.0f h %.1f, Tempo %.0f: %.1f m hoch, %.0f m weit, %.1f s, Stürze %d %@", k.d, k.u, k.h, v * 3.6, top, end, long, r.crashes, r.crashes > 0 ? "bei \(Int(r.d)) quer \(Int(r.pos.x - c.center(r.d)))" : ""))
        } }
    }
    exit(bad == 0 ? 0 : 1)
}
// Echte Abkürzungen: vor jeder Kehre nach innen abbiegen und geradeaus über den Hang
if args.contains("--cuttest") {
    let c = Course(arg("--track").flatMap { Int($0) } ?? 14), path = c.path; var all = 0, over = 0, hits = 0, forced = 0, steep = 0, lipN = 0, cells = 0, sum: Float = 0
    for t in path.turns { let s: Float = t.k > 0 ? 1 : -1
        // Hangneigung in der gebogenen Welt innerhalb der Kehre
        var worst: Float = 0, n = 0, bad = 0
        for d in stride(from: t.a - 40, through: t.b + 40, by: 3) { let L = path.lim(d, s); for u in stride(from: c.halfW(d), to: min(L - 1, 110) - s * c.center(d), by: 3) {
            let x = c.center(d) + s * u, z = max(0.05, path.squeeze(x, d)); if c.mounds(x, d) > 0 || c.canyon(d) > 0 { continue }
            let g = simd_length(V2((c.terrain(x + 0.7, d) - c.terrain(x - 0.7, d)) / 1.4, (c.terrain(x, d + 0.7) - c.terrain(x, d - 0.7)) / 1.4 / z)); n += 1; if g > 1 { bad += 1 }; worst = max(worst, g); sum += g; cells += 1 } }
        steep += bad
        var line = ""
        for off in [Float(45), 15, -20] { for ang in [Float(0.6), 1.1] {
            let d = t.a - off, r = Rider(course: c); r.place(d: d, speed: 28); r.pos.x = c.center(d) + s * c.halfW(d) * 0.6; r.pos.y = c.terrain(r.pos.x, d); r.prevPos = r.pos
            r.heading = c.heading(d) + s * ang; r.vel = yawDir(r.heading) * 28; all += 1
            var edge = 0, out: Float = 0, lip = false, y = r.pos.y, res = "-", px = r.pos
            for _ in 0..<240 * 14 { r.events.removeAll(); r.step(1 / 240, Controls())
                if c.offTrack(r.pos.x, r.d) > Rider.edge(c) - 22, path.lim(r.d, r.pos.x) >= Path.far { edge += 1 }
                if r.mode == .ground { let g = c.terrain(r.pos.x, r.d); if abs(g - y) > 0.6, simd_distance(path.bend(r.pos), path.bend(px)) < 1 { lip = true }; y = g } else { y = r.pos.y }
                px = r.pos
                if r.crashes > 0 { res = r.events.contains { if case .clang = $0 { return true }; return false } ? "Sturz(\(c.rails.first { q in r.d > q.d0 - 3 && r.d < q.d1 + 3 && q.pts.contains { abs($0.x - r.pos.x) < 4 && abs(-$0.z - r.d) < 4 } }.map { $0.wall ? "Wand" : $0.log ? "Stamm" : "Stange" } ?? "?") d\(Int(r.d - t.a)) neben \(Int(c.offTrack(r.pos.x, r.d))))" : "Sturz(\(c.treeHit(r.pos, 2) == nil ? "Hang" : c.treeHit(r.pos, 2)!.r > 1.5 ? "Fels" : "Baum"))"; hits += 1; break }
                out = max(out, c.offTrack(r.pos.x, r.d)); if out > 12, r.d > d + 50, c.offTrack(r.pos.x, r.d) < 2 { res = "drüben"; over += 1; break } }
            if edge > 120 { forced += 1 }; if lip { lipN += 1 }
            line += " \(res)\(edge > 120 ? "+gedreht" : "")\(lip ? "+Kante" : "")"
        } }
        print("  Kurve \(Int(t.a)) (\(Int(t.k * (t.b - t.a - Turn.ramp) * 57.3))°): steilste \(worst), über 45° \(bad) von \(n) |\(line)")
    }
    // Am Rand der Welt: lenkt man zurück, muss man zügig wieder auf die Piste kommen
    var back = 0, tries = 0, slowest: Float = 0
    for d in stride(from: Float(200), to: c.length - 400, by: 90) { for s in [Float(-1), 1] {
        let r = Rider(course: c), x = c.center(d) + s * (c.halfW(d) + 84); guard !c.cutZone(x, d), path.lim(d, s) >= Path.far, c.treeHit(V3(x, c.terrain(x, d), -d), 3) == nil else { continue }
        r.place(d: d, speed: 24); r.pos.x = x; r.pos.y = c.terrain(x, d); r.prevPos = r.pos; r.heading = c.heading(d) + s * 0.8; r.vel = yawDir(r.heading) * 24; tries += 1
        var time: Float = 0; while time < 14, c.offTrack(r.pos.x, r.d) > 15 { var q = Controls(); let h = wrapAngle(r.heading - c.heading(r.d)) * s; q.steer = h > -0.9 ? -s : 0; r.step(1 / 240, q); time += 1 / 240 }
        if time < 14 { back += 1; slowest = max(slowest, time) } else { print("  nicht zurück: d \(d) Seite \(s), jetzt d \(r.d) neben \(c.offTrack(r.pos.x, r.d)) \(r.mode) v \(r.speed) Stürze \(r.crashes)") }
    } }
    print("\(c.track.name): vom Rand zurückgelenkt \(back) von \(tries), längstens \(slowest) s")
    print("\(c.track.name): \(all) Abkürzungen, \(over) drüben, \(hits) Stürze, \(forced) zwangsgedreht, \(lipN) mit Kante, mittlere Neigung \(sum / Float(cells)), über 45° \(steep) von \(cells)"); exit(0)
}
// Zufallsmusik: jedes Lied kommt dran, nie zweimal hintereinander
if args.contains("--shuffletest") {
    let cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath), a = Audio(audioDir: cwd.appendingPathComponent("audio"), musicDir: cwd.appendingPathComponent("mp3")); a.music = false
    let l = (0..<200).compactMap { _ in a.draw()?.lastPathComponent }, twice = zip(l, l.dropFirst()).filter { $0 == $1 }.count
    print("Lieder: \(Set(l).count), aus mp3: \(Set(l).filter { !$0.hasPrefix("musik") }), direkt doppelt: \(twice), Anfang:", l.prefix(5))
    let g = Game(track: 0); g.demoFromMenu(); for _ in 0..<600 { g.update(1 / 60) }; print("Vorführung aus dem Menü: \(g.demoMode), Weg \(Int(g.player.d)) m"); let ok = g.demoMode && g.player.d > 30; _ = g.wake()
    print("Taste beendet: \(!g.demoMode)"); exit(twice == 0 && ok && !g.demoMode && g.phase == .title ? 0 : 1)
}
// Lange Rennen: Ausfahrt hält und lenkt ohne Sturz um, Neustart und Menü mitten im Rennen räumen auf
if args.contains("--tourtest") {
    let ti = Int(arg("--track") ?? "15")!, g = Game(track: ti); var bad = 0
    func check(_ ok: Bool, _ s: String) { print(ok ? "ok    " : "FEHLER", s); if !ok { bad += 1 } }
    for (n, w) in g.stages.enumerated() where w.course.exitSide != 0 {
        let c = w.course; var tries = 0, crash = 0, late = 0, slow: Float = 0
        for u in stride(from: Float(-0.8), through: 0.8, by: 0.2) { for v in [Float(14), 24, 34] { for aim in [Float(-0.25), 0, 0.25] {
            let r = Rider(course: c), d = c.length - 215; r.place(d: d, speed: v); r.pos.x += u * c.halfW(d); r.pos.y = c.terrain(r.pos.x, r.d); r.prevPos = r.pos; r.heading += aim; r.vel = yawDir(r.heading) * v; tries += 1
            var t: Float = 0; while t < 40 && r.d < c.exitD { let m = r.mode, v0 = r.vel, was = r.crashes; r.step(1 / 240, Controls()); t += 1 / 240
                if r.crashes > was && args.contains("--why") { let near = c.treesNear(r.pos, 3).map(\.0), off = r.pos.x - c.center(r.d)
                    print(String(format: "  Sturz bei L%+.0f quer %.1f (Rand %.1f) v %.0f Fall %.1f Baum ", r.d - c.length, off * -c.exitSide, c.halfW(r.d), simd_length(v0), v0.y), near, m) } }
            if r.crashes > 0 { crash += 1 }; if t >= 40 { late += 1 }; slow = max(slow, t)
        } } }
        check(late == 0, "Etappe \(n + 1): \(tries) Anfahrten ohne Lenken, \(crash) gestürzt, \(late) nie angekommen, längste \(slow) s")
    }
    g.autoplay = true; g.start(); while g.stage == 0 && g.clock < 300 { g.update(1 / 60); _ = g.frame(1 / 60) }
    for _ in 0..<300 { g.update(1 / 60); _ = g.frame(1 / 60) }
    let clean = g.stage == 1 && g.splits.count == 1; check(clean && g.course === g.stages[1].course && g.clock > 60, "zweite Etappe, Uhr läuft weiter: \(fmtTime(g.clock)), \(Int(g.progress)) m")
    let score = g.player.score; check(score > 0, "Punkte bleiben: \(score)")
    g.start(); check(g.stage == 0 && g.course === g.stages[0].course && g.riders.allSatisfy { $0.course === g.course } && g.clock == 0 && g.moodIndex == Game.moodOf(ti), "Neustart beginnt wieder oben")
    while g.stage == 0 && g.clock < 300 { g.update(1 / 60) }
    g.toTitle(); check(g.stage == 0 && g.course === g.stages[0].course, "Hauptmenü mitten im Rennen")
    g.select(1); g.select(-1); g.select(-1); let end = Date().addingTimeInterval(20); while (g.loading) && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check(!g.loading && g.trackIndex == ti - 1, "Streckenwahl zurück"); g.start(); for _ in 0..<600 { g.update(1 / 60); _ = g.frame(1 / 60) }; check(g.player.d > 20 && g.riders.allSatisfy { $0.course === g.course }, "danach normales Rennen")
    exit(bad == 0 ? 0 : 1)
}
// Link im Startmenü: nur ein Klick auf das Feld zählt, auch bei anderer Fenstergröße
if args.contains("--linktest") {
    let g = Game(track: 0), h = HUD(), dev = MTLCreateSystemDefaultDevice()!; var bad = 0
    for (w, y) in [(1280, 720), (1728, 1000), (900, 900)] { _ = h.render(g, dev: dev, width: w * 2, height: y * 2); let k = CGFloat(y) / 900, W = CGFloat(w)
        let on = h.hitsSite(NSPoint(x: W - 240 * k, y: 50 * k), height: CGFloat(y)), off = [NSPoint(x: W / 4, y: 50 * k), NSPoint(x: W - 240 * k, y: 120 * k), NSPoint(x: W - 10 * k, y: 50 * k)].contains { h.hitsSite($0, height: CGFloat(y)) }
        print(w, y, on && !off ? "ok" : "FEHLER"); if !on || off { bad += 1 } }
    print("öffnet mit:", NSWorkspace.shared.urlForApplication(toOpen: HUD.site)?.lastPathComponent ?? "nichts"); exit(bad == 0 ? 0 : 1)
}
// Ruckler suchen: ganze Fahrt mit leicht schwankender Bildrate, jeden Ruck von Kamera, Blick und Figur melden
if args.contains("--jittertest") {
    let g = Game(track: arg("--track").flatMap { Int($0) } ?? 14), path = g.course.path; g.autoplay = !args.contains("--hand"); g.start(); var hand = Controls(), handT: Float = 0, hist: [(V3, V3, V3)] = [], shake: [String: (Float, Float, Float, Float)] = [:], flips = 0, limbs: [[V3]] = [], limbSum: [String: [Float]] = [:]
    var e: [V3] = [], l: [V3] = [], m: [V3] = [], cpu: [Double] = [], n = 0, frames = 0, was = (warp: 0, crash: 0, mode: ""), hold = 0, rng = RNG(5), kinds: [String: Int] = [:]
    while g.phase != .finished && frames < 60 * 330 {
        if args.contains("--hand") {      // wie ein Mensch, der viel neben der Piste fährt und abkürzt
            handT -= 1 / 60; if handT <= 0 { handT = rng.range(0.4, 1.6); let c = g.course, r = g.player, side: Float = r.pos.x > c.center(r.d) ? 1 : -1
                hand.steer = c.offTrack(r.pos.x, r.d) > 75 ? -side : [Float(-1), -1, 0, 0, 1, 1][Int(rng.next() * 5.99)]; hand.jump = rng.next() < 0.3; hand.boost = rng.next() < 0.3 }
            g.input = hand }
        let dt: Float = args.contains("--even") ? 1 / 60 : rng.range(0.0145, 0.0188), t0 = CACurrentMediaTime(); g.update(dt); let f = g.frame(dt); cpu.append((CACurrentMediaTime() - t0) * 1000); frames += 1
        let r = g.player, eye = f.cam.world?.eye ?? path.bend(f.cam.eye), look = simd_normalize((f.cam.world?.target ?? path.bend(f.cam.target)) - eye), v = f.list.fig.v.prefix(400), mid = v.reduce(V3()) { $0 + V3($1.p.x, $1.p.y, $1.p.z) } / Float(max(v.count, 1))
        if g.phase != .race { continue }
        if let z = arg("--zoom")?.split(separator: ":").compactMap({ Float($0) }), r.d > z[0], r.d < z[1] { print(String(format: "Z %d d %.2f x %.2f y %.2f kopf %.2f v %.1f %.1f %.1f blick %.2f welt %.2f mode ", frames, r.d, r.pos.x, r.pos.y, r.heading, r.vel.x, r.vel.y, r.vel.z, atan2(look.x, -look.z), path.theta(r.d)) + "\(r.mode) off \(Int(g.course.offTrack(r.pos.x, r.d))) auge \(eye.x) \(eye.y) \(eye.z) boden \(g.course.ground(f.cam.eye.x, -f.cam.eye.z, f.cam.eye.y).h) schanze \(g.course.ground(r.pos.x, r.d, r.pos.y).kicker)") }
        e.append(eye); l.append(look); m.append(mid); if e.count > 3 { e.removeFirst(); l.removeFirst(); m.removeFirst() }
        if r.crashes != was.crash || r.mode == .crash { hold = 20 }; hold -= 1
        if e.count == 3 && hold < 0 {
            func bump(_ q: [V3]) -> Float { let u: V3 = q[2] - q[1], w: V3 = q[1] - q[0]; return simd_length(u - w) }
            let a = bump(e), b = bump(l), c = bump([m[0] - e[0], m[1] - e[1], m[2] - e[2]])
            if a > 0.35 || b > 0.03 || c > 0.25 { n += 1
                let why = r.warp.n != was.warp ? "Wechsel" : "\(r.mode)" != was.mode ? was.mode + ">" + "\(r.mode)" : "\(r.mode)" + (abs(path.squeeze(r.pos.x, r.d)) < 0.75 ? " eng" : "") + (g.course.offTrack(r.pos.x, r.d) > 0 ? " daneben" : ""); kinds[why, default: 0] += 1
                if args.contains("--why") { print(String(format: "  d %.1f x %.1f Kamera %.2f Blick %.3f Figur %.2f eng %.2f", r.d, r.pos.x, a, b, c, path.squeeze(r.pos.x, r.d)), why, "Kurve", path.kappa(r.d)) } }
        }
        let pts = v.map { V3($0.p.x, $0.p.y, $0.p.z) - mid }; limbs.append(pts); if limbs.count > 4 { limbs.removeFirst() }
        if r.mode != .crash && hold < 0 && limbs.count == 4 && limbs.allSatisfy({ $0.count == pts.count }) {
            var w: Float = 0; for i in 0..<pts.count { w = max(w, simd_length(limbs[3][i] - 3 * limbs[2][i] + 3 * limbs[1][i] - limbs[0][i])) }
            let k = "\(r.mode)"; limbSum[k, default: []].append(w)
            if w > 0.12 && args.contains("--limbs") { print(String(format: "  Glied %.2f d %.1f x %.1f Lage %.2f v %.1f ", w, r.d, r.pos.x, r.airTime, r.speed) + was.mode + ">\(r.mode) switch \(r.switchStance) uber \(r.uber) \(r.uberT) blend \(r.uberBlend) kopf \(r.heading) blick \(yawOf(r.q.act(V3(0, 0, -1)))) oben \(r.q.act(UP).y) grab \(r.grab)") }
        }
        if r.mode != .crash && hold < 0 {      // Zittern: Richtungswechsel der Beschleunigung von Bild zu Bild
            let up = r.q.act(UP), rel = path.turn(up, r.d), key = "\(r.mode)" + (g.course.offTrack(r.pos.x, r.d) > 0 ? " daneben" : "")
            hist.append((mid - eye, look, rel)); if hist.count > 4 { hist.removeFirst() }
            if hist.count == 4 { func d3(_ f: (Int) -> V3) -> Float { simd_length(f(3) - 3 * f(2) + 3 * f(1) - f(0)) }
                var q = shake[key] ?? (0, 0, 0, 0); q.0 += d3 { hist[$0].0 }; q.1 += d3 { hist[$0].1 }; q.2 += d3 { hist[$0].2 }; q.3 += 1; shake[key] = q }
            if was.mode != "\(r.mode)" { flips += 1 }
        } else { hist = [] }
        was = (r.warp.n, r.crashes, "\(r.mode)")
    }
    for (k, q) in shake.sorted(by: { $0.key < $1.key }) { print(String(format: "  Zittern %@: Figur %.1f mm, Blick %.2f, Neigung %.2f Promille (%.0f Bilder)", k, q.0 / q.3 * 1000, q.1 / q.3 * 1000, q.2 / q.3 * 1000, q.3)) }
    for (k, q) in limbSum.sorted(by: { $0.key < $1.key }) { let a = q.sorted(); print(String(format: "  Glieder %@: Mitte %.1f mm, 99%% %.0f mm, höchstens %.0f mm, über 120 mm: %d von %d", k, a[a.count / 2] * 1000, a[a.count * 99 / 100] * 1000, a.last! * 1000, a.filter { $0 > 0.12 }.count, a.count)) }
    print("  Wechsel zwischen Boden, Luft und Stange: \(flips), zwischen Pistenstücken: \(g.player.warp.n)")
    cpu.sort(); print("\(g.course.track.name): \(n) Rucke in \(frames) Bildern \(kinds), Rechenzeit Mitte \(cpu[cpu.count / 2]) ms, 99% \(cpu[cpu.count * 99 / 100]) ms, höchstens \(cpu.last!) ms"); exit(0)
}
// Bilder: --shots ordner --at 5,12,30 --track 0-13 --mood 0-11 [--title | --demo]
if let dir = arg("--shots") {
    let dir_ = dir
    let g = Game(track: Int(arg("--track") ?? "0")!), R = try Renderer(world: g.world), hud = HUD()
    g.onWorld = { let t = CACurrentMediaTime(); R.setWorld($0); print(String(format: "Etappenwechsel %.1f ms", (CACurrentMediaTime() - t) * 1000)) }; R.preload(g.stages)
    if let m = arg("--mood") { g.moodIndex = Int(m)! }; g.autoplay = true
    if args.contains("--splash") { g.splash = Game.splashTime }
    if args.contains("--demo") { g.autoplay = false; g.startDemo() } else if !args.contains("--title") { g.start() }
    let w = 1600, h = 900, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm_srgb, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = .shared
    let t = R.dev.makeTexture(descriptor: d)!
    var now: Float = 0
    if let q = arg("--film")?.split(separator: ":").compactMap({ Float($0) }), q.count == 2 {      // Bildfolge mit 20 Bildern je Sekunde: ab Meter:Sekunden
        var f = Frame(); while g.player.d < q[0] && g.phase != .finished { g.update(1 / 60); f = g.frame(1 / 60) }
        g.lookBack = args.contains("--back")
        for i in 0..<Int(q[1] * 20) { for _ in 0..<3 { g.update(1 / 60); f = g.frame(1 / 60) }
            R.hudTex = hud.render(g, dev: R.dev, width: w, height: h); R.draw(f, to: t, wait: true); savePNG(t, String(format: "%@/f%03d.png", dir, i)) }
        exit(0)
    }
    if let q = arg("--cross")?.split(separator: ",").compactMap({ Float($0) }) {      // Bilder von der Innenseite einer Kehre
        g.autoplay = false; g.count = 0.01; g.update(0.02)
        for d in q { if d < 0 { let e = -d, r = g.player, c = g.course, s: Float = c.path.lim(e, 1) >= Path.far && !c.cutZone(c.center(e) + 60, e) ? 1 : -1; r.place(d: e, speed: 26); r.pos.x = c.center(e) + s * (c.halfW(e) + 78); r.pos.y = c.terrain(r.pos.x, e); r.prevPos = r.pos } else { placeInside(g, d, 0.72) }
            for i in 0..<90 { g.update(1 / 60); let f = g.frame(1 / 60); if i % 22 == 21 { R.hudTex = hud.render(g, dev: R.dev, width: w, height: h); R.draw(f, to: t, wait: true); savePNG(t, String(format: "%@/x%05d_%02d.png", dir, Int(abs(d)), i)) } } }
        usleep(200_000); exit(0)
    }
    if let ds = arg("--atd") {
        var f = Frame(), cpu = 0.0, frames = 0, worst = 0.0
        for s in ds.split(separator: ",").compactMap({ Float($0) }) {
            while g.progress < s && g.phase != .finished { let t0 = CACurrentMediaTime(); g.update(1 / 60); f = g.frame(1 / 60); let ms = (CACurrentMediaTime() - t0) * 1000; cpu += ms; worst = max(worst, ms); frames += 1; if ms > 6 && args.contains("--slow") { print(String(format: "  langsam %.1f ms Bild %d d=%.0f Sterne %d Funken %d", ms, frames, g.player.d, g.party.stars.count, f.parts.count)) } }
            if args.contains("--pause") { g.pause(); g.select(-1); f = g.frame(1 / 60) }
            if args.contains("--back") { g.lookBack = true; g.update(1 / 240); f = g.frame(1 / 240); g.lookBack = false }
            R.hudTex = hud.render(g, dev: R.dev, width: w, height: h); R.draw(f, to: t, wait: true) { print(String(format: "d=%.0f GPU %.2f ms %@", s, $0 * 1000, "\(g.player.mode)")) }
            savePNG(t, String(format: "%@/d%d_%05d.png", dir, g.course.index, Int(s)))
        }
        print(String(format: "CPU je Bild %.2f ms, Spitze %.1f ms", cpu / Double(max(frames, 1)), worst))
        if args.contains("--list") { print("Feuerwerk", g.world.batteries.map { "\(Int($0.d))/\(Int($0.side))" }, "Bauwerke", g.world.grand.map { "\(Int($0.d))/\(Int($0.s))/\(Int($0.t))" }, "Gruppen", g.world.groups.count, "Zuschauer", g.world.fans.count, "Teile", g.world.statics.l.map { $0.count }); print("Tore", g.course.gates.map { Int($0) }, "Loren", g.course.carts.map { Int($0.d) }, "Pudding", g.course.jellies.map { Int($0.d) }, "Orte", g.course.sites.map { "\($0.kind)\(Int($0.d))/\(Int($0.side))" }) }
        for (i, v) in (arg("--view") ?? "").split(separator: "/").enumerated() {      // freie Kamera: d:quer:höhe[:blitz], Blick talwärts
            let q = v.split(separator: ":").compactMap { Float($0) }, c = g.course; guard q.count >= 3 else { continue }
            let x = c.center(q[0]) + q[1], tx = c.center(q[0] + 24); g.cam = Camera(eye: V3(x, c.terrain(x, q[0]) + q[2], -q[0]), target: V3(tx, c.terrain(tx, q[0] + 24) + 3.5, -q[0] - 24), up: UP, fov: 0.95)
            if q.count > 3 && g.course.track.theme != .storm { g.course.time = q[3] } else if q.count > 3 { g.player.place(d: q[0], speed: 1); g.strike(); g.bolt.age = 0.03 }
            f = g.frame(0); f.focus = V3(tx, c.terrain(tx, q[0] + 15), -q[0] - 15); f.blur = 0; R.hudTex = nil; R.draw(f, to: t, wait: true); savePNG(t, "\(dir)/view\(g.course.index)_\(i).png")
        }
        if args.contains("--grand") {      // Nahaufnahmen: große Bauwerke und Bäume
            func look(_ eye: V3, _ to: V3, _ n: String) { g.cam = Camera(eye: eye, target: to, up: UP, fov: 0.95); f = g.frame(0); f.focus = to; f.blur = 0; R.hudTex = nil; R.draw(f, to: t, wait: true); savePNG(t, "\(dir)/\(n).png") }
            for (i, b) in g.world.grand.enumerated() { let p = g.world.at(b.d, b.s, b.t), e = g.world.at(b.d - 22, b.s, b.t - 30); look(V3(e.x, max(e.y, p.y) + 7, e.z), p + UP * 7, "bau\(g.course.index)_\(i)") }
            for (i, q) in g.course.trees.filter({ let o = g.course.offTrack($0.pos.x, -$0.pos.z); return $0.h > 7 && o > 8 && o < 14 && -$0.pos.z > 200 }).prefix(60).enumerated() where i % 20 == 0 { let s: Float = q.pos.x > g.course.center(-q.pos.z) ? -1 : 1, e = q.pos + V3(s * 9, 0, 9); look(V3(e.x, g.course.terrain(e.x, -e.z) + 3.4, e.z), q.pos + UP * q.h * 0.45, "baum\(g.course.index)_\(i / 20)") }
        }
        if args.contains("--huts") { for (i, c) in g.world.chimneys.prefix(4).enumerated() {
            let sd: Float = c.x > g.course.center(-c.z) ? -1 : 1; f.cam = Camera(eye: c + V3(sd * 15, -4.5, 7), target: c + V3(0, -4.2, 0), up: UP, fov: 0.85); f.focus = c; f.blur = 0; R.hudTex = nil
            R.draw(f, to: t, wait: true); savePNG(t, "\(dir)/hut\(i).png") } }
        usleep(100_000); exit(0)
    }
    for s in (arg("--at") ?? "5").split(separator: ",").compactMap({ Float($0) }) {
        var f = Frame()
        while now < s { g.update(1 / 60); f = g.frame(1 / 60); now += 1 / 60 }
        if let c = arg("--closeup").flatMap({ Int($0) }) {     // Fahrer 0-3 von vorn, hinten und der Seite
            let r = g.riders[c]
            for (k, a) in [Float(0.6), 1.9, 3.5, 5.0].enumerated() {
                let dir = yawDir(r.heading + a); f.cam = Camera(eye: r.pos + dir * 2.7 + UP * 1.35, target: r.pos + UP * 0.82, up: UP, fov: 0.75); f.focus = r.pos; f.blur = 0
                R.draw(f, to: t, wait: true); savePNG(t, "\(dir_)/c\(c)_\(Int(s * 10))_\(k).png")
            }
            print("Dreiecke Figuren:", f.list.fig.i.count / 3); continue
        }
        R.hudTex = hud.render(g, dev: R.dev, width: w, height: h)
        R.draw(f, to: t, wait: true) { print(String(format: "t=%.1f GPU %.2f ms, d=%.0f, %@", s, $0 * 1000, g.player.d, "\(g.player.mode)")) }
        savePNG(t, "\(dir)/m\(g.moodIndex)_\(Int(s * 10)).png")
    }
    usleep(100_000); exit(0)
}

/// Controller: Schultertasten greifen, Kreuz springt, Quadrat boostet. R2 boostet am Boden ebenfalls.
func padButtons(_ c: inout Controls, jump: Bool, square: Bool, l1: Bool, r1: Bool, l2: Bool, r2: Bool) {
    if jump { c.jump = true }
    if square || r2 { c.boost = true }
    let g = grabFor((r1 ? 1 : 0) | (l1 ? 2 : 0) | (l2 ? 4 : 0) | (r2 ? 8 : 0))
    if g > 0 { c.grab = g; if square { c.uber = true } }
}

final class GameView: MTKView, MTKViewDelegate {
    let game = Game()
    var renderer: Renderer!, audio: Audio!
    let hud = HUD(), rumble = Rumble()
    var keys = Set<UInt16>(), shift = false, last = CACurrentMediaTime(), frames = 0
    var padPrev: (a: Bool, m: Bool, l: Bool, r: Bool, u: Bool, d: Bool) = (false, false, false, false, false, false)
    var padY = false
    private var dts: [Float] = [], owed: Float = 0
    var fpsT = CACurrentMediaTime(), fpsN = 0, cpuMS = 0.0

    func setup() throws {
        renderer = try Renderer(world: game.world); device = renderer.dev
        colorPixelFormat = .bgra8Unorm_srgb; framebufferOnly = true; preferredFramesPerSecond = 60; delegate = self
        if let m = arg("--mood").flatMap({ Int($0) }) { game.moodIndex = m }
        game.onWorld = { [weak self] in self?.renderer.setWorld($0) }; game.onStages = { [weak self] in self?.renderer.preload($0) }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("mp3"), cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("mp3")
        let snd = [Bundle.main.resourceURL?.appendingPathComponent("audio"), cwd.deletingLastPathComponent().appendingPathComponent("audio")].compactMap { $0 }
        audio = Audio(audioDir: snd.first { FileManager.default.fileExists(atPath: $0.path) }, musicDir: [app, cwd].first { FileManager.default.fileExists(atPath: $0.path) })
        game.musicName = audio.musicName
        game.onEvent = { [weak self] e in guard let self else { return }; self.audio.event(e); if case .trick = e { self.audio.say(self.game.player.call) }; self.rumble.event(e, self.game) }; game.onBeep = { [weak self] in self?.audio.beep($0) }
    }
    @objc func openSite() { game.idle = 0; NSWorkspace.shared.open(HUD.site) }
    override func mouseDown(with e: NSEvent) {
        if game.splash > 0 { _ = game.wake(); return }
        if game.phase == .title && hud.hitsSite(convert(e.locationInWindow, from: nil), height: bounds.height) { openSite() }
    }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        if e.isARepeat { return }
        if game.wake() { return }
        keys.insert(e.keyCode)
        switch e.keyCode {
        case 36, 76: game.confirm()
        case 49 where game.phase == .title || game.phase == .finished || game.phase == .paused: game.confirm(); keys.remove(49)
        case 53, 35: game.pause()
        case 15: game.respawn()
        case 46: audio.music.toggle()
        case 9: audio.voice.toggle()
        case 45: audio.nextTrack(); game.musicName = audio.musicName; game.musicT = 0
        case 17 where game.phase == .title: audio.chooseMusic(e.modifierFlags.contains(.shift) ? -1 : 1); game.musicName = audio.musicName; game.musicT = 0
        case 5 where game.phase == .title: Language.toggle(); game.musicName = audio.musicName; game.moodT = 0; game.trackT = 0; game.musicT = 0; NSApp.mainMenu = (NSApp.delegate as? AppDelegate)?.makeMenu()
        case 3 where game.phase == .title: game.demoFromMenu()
        case 4 where game.phase == .title: openSite()
        case 7: audio.toggleShuffle(); game.musicName = audio.musicName; game.musicT = 0
        case 126, 13: game.select(-1)
        case 125, 1: game.select(1)
        case 123, 0: mood(-1)
        case 124, 2: mood(1)
        default: break
        }
    }
    func mood(_ s: Int) { if game.phase == .title { game.moodIndex = (game.moodIndex + s + Mood.all.count) % Mood.all.count; game.moodT = 0 } }
    override func keyUp(with e: NSEvent) { keys.remove(e.keyCode) }
    override func flagsChanged(with e: NSEvent) { shift = e.modifierFlags.contains(.shift) }
    func releaseAll() { keys.removeAll(); shift = false; if game.phase == .race && !game.demoMode { game.pause() } }

    private func controls() -> Controls {
        func k(_ c: UInt16...) -> Bool { c.contains { keys.contains($0) } }
        var c = Controls()
        c.steer = (k(124, 2) ? 1 : 0) - (k(123, 0) ? 1 : 0); c.pitch = (k(126, 13) ? 1 : 0) - (k(125, 1) ? 1 : 0)
        c.jump = k(49); c.boost = shift
        var behind = k(8)
        defer { game.lookBack = behind }
        c.grab = grabFor((k(38) ? 1 : 0) | (k(40) ? 2 : 0) | (k(37) ? 4 : 0) | (k(34) ? 8 : 0))
        c.uber = shift && c.grab > 0
        let ctl = GCController.current ?? GCController.controllers().first, padNow = ctl.flatMap { Pad($0) }
        rumble.attach(ctl); rumble.update(game, now: CACurrentMediaTime())
        game.pad = padNow?.kind
        if let p = padNow {
            let x = p.stick.x + p.cross.x, y = p.stick.y + p.cross.y
            if abs(x) > 0.15 { c.steer = clamp(x, -1, 1) }
            if abs(y) > 0.35 { c.pitch = clamp(y, -1, 1) }
            padButtons(&c, jump: p.down, square: p.left, l1: p.l1, r1: p.r1, l2: p.l2, r2: p.r2)
            if p.back { behind = true }
            if p.up && !padY { if game.phase == .race { game.respawn() } else { game.demoFromMenu(); padY = true; if game.demoMode { padPrev = (true, true, true, true, true, true); return Controls() } } }; padY = p.up
            if p.any || abs(p.stick.x) > 0.4 || abs(p.stick.y) > 0.4 {
                if game.wake() { padPrev = (true, true, true, true, true, true); return Controls() }
            }
            // ein einzelner Joy-Con hat kein Steuerkreuz: dort wählt der Stick; bei Nintendo bestätigt auch A (rechts)
            let v = p.kind == .single ? p.stick + p.cross : p.cross
            let now = (p.down || p.kind != .standard && p.right, p.menu, v.x < -0.5, v.x > 0.5, v.y > 0.5, v.y < -0.5)
            if now.0 && !padPrev.a && (game.phase == .title || game.phase == .finished || game.phase == .paused) { game.confirm() }
            if now.1 && !padPrev.m { game.pause() }
            if now.2 && !padPrev.l { mood(-1) }; if now.3 && !padPrev.r { mood(1) }; if now.4 && !padPrev.u { game.select(-1) }; if now.5 && !padPrev.d { game.select(1) }
            padPrev = now
        }
        return c
    }
    func mtkView(_ v: MTKView, drawableSizeWillChange s: CGSize) {}
    func draw(in v: MTKView) {
        let now = CACurrentMediaTime(), raw = Float(now - last); last = now
        // Der Bildschirm zeigt in festen Schritten von 1/60 s; die Messung schwankt um Millisekunden. Auf ganze Schritte runden, den Rest mitnehmen
        let steps = max(1, ((raw + owed) * 60).rounded()), dt = min(steps, 6) / 60; owed = clamp(owed + raw - dt, -0.012, 0.012)
        game.input = controls(); game.update(dt); audio.update(game)
        let f = game.frame(dt)
        let w = Int(drawableSize.width), h = Int(drawableSize.height)
        guard w > 0, h > 0 else { return }
        if frames % 2 == 0 || renderer.hudTex == nil { renderer.hudTex = hud.render(game, dev: renderer.dev, width: w, height: h) }
        frames += 1; fpsN += 1
        if args.contains("--fps"), let t = arg("--track").flatMap({ Int($0) }), game.phase == .title, !game.loading {      // Messfahrt im echten Fenster
            if frames == 1 { game.splash = 0; window?.setFrame(NSScreen.main!.visibleFrame, display: true); if t > 0 { game.select(t) } } else if frames > 90 && game.course.index == t { game.autoplay = true; game.start() }
        }
        if args.contains("--fps") { dts.append(raw * 1000); if dts.count == 120 { let j = zip(dts, dts.dropFirst()).map { abs($0 - $1) }.sorted(), q = dts.sorted(); print(String(format: "  Bildabstand %.1f / %.1f / %.1f ms, Schwankung Mitte %.1f, 90%% %.1f, höchstens %.1f, d %.0f", q[6], q[60], q[113], j[59], j[107], j.last!, game.player.d)); dts = [] } }
        if args.contains("--fps") && now - fpsT > 2 { print(String(format: "FPS %.1f bei %dx%d, GPU %.1f ms, Szene %.0f %%, CPU %.1f ms", Double(fpsN) / (now - fpsT), w, h, renderer.gpuMS, renderer.scale * 100, cpuMS)); fpsT = now; fpsN = 0 }
        cpuMS += ((CACurrentMediaTime() - now) * 1000 - cpuMS) * 0.05
        guard let d = currentDrawable else { return }
        renderer.draw(f, to: d.texture, present: d)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!, view: GameView!
    func makeMenu() -> NSMenu {
        let menu = NSMenu(), item = NSMenuItem(), sub = NSMenu(); menu.addItem(item); item.submenu = sub
        let site = sub.addItem(withTitle: tr("Projektseite auf GitHub", "Project page on GitHub"), action: #selector(GameView.openSite), keyEquivalent: ""); site.target = view
        let full = sub.addItem(withTitle: tr("Vollbild", "Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); full.keyEquivalentModifierMask = [.command, .control]
        sub.addItem(withTitle: tr("Lawine beenden", "Quit Lawine"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Lawine"; window.collectionBehavior = .fullScreenPrimary; window.delegate = self; window.isReleasedWhenClosed = false
        view = GameView(frame: window.contentLayoutRect)
        do { try view.setup() } catch { let a = NSAlert(); a.messageText = tr("Grafik konnte nicht gestartet werden", "Could not start graphics"); a.informativeText = "\(error)"; a.runModal(); NSApp.terminate(nil); return }
        if !args.contains(where: { $0.hasSuffix("test") || $0 == "--menu" }) { view.game.splash = Game.splashTime }
        NSApp.mainMenu = makeMenu()
        window.contentView = view; window.center(); window.makeKeyAndOrderFront(nil); window.makeFirstResponder(view); NSApp.activate(ignoringOtherApps: true)
        if args.contains("--keytest") { keyTest() }
    }
    func windowDidResignKey(_ n: Notification) { view?.releaseAll() }
    /// Tastaturtest im echten Fenster: Enter, Leertaste halten, lenken, Grab, Pause
    func keyTest() {
        func key(_ t: Double, _ c: UInt16, _ down: Bool) {
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
                let e = NSEvent.keyEvent(with: down ? .keyDown : .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: c)!
                window.sendEvent(e)
            }
        }
        func log(_ t: Double, _ s: String) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in let g = view.game, r = g.player
            print(String(format: "%@: %@ %@ d=%.0f lenk=%.2f spin=%.2f grab=%d", s, "\(g.phase)", "\(r.mode)", r.d, r.steerS, r.spinAcc, r.grab)) } }
        let T0 = 0.0; if args.contains("--boosttest") {      // Shift lange halten: Boost muss an und wieder aus gehen
            func sh(_ t: Double, _ on: Bool) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
                window.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: on ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!) } }
            func say(_ t: Double, _ s: String) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in let p = view.game.player; print(s, "Boost:", p.boosting, "Leiste:", p.meter, "km/h:", Int(p.speed * 3.6)) } }
            key(0.3, 36, true); key(0.4, 36, false); say(5, "vorher"); sh(6.5, true); say(8, "gehalten"); sh(9.5, false); say(11.5, "losgelassen")
            DispatchQueue.main.asyncAfter(deadline: .now() + 13) { exit(0) }; return
        }
        if args.contains("--voicetest") {      // spricht Beispiele; meldet fehlende Ansagen
            let a = view.audio!; print("fehlende Ansagen:", a.missingCalls); var t = 0.8
            for l in [["u1", "s1080", "boost"], ["g6", "b2"], ["g9", "s720", "perfect"]] {
                DispatchQueue.main.asyncAfter(deadline: .now() + t) { print("  ", l, String(format: "%.1f s", a.say(l))) }; t += 5
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + t) { exit(a.missingCalls.isEmpty ? 0 : 1) }; return
        }
        if args.contains("--musictest") {
            let old = UserDefaults.standard.string(forKey: "musik")
            for i in 0..<6 { key(0.5 + Double(i) * 0.4, 17, true); key(0.55 + Double(i) * 0.4, 17, false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8 + Double(i) * 0.4) { [self] in print("  T:", view.audio.status) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) { UserDefaults.standard.set(old, forKey: "musik"); exit(0) }; return
        }
        if args.contains("--griptest") {      // im Sprung J, dann J+I, dann K+L
            key(0.3, 36, true); key(0.4, 36, false); key(6.0, 49, true); key(6.7, 49, false)
            key(6.9, 38, true); key(7.25, 34, true); key(7.6, 38, false); key(7.62, 34, false); key(7.65, 40, true); key(7.67, 37, true); key(8.0, 40, false); key(8.0, 37, false)
            for (t, n) in [(7.2, "J"), (7.55, "J+I"), (7.95, "K+L"), (8.7, "losgelassen")] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in let r = view.game.player; print("  \(n):", grabNames[r.grab].isEmpty ? "-" : grabNames[r.grab], "\(r.mode)", "Punkte", r.airPoints) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 9) { exit(0) }; return
        }
        if args.contains("--langtest") {      // G schaltet um und wieder zurück, gespeicherte Wahl bleibt erhalten
            let old = UserDefaults.standard.string(forKey: "sprache")
            for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(i) * 0.6) { [self] in print("  Sprache:", Language.english ? "en" : "de", view.game.course.track.name, "|", NSApp.mainMenu?.items.first?.submenu?.items.last?.title ?? "-") }
                if i < 2 { key(0.8 + Double(i) * 0.6, 5, true); key(0.85 + Double(i) * 0.6, 5, false) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { UserDefaults.standard.set(old, forKey: "sprache"); exit(0) }; return
        }
        if args.contains("--demotest") {
            view.game.idle = Game.demoDelay - 1
            log(0.5, "Titel im Leerlauf"); log(3, "Demo?"); DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [self] in print("  Demo aktiv:", view.game.demoMode) }
            key(9, 49, true); key(9.1, 49, false); log(9.3, "nach Tastendruck"); DispatchQueue.main.asyncAfter(deadline: .now() + 9.5) { [self] in print("  Demo aktiv:", view.game.demoMode); exit(0) }; return
        }
        if args.contains("--menu") { key(0.3, 125, true); key(0.35, 125, false) }; _ = T0
        log(1, "Titel"); DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { [self] in print("  Strecke:", view.game.course.track.name, "lädt:", view.game.loading) }; key(1.2, 36, true); key(1.3, 36, false); log(1.5, "nach Enter")
        log(5.5, "Rennen"); key(5.6, 49, true); log(6.1, "Leertaste gehalten"); key(6.3, 49, false); key(6.35, 124, true); key(6.4, 38, true); log(6.8, "Sprung+rechts+J")
        key(6.9, 38, false); key(7.0, 124, false); key(7.6, 123, true); log(8.0, "links"); key(8.1, 123, false); key(8.3, 35, true); log(8.5, "Pause"); key(8.6, 36, true); log(8.8, "weiter")
        func shiftKey(_ t: Double, _ on: Bool) { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [self] in
            window.sendEvent(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: on ? .shift : [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56)!) } }
        shiftKey(8.9, true); log(9.2, "Shift"); DispatchQueue.main.asyncAfter(deadline: .now() + 9.2) { [self] in print("  Boost an:", view.game.player.boosting) }; shiftKey(9.3, false)
        key(9.4, 45, true); key(9.5, 49, true); key(9.5, 123, true); key(10.1, 49, false); key(10.12, 123, false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.0) { [self] in print("  Vorspannung:", view.game.player.prewind) }; log(10.3, "Sprung mit Vorspannung")
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) { print("Audio läuft:", self.view.audio.status); exit(0) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate; app.setActivationPolicy(.regular); app.run()
