import simd
import Foundation

/// Geschwungene Landschaft: die Piste ist eine Kette von Schneerinnen mit hohen, überhöhten Wänden,
/// die Schanzen sind Buckel im Schnee, dazu Riesenbäume, umgestürzte Stämme und Felsschluchten.
struct Span {
    var a: Float, b: Float
    func window(_ d: Float, _ ramp: Float) -> Float { smooth(a, a + ramp, d) * (1 - smooth(b - ramp, b, d)) }
}

/// Runder Hügel im Hang
struct Hill { var d: Float; var x: Float; var r: Float; var h: Float }

extension Course {
    var flow: Bool { track.theme == .flow }
    func twin(_ d: Float) -> Float { track.twins.reduce(0) { max($0, $1.window(d, 45)) } }
    func canyon(_ d: Float) -> Float { track.canyons.reduce(0) { max($0, $1.window(d, 28)) } }
    /// Start- und Zieldorf bleiben flach
    func alive(_ d: Float) -> Float { smooth(100, 190, d) * (1 - smooth(length - 150, length - 55, d)) }

    /// Wandhöhe links/rechts und Querneigung je Meter: hoch nur an der Außenseite der Kurven, sonst offener Hang
    func flowTable() -> [V3] {
        let seed = Float(track.seed) * 3.7
        let raw = (0...Int(maxD) + 60).map { i -> V3 in
            let d = Float(i), k = (center(d + 14) + center(d - 14) - 2 * center(d)) / 196 + path.kappa(d), live = alive(d), can = canyon(d)
            func wall(_ s: Float) -> Float { lerp(10.5 * smooth(0.002, 0.009, -k * s), 10, can) * live }
            let v = 0.8 + 0.4 * noise(d / 75 + seed, 3.5)
            return V3(wall(-1) * v, wall(1) * v, clamp(path.kappa(d) * 80, -1, 1) * 0.17)
        }
        // Kurven beginnen schlagartig, der Schnee nicht: über gut 50 m glätten
        return soft(soft(raw, 14), 14)
    }
    func soft(_ a: [V3], _ m: Int) -> [V3] {
        var sum = [V3()]; for v in a { sum.append(sum.last! + v) }
        return a.indices.map { let l = max($0 - m, 0), h = min($0 + m, a.count - 1); return (sum[h + 1] - sum[l]) / Float(h - l + 1) }
    }
    /// Der offene Berg als eine einzige Schneefläche in der gebogenen Welt: auf der Piste vorgegeben, dazwischen glatt aufgespannt
    /// (wie eine Haut über den Pistenstücken). Dadurch gibt es zwischen benachbarten Hängen keine Naht.
    func openField() -> Field {
        let step: Float = 6, from: Float = -90, to = maxD + 50
        var lo = V2(1e9, 1e9), hi = -lo
        for d in stride(from: from, through: to, by: 10) { let w = path.bend(V3(0, 0, -d)), q = V2(w.x, w.z); lo = simd_min(lo, q); hi = simd_max(hi, q) }
        lo -= 260; hi += 260
        let nx = Int((hi.x - lo.x) / step) + 2, nz = Int((hi.y - lo.y) / step) + 2, n = nx * nz
        var h = [Float](repeating: 0, count: n), hit = [Float](repeating: 0, count: n), far = [Float](repeating: 260, count: n), guess = h
        for d in stride(from: from, through: to, by: 2) {
            let c = center(d), r = halfW(d) + 7
            for u in stride(from: -r, through: r, by: 2) {
                let w = path.bend(V3(c + u, 0, -d)), k = Int((w.z - lo.y) / step + 0.5) * nx + Int((w.x - lo.x) / step + 0.5)
                h[k] += flowPiste(c + u, d); hit[k] += 1
            }
        }
        for d in stride(from: from, through: to, by: 6) {      // Abstand zum nächsten Pistenrand und dessen Höhe als Startwert
            let w = path.bend(V3(center(d), 0, -d)), cx = Int((w.x - lo.x) / step), cz = Int((w.z - lo.y) / step), b = base(d), r = halfW(d), m = 60
            for z in max(0, cz - m)...min(nz - 1, cz + m) { for x in max(0, cx - m)...min(nx - 1, cx + m) {
                let q = simd_length(V2(lo.x + Float(x) * step - w.x, lo.y + Float(z) * step - w.z)) - r
                if q < far[z * nx + x] { far[z * nx + x] = q; guess[z * nx + x] = b }
            } }
        }
        for k in 0..<n { h[k] = hit[k] > 0 ? h[k] / hit[k] : guess[k] }
        let pull = step * step / (130 * 130)      // hält die Höhe beim nächsten Pistenstück, sonst zöge ein ferner, höherer Hang alles mit hoch
        h.withUnsafeMutableBufferPointer { h in      // Laplace-Gleichung, Überrelaxation
            for _ in 0..<260 { for z in 0..<nz { for x in 0..<nx {
                let k = z * nx + x; if hit[k] > 0 { continue }
                let a = h[z * nx + max(x - 1, 0)] + h[z * nx + min(x + 1, nx - 1)] + h[max(z - 1, 0) * nx + x] + h[min(z + 1, nz - 1) * nx + x]
                h[k] += 1.86 * ((a + pull * guess[k]) / (4 + pull) - h[k])
            } } }
        }
        return Field(lo: lo, step: step, nx: nx, nz: nz, v: zip(h, far).map { V2($0, max($1, 0)) })
    }
    /// Breite, runde Hügel: auf der Innenseite jeder Kurve und locker am Hang verteilt
    func flowHills() -> [Hill] {
        var g = RNG(track.seed &* 5501 &+ 3), r: [Hill] = [], d: Float = 190
        while d < length - 170 {
            let k = center(d + 14) + center(d - 14) - 2 * center(d), rad = g.range(27, 40)
            let inner: Float = abs(k) > 1.4 ? (k > 0 ? 1 : -1) : (g.next() < 0.5 ? -1 : 1), u = inner * (abs(k) > 1.4 ? g.range(30, 42) : g.range(34, 74))
            if canyon(d) == 0 && !path.turning(d, 30, 10) && path.inside(center(d) + u, d, rad + 4) { r.append(Hill(d: d, x: center(d) + u, r: rad, h: rad * g.range(0.17, 0.25))) }
            if g.next() < 0.7 { let e = d + g.range(10, 40), v = -inner * g.range(66, 100), q = g.range(26, 44); if path.inside(center(e) + v, e, q + 4) { r.append(Hill(d: e, x: center(e) + v, r: q, h: q * g.range(0.15, 0.23))) } }
            d += g.range(48, 80)
        }
        // die Direktlinie quer durch die S-Kurven bleibt frei
        return r.filter { q in altCenter(q.d).map { abs(q.x - $0) > q.r * 0.75 + 8 } ?? true }
    }
    /// Piste mit überhöhten Kurven, bis knapp über den Rand hinaus
    func flowPiste(_ x: Float, _ d: Float) -> Float {
        let c = center(d), u = x - c, a = abs(u), w = halfW(d), t = a - w
        let f = clamp(d, 0, Float(flowWalls.count) - 1.01), i = Int(f), row = flowWalls[i] + (flowWalls[i + 1] - flowWalls[i]) * (f - Float(i))
        let H = u < 0 ? row.x : row.y, live = alive(d)
        var h = base(d) + (noise(x / 26, d / 26) - 0.5) * 0.25
        h -= row.z * clamp(u, -w - 7, w + 7)
        h += (noise(x / 95 + 3, d / 105) - 0.5) * 9 * live
        // überhöhte Kurve: langer, weicher Anlauf bis zur runden Kante
        let s = pow(clamp((t + 21) / 28, 0, 1), 1.25); h += H * s * s * (3 - 2 * s)
        let tw = twin(d); if tw > 0 { h += 5.5 * tw * (1 - smooth(0, 20, a)) }      // flacher Rücken teilt den Hang
        return h
    }
    func flowMeadow(_ x: Float, _ d: Float, _ L: Float) -> Float {
        let t = abs(x - center(d)) - halfW(d), m = smooth(-3, 9, t); var h = m < 1 ? flowPiste(x, d) : 0, calm: Float = 1
        if m > 0 {
            let w = path.bend(V3(x, 0, -d)), q = field.at(w.x, w.z), live = alive(d)
            calm = 1 - 0.8 * smooth(60, 110, q.y)
            var o = q.x + (noise(w.x / 80 + 7, w.z / 90) - 0.5) * 13 * smooth(4, 45, q.y) * calm * live + (noise(w.x / 26, w.z / 26) - 0.5) * 0.3
            o -= smooth(120, 185, q.y) * 220      // Rand der Welt
            o -= smooth(92, 158, t) * smooth(172, 189, path.lim(d, x)) * 260      // ohne Nachbarhang fällt das Gelände außen in den Nebel ab
            h = lerp(h, o, m)
        }
        let b = Int(max(d, 0) / 16)
        if b < hillBins.count { for i in hillBins[b] {
            let q = hills[i], m = ((x - q.x) * (x - q.x) + (d - q.d) * (d - q.d)) / (q.r * q.r); if m < 1 { h += q.h * (1 - m) * (1 - m) * calm }
        } }
        return h + mounds(x, d)
    }
    /// Innenseite einer Kehre: hier kürzt man ab, also wenig Bäume, keine Felsen und Häuser
    func cutZone(_ x: Float, _ d: Float) -> Bool {
        flow && path.turns.contains { d > $0.a - 75 && d < $0.b + 75 && ($0.k > 0) == (x > center(d)) }
    }
    /// Schanzen als Schneebuckel: steigen sanft aus der Rinne und brechen hinter der Kante ab
    func mounds(_ x: Float, _ d: Float) -> Float {
        let b = Int(d / 16); guard d > 0, b < moundBins.count else { return 0 }
        var h: Float = 0
        for i in moundBins[b] {
            let k = kickers[i], e = d - k.d; guard e > -k.len, e < 11 else { continue }
            let u = abs(x - kickerX(k, d)) / k.halfW; guard u < 1 else { continue }
            let p: Float = e <= 0 ? pow(1 + e / k.len, 1.8) : 1 - smooth(0, 11, e)
            h += k.h * p * (1 - smooth(0.35, 1, u))
        }
        return h
    }
    func flowKickers() -> [Kicker] {
        var g = RNG(track.seed &* 7919), r: [Kicker] = [], d: Float = 205, side: Float = 1, n = 0
        func add(_ d: Float, _ u: Float, _ w: Float, _ l: Float, _ h: Float) { r.append(Kicker(d: (d / 2).rounded() * 2, u: u, halfW: w, len: l, h: h, soft: true)) }
        for p in track.drops { add(p + 8, 0, 14, 20, g.range(1.8, 2.4)) }
        while d < length - 200 {
            if path.turning(d, 48, 8) || track.drops.contains(where: { d > $0 - 60 && d < $0 + 105 }) { d += 8; continue }
            // quer zur Falllinie oder auf einem Hügel springt es sich schlecht
            if abs(heading(d)) > 0.42 { d += 6; continue }
            let w = halfW(d), x = g.next()
            func spot(_ e: Float, _ u: Float, _ hw: Float, _ l: Float, _ h: Float) {
                if hills.contains(where: { q in let y = center(e) + u - q.x, z = e - q.d; return y * y + z * z < q.r * q.r * 0.55 }) { return }
                add(e, u, hw, l, h)
            }
            if twin(d) > 0.6 { spot(d, -w * 0.55, 10, 22, 3.2); spot(d + 6, w * 0.55, 10, 22, 3.2) }
            else if n % 3 == 0 { spot(d, 0, 14, 26, g.range(3.3, 3.9)); if x < 0.5 { spot(d + 16, side * w * 0.68, 8, 19, 3) } }
            else if x < 0.45 { spot(d, -w * 0.5, 10, 20, 3.2); spot(d + 12, w * 0.45, 11, 22, 3.6) }
            else if x < 0.8 { spot(d, side * w * 0.35, 12, 23, 3.9); spot(d + 22, -side * w * 0.6, 8, 18, 2.9); side = -side }
            else { spot(d, 0, 30, 20, 2.0); spot(d + 44, 0, 30, 20, 2.2); d += 44 }
            n += 1; d += g.range(track.gap.lowerBound, track.gap.upperBound)
        }
        add(length - 130, 0, 12, 24, 4.8)
        // Abkürzung: im Innenfeld jeder Kurve ein flacher Absprung auf der Direktlinie
        for e in track.esses { for c in stride(from: e.a + e.period / 4, to: e.b - 40, by: e.period / 2) {
            r.append(Kicker(d: (c / 2).rounded() * 2, u: 0, halfW: 9, len: 20, h: 2.1, alt: true, soft: true))
        } }
        r = r.filter { !path.turning($0.d, 48, 4) }
        // hohe Rampen draußen am Hang, abwechselnd links und rechts, ein paar auch am Pistenrand
        var e: Float = 250, s: Float = 1, m = 0
        while e < length - 230 {
            let u = s * (halfW(e) + (m % 3 == 2 ? -12 : g.range(-4, 9))), x = center(e) + u
            // steht die Rampe quer zum Hang, rutscht man seitlich herunter
            func tilt(_ q: Float) -> Float { abs(terrain(x + 7, q) - terrain(x - 7, q)) }
            let clear = !path.turning(e, 34, 6) && max(tilt(e - 30), tilt(e - 15), tilt(e)) < 4 && canyon(e) < 0.05 && canyon(e + 50) < 0.05 && !track.drops.contains { e > $0 - 50 && e < $0 + 110 }
                && path.inside(x, e, 24) && path.inside(x, e + 45, 20) && abs(heading(e)) < 0.45
                && !r.contains { abs($0.d - e) < 50 && abs(kickerX($0, e) - x) < $0.halfW + 13 }
                && !hills.contains { q in let y = x - q.x, z = e - q.d; return y * y + z * z < q.r * q.r * 0.7 }
            if clear { r.append(Kicker(d: (e / 2).rounded() * 2, u: u, halfW: 10, len: 19, h: g.range(5.2, 6.2), soft: true)); m += 1; s = -s; e += 95 } else { s = -s; if s > 0 { e += 6 } }
        }
        return r.sorted { $0.d < $1.d }
    }
    /// Umgestürzte Stämme: gerade, liegen auf oder ragen schräg nach oben hinaus
    func flowLogs(_ taken: [Rail]) -> [Rail] {
        var g = RNG(track.seed &* 1327 &+ 9), out: [Rail] = [], d: Float = 170, side: Float = 1, n = 0
        while d < length - 170 {
            let l = (g.range(27, 45) / 3).rounded() * 3, b = d + l, w = halfW(d), rad = g.range(0.42, 0.62)
            let u0 = side * w * g.range(0.08, 0.62), x0 = center(d) + u0, x1 = center(b) + u0 + g.range(-3.5, 3.5)
            let lift = n % 3 == 0 ? g.range(3, 4.6) : g.range(0.8, 1.8), y0 = terrain(x0, d) + 0.4; var y1 = terrain(x1, b) + lift, ok = !path.turning(d, 10, 10) && !path.turning(b, 10, 10)
            // Anfang nur dort, wo man geradeaus drauffahren kann: kein Buckel, keine steile Wand
            if abs(terrain(x0 + 1.5, d) - terrain(x0 - 1.5, d)) > 1 || terrain(x0, d - 4) + terrain(x0, d + 6) * 0.67 - terrain(x0, d) * 1.67 < -0.25 { ok = false }
            func at(_ e: Float) -> (x: Float, f: Float) { let f = (e - d) / l; return (x0 + (x1 - x0) * f, f) }
            for e in stride(from: d + 6, through: b, by: 1.5) { let q = at(e), need = terrain(q.x, e) + 0.3 - (y0 + (y1 - y0) * q.f); if need > 0 { y1 += need / q.f } }
            if y1 > terrain(x1, b) + 6.5 { ok = false }
            for k in kickers where b > k.d - k.len - 10 && d < k.d + 26 {
                for e in stride(from: max(d, k.d - k.len - 10), through: min(b, k.d + 26), by: 2) where abs(at(e).x - kickerX(k, e)) < k.halfW + 1 { ok = false }
            }
            if ok && (taken + out).contains(where: { q in q.d1 > d - 7 && q.d0 < b + 7 && q.pts.contains { -$0.z > d - 7 && -$0.z < b + 7 && abs($0.x - at(-$0.z).x) < 6 } }) { ok = false }
            if ok {
                let p = stride(from: d, through: b + 0.1, by: 3).map { e -> V3 in let q = at(e); return V3(q.x, y0 + (y1 - y0) * q.f, -e) }
                out.append(Rail(pts: p, d0: d, d1: b, r: rad, log: true)); n += 1; side = -side; d += g.range(40, 85)
            } else { d += 6; if g.next() < 0.5 { side = -side } }
        }
        return out
    }
    /// Farbe im Schnee: orange Balken vor den Absprüngen, ein einzelner Streifen auf drei Viertel Höhe in den Kurvenwänden.
    /// coord = Meter bis zur Kante oder Höhe in der Wand, daraus macht der Shader Streifen
    func flowPaint(_ x: Float, _ d: Float) -> (c: V4, coord: Float) {
        for k in kickers where d > k.d - 20 && d <= k.d + 0.5 && k.h > 2.5 {
            let s = k.d - d, hw = k.halfW * 0.8 * max(0, 1 - s / 18) + 0.4, a = 1 - smooth(hw - 1.2, hw + 1.2, abs(x - kickerX(k, d)))
            if a > 0 || abs(x - kickerX(k, d)) < k.halfW { return (V4(V3(1, 0.36, 0.02) * a, a), s) }
        }
        let t = abs(x - center(d)) - halfW(d); guard t > -20, t < 8 else { return (V4(), t) }
        let side: Float = x > center(d) ? 1 : -1
        for r in rails where r.wall && d > r.d0 - 14 && d < r.d1 + 14 && (r.pts[0].x > center(r.d0)) == (side > 0) {
            let a = smooth(-18, -11, t) * (1 - smooth(4.6, 6.2, t)) * smooth(r.d0 - 14, r.d0 + 4, d) * (1 - smooth(r.d1 - 10, r.d1 + 1, d))
            let pink = r.bend > 0 ? smooth(r.d0, r.d1, d) * 0.8 : 0
            return (V4(simd_mix(V3(0.02, 0.36, 0.92), V3(0.95, 0.12, 0.42), V3(repeating: pink)) * a, a), t)
        }
        return (V4(), t)
    }
}

extension World {
    /// Riesenbaum mit rotem Polster; Pfeile zeigen zur Piste
    func giant(_ t: Tree) {
        let p = t.pos, h = t.h, r = t.r, q = Quat(angle: dice.range(0, 6.28), axis: UP), bark = simd_mix(V3(0.17, 0.115, 0.085), V3(0.13, 0.10, 0.09), V3(repeating: dice.next()))
        let lean = V3(dice.range(-0.025, 0.025), 1, dice.range(-0.025, 0.025)) * h
        for k in 0..<4 { let f = Float(k) * 0.23; statics.limb(p + lean * f - UP * (k == 0 ? 1.5 : 0), p + lean * (f + 0.235), r * (1 - f * 0.95), bark, 1, caps: false) }
        for k in 0..<9 {        // Borke: senkrechte Rippen
            let a = Float(k) * 0.698 + dice.range(-0.15, 0.15), o = V3(cos(a), 0, sin(a)) * r * 0.93
            statics.limb(p + o - UP, p + lean * 0.5 + o * 0.52, r * dice.range(0.10, 0.19), bark * dice.range(0.5, 1.35), 1, caps: false)
        }
        for k in 0..<6 { let a = Float(k) * 1.047 + dice.next() * 0.5; statics.limb(p + V3(cos(a) * r * 0.5, 1.5, sin(a) * r * 0.5), p + V3(cos(a) * r * 1.9, -0.7, sin(a) * r * 1.9), r * 0.34, bark, 1) }
        let col = simd_mix(V3(0.028, 0.075, 0.062), V3(0.045, 0.095, 0.050), V3(repeating: dice.next()))
        statics.add(.fir, trs(p + lean * 0.36, q, V3(h * 0.52, h * 0.70, h * 0.52)), col, 9)
        statics.add(.fir, trs(p + lean * 0.52, Quat(angle: 1.1, axis: UP) * q, V3(h * 0.40, h * 0.52, h * 0.40)), col * 1.2, 9)
        for k in 0..<5 {        // kahle Äste am unteren Stamm
            let a = Float(k) * 2.4 + dice.next(), o = p + lean * (0.16 + 0.05 * Float(k)), l = dice.range(1.2, 3), e = o + V3(cos(a) * (r + l), -0.25 * l, sin(a) * (r + l))
            statics.limb(o, e, 0.09, bark, 1, caps: false)
        }
        guard course.offTrack(p.x, -p.z) < 9, dice.next() < 0.75 else { return }
        let top: Float = 3.7, R = r + 0.32, toward: Float = p.x > course.center(-p.z) ? -1 : 1
        statics.limb(p - UP * 0.6, p + UP * top, R, V3(0.72, 0.045, 0.03), 1, caps: false)
        for y in [Float(0.35), top] { statics.limb(p + UP * (y - 0.1), p + UP * (y + 0.1), R + 0.05, V3(0.30, 0.02, 0.02), 1, caps: false) }
        for k in 0..<2 { for s in [Float(-1), 1] {
            let y: Float = 2.05 + s * 0.42, x = (Float(k) - 0.5) * 0.9
            statics.add(.box, trs(p + V3(x, y, R * 0.90), Quat(angle: s * toward * -0.85, axis: V3(0, 0, 1)), V3(1.15, 0.36, R * 0.42)), V3(0.03, 0.03, 0.035))
        } }
    }
    func logs() {
        for r in course.rails where r.log {
            let bark = simd_mix(V3(0.20, 0.13, 0.09), V3(0.15, 0.115, 0.10), V3(repeating: dice.next())), wood = V3(0.62, 0.42, 0.22), n = r.pts.count - 1, down = UP * r.r * 0.92
            let a = r.pts[0] - down, b = r.pts[n] - down, f = simd_normalize(b - a)
            statics.limb(a - f * 1.6, a + (b - a) * 0.5, r.r * 1.06, bark, 5, caps: false); statics.limb(a + (b - a) * 0.5, b, r.r * 0.97, bark, 5, caps: false)
            statics.limb(b - f * 0.02, b + f * 0.06, r.r * 0.9, wood, 1, caps: false); statics.limb(b + f * 0.05, b + f * 0.08, r.r * 0.45, wood * 0.65, 1, caps: false)
            // blank gefahrene Oberseite zeigt: hier kann man sliden
            statics.limb(a + UP * r.r * 0.30, b + UP * r.r * 0.30, r.r * 0.76, wood * V3(0.9, 0.8, 0.75), 1, caps: false)
            for k in 1..<max(n, 2) where k % 2 == 0 {
                let s: Float = k % 4 == 0 ? 1 : -1, o = r.pts[k] - down, l = dice.range(0.5, 1.3)
                statics.limb(o, o + V3(s * (r.r + l), dice.range(-0.4, 0.05), -l * 0.5), 0.10, bark, 1, caps: false)
            }
            let g = course.terrain(b.x, -b.z)      // Stützgabel unter dem hohen Ende
            if b.y - g > 1.4 { let e = b - f * 2.2, y = course.terrain(e.x, -e.z); for s in [Float(-1), 1] { statics.limb(V3(e.x + s * 1.5, y - 0.4, e.z), e + V3(-s * 0.35, 0.25, 0), 0.17, bark * 1.1, 5) } }
        }
    }
    /// Große Leuchttafeln über der Rinne
    func planBoards() {
        for (i, w) in [Float(360), 900, 1500, 2150, 2800, 3500].enumerated() {
            for e in stride(from: Float(0), to: 200, by: 10) { let d = w + e, s: Float = i % 2 == 0 ? 1 : -1, x = course.center(d) + s * (course.halfW(d) + 15)
                if course.path.inside(x, d, 9), course.path.kappa(d) == 0, course.canyon(d) == 0, !course.sites.contains(where: { abs($0.d - d) < 14 }), !course.rocks.contains(where: { abs($0.pos.z + d) < $0.r + 3 && abs($0.pos.x - x) < $0.r + 6 }) {
                    boards.append(V3(x, course.terrain(x, d), -d)); course.block(boards.last!, clear: 8, solid: 0.6); break } }
        }
    }
    func drawBoards() {
        for (i, p) in boards.enumerated() {
            let s: Float = p.x > course.center(-p.z) ? -1 : 1, q = Quat(angle: s * 0.35, axis: UP), dark = V3(0.10, 0.11, 0.13)
            for u in [Float(-3), 3] { statics.limb(p + q.act(V3(u, -2.5, -0.3)), p + q.act(V3(u, 8.4, -0.3)), 0.2, dark, 2, caps: false) }
            statics.add(.box, trs(p + UP * 6.4, q, V3(9.6, 4.8, 0.4)), dark)
            statics.add(.box, trs(p + UP * 6.4 + q.act(V3(0, 0, 0.24)), q, V3(9.1, 4.3, 0.06)), [V3(1.5, 0.5, 0.05), V3(0.1, 0.8, 1.5), V3(1.4, 0.15, 0.7)][i % 3], 11)
            statics.add(.box, trs(p + UP * 8.95, q, V3(9.8, 0.35, 0.7)), V3(0.92, 0.95, 1), 6)
        }
    }
}

// MARK: Nacht am offenen Berg: Fackeln am Pistenrand, Flutlicht an Kehren und großen Rampen
extension World {
    func placeNight() {
        guard course.flow else { return }
        let c = course
        func free(_ x: Float, _ d: Float, _ m: Float) -> Bool {
            c.path.inside(x, d, 5) && c.path.squeeze(x, d) > 0.4 && c.offTrack(x, d) > 1 && !c.lane(x, d, 1) && c.canyon(d) < 0.05
                && c.treeHit(V3(x, c.terrain(x, d), -d), m) == nil && !c.rails.contains { q in d > q.d0 - 4 && d < q.d1 + 4 && q.pts.contains { abs($0.z + d) < 4 && abs($0.x - x) < 1.6 } }
                && !c.sites.contains { abs($0.d - d) < $0.r + 2 && abs(c.center($0.d) + $0.side * (c.halfW($0.d) + $0.t) - x) < $0.r + 2 }
        }
        func mast(_ x: Float, _ d: Float, _ toward: Float) {
            guard free(x, d, 2.2), !floods.contains(where: { simd_distance($0.p, V3(x, $0.p.y, -d)) < 30 }) else { return }
            let y = c.terrain(x, d); floods.append((V3(x + toward * 1.2, y + 14, -d), y, toward))
        }
        for t in c.path.turns {        // Außenseite der Kehren
            let s: Float = t.k > 0 ? -1 : 1; var d = t.a + 14
            while d < t.b { for o in [Float(0), 5, -5, 10] { let e = d + o, n = floods.count; mast(c.center(e) + s * (c.halfW(e) + 17), e, -s); if floods.count > n { break } }; d += 58 }
        }
        for k in c.kickers where k.big { let s: Float = k.u > 0 ? 1 : -1, x = c.kickerX(k, k.d); mast(x + s * (k.halfW + 6), k.d + 4, -s) }
        var d: Float = 60, s: Float = 1
        while d < c.length + 20 {
            for q in [s, -s] { let wall = c.rails.contains { $0.wall && d > $0.d0 - 3 && d < $0.d1 + 3 && ($0.pts[0].x > c.center($0.d0)) == (q > 0) }
                let x = c.center(d) + q * (c.halfW(d) + (wall ? 8.5 : 3)); if free(x, d, 0.8) { torches.append(V3(x, c.terrain(x, d) + 2.9, -d)); break } }
            s = -s; d += 12
        }
    }
}
extension Game {
    func nightLights(_ f: inout Frame) {
        guard mood.night > 0, course.flow else { return }
        let still = World.still, wood = V3(0.16, 0.09, 0.05), iron = V3(0.10, 0.11, 0.13), z = player.pos.z
        for (i, p) in world.torches.enumerated() where abs(p.z - z) < 420 {
            let k = 1 + 0.18 * sin(time * 11 + Float(i) * 2.1) + 0.1 * sin(time * 17.3 + Float(i))
            f.list.limb(p - UP * 3.2, p - UP * 0.2, 0.09, wood, caps: false)
            f.list.add(.cone, trs(p + UP * 0.12, Quat(angle: .pi, axis: V3(1, 0, 0)), V3(0.36, 0.55, 0.36)), iron)
            f.list.add(.cone, trs(p + UP * 0.08, still, V3(0.32, 1.25 * k, 0.32)), V3(3.4, 1.15, 0.14), 3)
        }
        for m in world.floods where abs(m.p.z - z) < 520 {
            let foot = V3(m.p.x - m.a * 1.2, m.foot - 0.5, m.p.z), top = V3(foot.x, m.p.y, foot.z)
            f.list.limb(foot, top, 0.16, iron, caps: false); f.list.limb(top, m.p, 0.09, iron, caps: false)
            for o in [Float(-1.1), 0, 1.1] {
                let q = m.p + V3(0, 0, o), tilt = Quat(angle: -m.a * 0.6, axis: V3(0, 0, 1))
                f.list.add(.box, trs(q, tilt, V3(0.5, 0.6, 0.9)), iron); f.list.add(.box, trs(q - tilt.act(V3(0, 0.32, 0)), tilt, V3(0.42, 0.06, 0.8)), V3(2.2, 2.5, 3.0), 3)
            }
        }
    }
}

/// Höhe und Abstand zur Piste auf einem Raster in der gebogenen Welt, weich dazwischen (kubische B-Splines)
struct Field {
    var lo = V2(), step: Float = 1, nx = 0, nz = 0, v: [V2] = []
    func at(_ x: Float, _ z: Float) -> V2 {
        let fx = clamp((x - lo.x) / step, 1, Float(nx) - 3.01), fz = clamp((z - lo.y) / step, 1, Float(nz) - 3.01), i = Int(fx), j = Int(fz)
        func w(_ t: Float) -> V4 { let u = 1 - t; return V4(u * u * u, 3 * t * t * t - 6 * t * t + 4, 3 * u * u * u - 6 * u * u + 4, t * t * t) / 6 }
        let a = w(fx - Float(i)), b = w(fz - Float(j)); var r = V2()
        for q in 0..<4 { let k = (j + q - 1) * nx + i - 1; let l = v[k] * a.x + v[k + 1] * a.y, m = l + v[k + 2] * a.z, n = m + v[k + 3] * a.w; r += n * b[q] }
        return r
    }
}
