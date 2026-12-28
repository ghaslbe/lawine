import simd
import Foundation

/// Die Lawine: läuft auf der Strecke hinter dem Spieler her
struct Slide {
    var on = false, over = false, front: Float = 0, fade: Float = 0, caught = 0, lastD: Float = 0
    /// Vorsprung in Metern
    var gap: Float = 999
}
struct Bolt { var pts: [[V3]] = []; var age: Float = 9 }

extension Game {
    static func slideStart(_ c: Course) -> Float { c.length * 0.17 }

    /// Läuft mit fester Schrittweite
    func hazards(_ h: Float) {
        course.time += h
        let L = course.length, p = player
        if course.track.theme == .avalanche && phase == .race && !slide.over {
            if !slide.on {
                if p.d > Self.slideStart(course) { slide.on = true; slide.front = p.d - 100; slide.lastD = p.d; notify(.slideStart) }
            } else {
                if abs(p.d - slide.lastD) > 25 { slide.front = p.d - max(slide.gap, 45) }        // Abkürzung über den Hang: Abstand bleibt
                slide.lastD = p.d; slide.gap = p.d - slide.front
                var v: Float = 27 + 4 * (p.d / L)
                let near = 52 + 20 * sin(course.time * 0.31); if slide.gap > near { v = max(v, p.speed + (slide.gap - near) * 0.35) }      // nie ganz abzuhängen, mal dichter, mal weiter
                if p.mode == .crash { v = min(v, 17) } else if slide.gap < 22 { v = min(v, max(p.speed + 1.5, 20)) }
                slide.front += v * h; slide.fade = min(1, slide.fade + h * 0.8)
                if slide.gap < 1.5 && p.mode != .crash { slide.caught += 1; p.bury(); slide.front = p.d - 62; slide.gap = 62; notify(.buried) }
                if p.d > L - 230 { slide.over = true; if slide.caught == 0 { p.score += 10000 }; notify(.escaped) }
                for r in rivals where r.d < slide.front + 6 && r.d < L - 250 { r.place(d: slide.front + 26, speed: 27) }
            }
        } else if slide.over { slide.fade = max(0, slide.fade - h * 0.25); slide.front += 12 * h * slide.fade }
        if course.track.theme == .storm {
            bolt.age += h; nextBolt -= h
            if nextBolt < 0 { nextBolt = roll(3.2, 8.5); strike() }
        }
    }
    /// Blitz schlägt neben der Piste ein
    func strike() {
        let d = player.d + roll(45, 170), s: Float = roll(0, 1) < 0.5 ? -1 : 1, lim = course.path.lim(d, s) - 6, x = clamp(course.center(d) + s * (course.halfW(d) + roll(9, 40)), -lim, lim)
        let foot = V3(x, course.terrain(x, d), -d); var main: [V3] = [foot], q = foot
        for _ in 0..<26 { q += V3(roll(-4.5, 4.5), roll(5, 9), roll(-4.5, 4.5)); main.append(q) }
        var all = [main]
        for _ in 0..<5 { let k = Int(roll(5, 22)); var a = main[k], b = [a]; let dir = roll(-1, 1) < 0 ? Float(-1) : 1; for _ in 0..<7 { a += V3(dir * roll(1.5, 6), roll(-6, 0.5), roll(-3, 3)); b.append(a) }; all.append(b) }
        bolt = Bolt(pts: all, age: 0); impact(foot); notify(.thunder(simd_length(foot - player.pos)))
    }
    var flash: Float {
        let a = bolt.age; guard course.track.theme == .storm, a < 0.9 else { return 0 }
        return exp(-a * 5.5) * (0.65 + 0.35 * sin(a * 75))
    }

    // MARK: Bild
    func wonders(_ f: inout Frame, _ dt: Float) {
        let c = course, eye = cam.eye, t = c.time, still = World.still
        func h(_ i: Int, _ k: Float) -> Float { let v = sin(Float(i) * 12.9898 + k * 78.233) * 43758.547; return v - floor(v) }
        // Lawine: rollende Brocken vorn, dahinter hochquellende Schneewolken
        if slide.fade > 0.01, slide.front > -50 {
            let A = slide.fade, F = slide.front, T = time
            for i in 0..<130 {
                let u = (T * (0.35 + 0.3 * h(i, 1)) + h(i, 2)).truncatingRemainder(dividingBy: 1), d = F + 4 - u * 13 + 2 * sin(Float(i)), w = c.halfW(d) + 16, x = clamp(c.center(d) + (h(i, 3) * 2 - 1) * w, -c.path.lim(d, -1) + 2, c.path.lim(d, 1) - 2), r = (0.35 + 1.5 * h(i, 4) * h(i, 4)) * A
                let y = c.terrain(x, d) + r * 0.5 + abs(sin(T * (4 + 4 * h(i, 5)) + Float(i))) * (1.5 + 2 * h(i, 6))
                f.list.add(i % 3 == 0 ? .box : .puff, trs(V3(x, y, -d), Quat(angle: T * 7 + Float(i), axis: safeNorm(V3(-1, h(i, 7) - 0.5, h(i, 8) - 0.5), UP)), V3(r, r * 0.8, r)), V3(0.92, 0.95, 1), 6)
            }
            for i in 0..<420 {
                let u = (T * (0.22 + 0.2 * h(i, 1)) + h(i, 2)).truncatingRemainder(dividingBy: 1), back = h(i, 9), d = F + 1 - back * back * 60 - u * 8, w = c.halfW(d) + 20
                let x = clamp(c.center(d) + (h(i, 3) * 2 - 1) * w, -c.path.lim(d, -1) + 1, c.path.lim(d, 1) - 1), up = (2 + 13 * smooth(0, 0.5, back)) * (0.25 + 0.75 * u), s = (2.2 + 5.5 * u + 4 * back) * (0.7 + 0.6 * h(i, 4)), p = V3(x + sin(T + Float(i)) * 1.2, c.terrain(x, d) + up, -d)
                let near = smooth(2, 9, simd_length(p - eye) - s * 0.4)
                f.parts.append(Part(ps: V4(p, s), c: V4(1, 1, 1, 0.42 * A * sin(.pi * min(u * 1.1 + 0.08, 1)) * lerp(0.25, 1, near))))
            }
            // Pulverschnee überholt den Fahrer, wenn sie dicht dran ist
            let close = smooth(45, 8, slide.gap) * A
            if close > 0.02 { for i in 0..<90 { let u = (T * 1.6 + h(i, 1)).truncatingRemainder(dividingBy: 1), fw = safeNorm(cam.target - cam.eye, V3(0, 0, -1)), sd = simd_cross(fw, UP), a = h(i, 2) * 6.28, r = 2.5 + 3.5 * h(i, 3)
                let p = eye + fw * (-3 + u * 17) + sd * (cos(a) * r * 1.5) + UP * (sin(a) * r * 0.8 - 0.4); f.parts.append(Part(ps: V4(p, 0.5 + 1.6 * u), c: V4(1, 1, 1, 0.34 * close * sin(.pi * u)))) } }
        }
        // Loren mit Erz und Laterne
        for q in c.carts where abs(q.d + eye.z) < 260 {
            let x = c.cartX(q, t), y = c.terrain(x, q.d), v = c.cartX(q, t + 0.05) - x, tilt = Quat(angle: atan2(c.terrain(x + 0.8, q.d) - c.terrain(x - 0.8, q.d), 1.6), axis: V3(0, 0, 1)), o = V3(x, y + 0.1, -q.d), iron = V3(0.26, 0.16, 0.11)
            func b(_ p: Prim, _ a: V3, _ s: V3, _ col: V3, _ m: Float = 1, _ r: Quat = World.still) { f.list.add(p, trs(o + tilt.act(a), tilt * r, s), col, m) }
            b(.box, V3(0, 1.05, 0), V3(2.5, 1.1, 1.7), iron); b(.box, V3(0, 1.62, 0), V3(2.75, 0.16, 1.95), iron * 1.5); b(.box, V3(0, 0.45, 0), V3(2.2, 0.2, 1.1), iron * 0.6)
            for sx in [Float(-0.8), 0.8] { for sz in [Float(-0.8), 0.8] { b(.cyl, V3(sx, 0.36, sz - 0.07), V3(0.34, 0.14, 0.34), V3(0.12, 0.12, 0.13), 1, Quat(angle: .pi / 2, axis: V3(1, 0, 0))); b(.box, V3(sx, 0.36, sz * 1.13), V3(0.5, 0.07, 0.04), V3(repeating: 0.4), 1, Quat(angle: -x * 2.6, axis: V3(0, 0, 1))) } }
            for i in 0..<9 { b(.puff, V3((h(i, 1) - 0.5) * 2, 1.75 + h(i, 2) * 0.35, (h(i, 3) - 0.5) * 1.2), V3(repeating: 0.38), i % 4 == 0 ? V3(0.2, 1.3, 0.7) : V3(0.13, 0.12, 0.13), i % 4 == 0 ? 3 : 1) }
            let e: Float = v >= 0 ? 1 : -1; b(.sphere, V3(e * 1.4, 1.35, 0), V3(repeating: 0.24), V3(2.6, 1.8, 0.7), 3); f.parts.append(Part(ps: V4(o + V3(e * 1.7, 1.4, 0), 1.6), c: V4(1, 0.65, 0.25, -0.12)))
        }
        // Wackelpudding
        for (i, j) in c.jellies.enumerated() where abs(j.d + eye.z) < 320 {
            let x = c.center(j.d) + j.u, a = t - c.jellyHit[i], w = a < 2.5 ? exp(-a * 2.2) * cos(a * 17) * 0.42 : 0.03 * sin(t * 3 + Float(i)), col = World.sweets[j.tone % 5], y = c.terrain(x, j.d)
            f.list.add(.sphere, trs(V3(x, y + 0.1, -j.d), still, V3(j.r * (1 + w * 0.4), 1.15 * (1 - w), j.r * (1 + w * 0.4))), col, 8)
            f.list.add(.sphere, trs(V3(x, y + 1.0 * (1 - w), -j.d), still, V3(j.r * 0.42, 0.42, j.r * 0.42)), V3(0.98, 0.96, 0.95), 6); f.list.add(.sphere, trs(V3(x, y + 1.6 * (1 - w), -j.d), still, V3(repeating: 0.34)), V3(0.85, 0.03, 0.06), 8)
        }
        // Windräder
        let spin = t * (1.1 + 0.1 * abs(c.wind(t)))
        for w in world.rotors where abs(w.p.z - eye.z) < 700 {
            f.list.add(.sphere, trs(w.p, still, V3(1.1, 1.1, 1.3)), V3(0.75, 0.10, 0.06))
            for k in 0..<3 { let q = Quat(angle: spin + w.a + Float(k) * 2.0944, axis: V3(0, 0, 1))
                for (y, l, b) in [(Float(0.2), Float(0.36), Float(1.25)), (0.52, 0.34, 0.85), (0.83, 0.34, 0.48)] { f.list.add(.box, trs(w.p + q.act(V3(0, y * w.r, 0.3)), q * Quat(angle: 0.25 * (1 - y), axis: UP), V3(b, l * w.r, 0.16)), k == 0 || y < 0.8 ? V3(0.84, 0.86, 0.88) : V3(0.75, 0.1, 0.06)) } }
        }
        // Leuchtfeuer: zwei drehende Strahlen
        for b in world.beacons where abs(b.z - eye.z) < 500 { for k in 0..<2 {
            let a = t * 0.8 + Float(k) * .pi, dir = V3(cos(a), -0.05, sin(a)), sd = simd_normalize(simd_cross(dir, eye - b)); func P(_ l: Float, _ s: Float, _ al: Float) -> Part { Part(ps: V4(b + dir * l + sd * s * (0.7 + l * 0.055), s), c: V4(0.5, 0.42, 0.28, -al - 0.0001)) }
            for i in 0..<5 { let l0 = Float(i) * 16, l1 = l0 + 16, q0 = 0.20 * (1 - Float(i) / 5), q1 = 0.20 * (1 - Float(i + 1) / 5), v = [P(l0, -1, q0), P(l0, 1, q0), P(l1, -1, q1), P(l1, 1, q1)]; f.trails += [v[0], v[1], v[2], v[1], v[3], v[2]] }
        } }
        // Blitz
        if bolt.age < 0.42 { let k = exp(-bolt.age * 6) * (0.6 + 0.4 * sin(bolt.age * 90)); for (n, l) in bolt.pts.enumerated() { for i in 1..<l.count {
            let a = l[i - 1], b = l[i], w = simd_normalize(simd_cross(b - a, eye - a)) * (n == 0 ? 0.55 : 0.26), col = V4(0.55, 0.7, 1, -max(k, 0.05))
            let v = [Part(ps: V4(a - w, -1), c: col), Part(ps: V4(a + w, 1), c: col), Part(ps: V4(b - w, -1), c: col), Part(ps: V4(b + w, 1), c: col)]; f.trails += [v[0], v[1], v[2], v[1], v[3], v[2]] } } }
        if c.track.theme == .mine { ghosts(&f, h) }
        for s in c.track.straits where abs((s.a + s.b) / 2 + eye.z) < 330 { whale(s, &f) }
    }
    private func ghosts(_ f: inout Frame, _ h: (Int, Float) -> Float) {
        let c = course, eye = cam.eye, first = max(2, Int((-eye.z - 30) / 75))
        for i in first..<first + 5 {
            let d = Float(i) * 75 + 14 * sin(time * 0.4 + Float(i)), s: Float = h(i, 1) < 0.5 ? -1 : 1, x = c.center(d) + s * (c.halfW(d) * 0.75 + 5 * sin(time * 0.33 + Float(i) * 2)), p = V3(x, c.terrain(x, d) + 2.2 + 0.5 * sin(time * 1.3 + Float(i)), -d), l = simd_length(p - eye)
            guard l < 190, d < c.length - 40 else { continue }
            let a = smooth(3, 12, l) * (0.7 + 0.3 * sin(time * 2 + Float(i)))
            for k in 0..<13 { let u = Float(k) / 12, sway = sin(time * 2.4 - u * 5 + Float(i)) * u * 0.55; f.parts.append(Part(ps: V4(p + V3(sway, 0.9 - u * 2.6, 0.2 * u), 0.95 - 0.45 * u), c: V4(0.25, 0.85, 0.62, -0.17 * a * (1 - u * 0.7)))) }
            for e in [Float(-1), 1] { f.parts.append(Part(ps: V4(p + V3(sin(time * 1.6 + Float(i)) * 0.9 - e * 0.55, 0.3, 0.15), 0.4), c: V4(0.25, 0.85, 0.62, -0.17 * a))) }
            let to = safeNorm(eye - p, UP), sd = safeNorm(simd_cross(to, UP), V3(1, 0, 0)); for e in [Float(-1), 1] { f.parts.append(Part(ps: V4(p + UP * 0.95 + to * 0.7 + sd * e * 0.27, 0.23), c: V4(0, 0.015, 0.02, 0.95 * a))) }; f.parts.append(Part(ps: V4(p + UP * 0.45 + to * 0.7, 0.26), c: V4(0, 0.015, 0.02, 0.9 * a)))
        }
    }
    static let whaleT: Float = 7.5
    /// Der Wal springt neben den Schollen aus dem Wasser
    private func whale(_ s: Strait, _ f: inout Frame) {
        let c = course, n = Int(floor(c.time / Self.whaleT)), u = c.time / Self.whaleT - Float(n); guard u < 0.36 else { return }
        let a = u / 0.36 * .pi, sd: Float = n % 2 == 0 ? 1 : -1, d0 = clamp(-cam.eye.z + 62, s.a + 45, s.b - 45), y = c.seaY(s)
        if whaleN != n { whaleN = n; whaleD = d0; whaleWet = 0; if phase == .race { notify(.whale) } }
        let d = whaleD - 9 + 18 * u / 0.36, x = c.center(whaleD) + sd * (c.halfW(whaleD) + 21), pos = V3(x, y - 5.5 + 12 * sin(a), -d), q = Quat(angle: cos(a) * 1.0, axis: V3(1, 0, 0)), ink = V3(0.055, 0.075, 0.11), pale = V3(0.72, 0.76, 0.80)
        func b(_ p: Prim, _ o: V3, _ z: V3, _ col: V3, _ m: Float = 1, _ r: Quat = World.still) { f.list.add(p, trs(pos + q.act(o), q * r, z), col, m) }
        b(.sphere, V3(0, 0, -1.5), V3(1.9, 1.75, 5.2), ink); b(.sphere, V3(0, -0.35, -2.2), V3(1.65, 1.6, 4.4), pale); b(.sphere, V3(0, 0.25, 2.8), V3(1.1, 1.05, 3.8), ink); b(.sphere, V3(0, 0.5, 5.6), V3(0.55, 0.55, 2.2), ink)
        for i in 0..<7 { b(.box, V3((Float(i) - 3) * 0.36, -1.78 + 0.05 * abs(Float(i) - 3) * abs(Float(i) - 3), -2.8), V3(0.07, 0.12, 5), V3(0.35, 0.4, 0.46)) }
        for e in [Float(-1), 1] {
            b(.sphere, V3(e * 1.5, 0.75, 7.4), V3(1.6, 0.14, 0.75), ink, 1, Quat(angle: e * 0.5, axis: UP)); b(.sphere, V3(e * 3.1, -0.5, -2.2), V3(2.3, 0.18, 0.7), i2(e), 1, Quat(angle: -e * 0.55, axis: V3(0, 0, 1)) * Quat(angle: e * -0.4, axis: UP)); b(.sphere, V3(e * 1.62, 0.1, -4.6), V3(0.12, 0.14, 0.14), V3(repeating: 0.9))
        }
        b(.gem, V3(0, 1.3, 1.6), V3(0.25, 0.9, 0.8), ink)
        let stage = u < 0.05 ? 0 : u > 0.27 ? 2 : 1
        if stage != 1 && phase != .paused { water(V3(x, y + 0.3, -d + (stage == 0 ? -3 : -4)), stage == 0 ? 9 : 22) }
    }
    private func i2(_ e: Float) -> V3 { V3(0.30, 0.34, 0.40) }
}
