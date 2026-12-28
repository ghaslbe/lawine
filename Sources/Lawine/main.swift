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
                p.place(d: d, speed: v); p.pos.x = r.pts[k].x + off - (d < r.d0 ? t.x / 3 * (r.d0 - d) : 0); p.pos.y = c.ground(p.pos.x, d, c.terrain(p.pos.x, d)).h; p.prevPos = p.pos; p.heading = h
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
                    for e in p.events { if case .clang = e { clangs += 1 }; if case .scrape(let v) = e { grazed = true; if v > Rider.railCrash.speed && a > 0.7 { soft += 1; print("  \(c.track.name): quer dagegen ohne Sturz bei \(Int(p.d))") } } }; p.events.removeAll()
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
            if edge > 480 && (gain < Float(edge) / 240 * 5 || worst > 8) { slow += 1; print("  \(c.track.name): am Rand zu langsam, Start \(Int(d0)) Seite \(Int(s)), \(Int(gain)) m in \(edge / 240) s, \(Int(worst)) m drüber") }
            along += Float(edge) / 240
        } }
        print("\(c.track.name): \(runs) Fahrten, \(reset)-mal versetzt, \(slow)-mal hängen geblieben, zusammen \(Int(along)) s am Rand"); bad += reset + slow
    }
    exit(bad == 0 ? 0 : 1)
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
    while g.phase != .finished && g.clock < 300 {
        g.update(1 / 60); vmax = max(vmax, g.player.speed); if g.player.mode == .air { air += 1 / 60 }
        if g.player.d - ld > 12 { jumps.append("\(Int(ld))->\(Int(g.player.d))") }; way += min(12, g.player.d - ld); ld = g.player.d
        if g.player.crashes != lastCrash { lastCrash = g.player.crashes; print(String(format: "%6.1fs  d=%4.0f  STURZ", g.clock, g.player.d)) }
        if g.player.pos.x.isNaN { print("NaN!"); exit(1) }
    }
    print("Fertig: \(g.phase == .finished) Zeit \(fmtTime(g.clock)) Platz \(g.finalPlace) Punkte \(g.player.score) Tricks \(tricks) Rails \(rails) Buchstaben \(letters) Stürze \(g.player.crashes) vmax \(Int(vmax * 3.6)) km/h Luft \(air)s längster \(g.player.bestAir)s")
    if args.contains("--idle") { print("  ohne Eingabe, Weg \(Int(way)) m, Sprünge in d: \(jumps)") }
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
// Bilder: --shots ordner --at 5,12,30 --track 0-13 --mood 0-11 [--title | --demo]
if let dir = arg("--shots") {
    let dir_ = dir
    let g = Game(track: Int(arg("--track") ?? "0")!), R = try Renderer(world: g.world), hud = HUD()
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
    if let ds = arg("--atd") {
        var f = Frame(), cpu = 0.0, frames = 0, worst = 0.0
        for s in ds.split(separator: ",").compactMap({ Float($0) }) {
            while g.player.d < s && g.phase != .finished { let t0 = CACurrentMediaTime(); g.update(1 / 60); f = g.frame(1 / 60); let ms = (CACurrentMediaTime() - t0) * 1000; cpu += ms; worst = max(worst, ms); frames += 1; if ms > 6 && args.contains("--slow") { print(String(format: "  langsam %.1f ms Bild %d d=%.0f Sterne %d Funken %d", ms, frames, g.player.d, g.party.stars.count, f.parts.count)) } }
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
    var fpsT = CACurrentMediaTime(), fpsN = 0, cpuMS = 0.0

    func setup() throws {
        renderer = try Renderer(world: game.world); device = renderer.dev
        colorPixelFormat = .bgra8Unorm_srgb; framebufferOnly = true; preferredFramesPerSecond = 60; delegate = self
        if let m = arg("--mood").flatMap({ Int($0) }) { game.moodIndex = m }
        game.onWorld = { [weak self] in self?.renderer.setWorld($0) }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("mp3"), cwd = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("mp3")
        let snd = [Bundle.main.resourceURL?.appendingPathComponent("audio"), cwd.deletingLastPathComponent().appendingPathComponent("audio")].compactMap { $0 }
        audio = Audio(audioDir: snd.first { FileManager.default.fileExists(atPath: $0.path) }, musicDir: [app, cwd].first { FileManager.default.fileExists(atPath: $0.path) })
        game.musicName = audio.musicName
        game.onEvent = { [weak self] e in guard let self else { return }; self.audio.event(e); if case .trick = e { self.audio.say(self.game.player.call) }; self.rumble.event(e, self.game) }; game.onBeep = { [weak self] in self?.audio.beep($0) }
    }
    override func mouseDown(with e: NSEvent) { if game.splash > 0 { _ = game.wake() } }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.contains(.command) { super.keyDown(with: e); return }
        if e.isARepeat { return }
        if game.wake() { return }
        keys.insert(e.keyCode)
        switch e.keyCode {
        case 36, 76: game.confirm()
        case 49 where game.phase == .title || game.phase == .finished: game.confirm(); keys.remove(49)
        case 53, 35: game.pause()
        case 15: game.respawn()
        case 46: audio.music.toggle()
        case 9: audio.voice.toggle()
        case 45: audio.nextTrack(); game.musicName = audio.musicName; game.musicT = 0
        case 17 where game.phase == .title: audio.chooseMusic(e.modifierFlags.contains(.shift) ? -1 : 1); game.musicName = audio.musicName; game.musicT = 0
        case 5 where game.phase == .title: Language.toggle(); game.musicName = audio.musicName; game.moodT = 0; game.trackT = 0; game.musicT = 0; NSApp.mainMenu = (NSApp.delegate as? AppDelegate)?.makeMenu()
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
            if p.up && !padY && game.phase == .race { game.respawn() }; padY = p.up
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
        let now = CACurrentMediaTime(), dt = Float(now - last); last = now
        game.input = controls(); game.update(dt); audio.update(game)
        let f = game.frame(dt)
        let w = Int(drawableSize.width), h = Int(drawableSize.height)
        guard w > 0, h > 0 else { return }
        if frames % 2 == 0 || renderer.hudTex == nil { renderer.hudTex = hud.render(game, dev: renderer.dev, width: w, height: h) }
        frames += 1; fpsN += 1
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
        let full = sub.addItem(withTitle: tr("Vollbild", "Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f"); full.keyEquivalentModifierMask = [.command, .control]
        sub.addItem(withTitle: tr("Lawine beenden", "Quit Lawine"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }
    func applicationDidFinishLaunching(_ n: Notification) {
        NSApp.mainMenu = makeMenu()
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 720), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Lawine"; window.collectionBehavior = .fullScreenPrimary; window.delegate = self; window.isReleasedWhenClosed = false
        view = GameView(frame: window.contentLayoutRect)
        do { try view.setup() } catch { let a = NSAlert(); a.messageText = tr("Grafik konnte nicht gestartet werden", "Could not start graphics"); a.informativeText = "\(error)"; a.runModal(); NSApp.terminate(nil); return }
        if !args.contains(where: { $0.hasSuffix("test") || $0 == "--menu" }) { view.game.splash = Game.splashTime }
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
