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
        return (0...Int(maxD) + 60).map { i in
            let d = Float(i), k = (center(d + 14) + center(d - 14) - 2 * center(d)) / 196 + path.kappa(d), live = alive(d), can = canyon(d)
            func wall(_ s: Float) -> Float { lerp(10.5 * smooth(0.003, 0.0105, -k * s), 10, can) * live }
            return V3(wall(-1), wall(1), (noise(d / 80 + seed, 1.5) - 0.5) * 0.14 * live)
        }
    }
    /// Breite, runde Hügel: auf der Innenseite jeder Kurve und locker am Hang verteilt
    func flowHills() -> [Hill] {
        var g = RNG(track.seed &* 5501 &+ 3), r: [Hill] = [], d: Float = 190
        while d < length - 170 {
            let k = center(d + 14) + center(d - 14) - 2 * center(d), rad = g.range(27, 40)
            let inner: Float = abs(k) > 1.4 ? (k > 0 ? 1 : -1) : (g.next() < 0.5 ? -1 : 1), u = inner * (abs(k) > 1.4 ? g.range(30, 42) : g.range(34, 74))
            if canyon(d) == 0 && !path.turning(d, 30, 10) && path.inside(center(d) + u, d, rad + 4) { r.append(Hill(d: d, x: center(d) + u, r: rad, h: rad * g.range(0.17, 0.25))) }
            if g.next() < 0.7 { let e = d + g.range(10, 40), v = -inner * g.range(66, 100), q = g.range(26, 44); if path.inside(center(e) + v, e, q + 4) { r.append(Hill(d: e, x: center(e) + v, r: q, h: q * g.range(0.18, 0.28))) } }
            d += g.range(48, 80)
        }
        return r
    }
    func flowMeadow(_ x: Float, _ d: Float, _ L: Float) -> Float {
        let c = center(d), u = x - c, side: Float = u > 0 ? 1 : -1, a = abs(u), w = halfW(d), t = a - w
        let f = clamp(d, 0, Float(flowWalls.count) - 1.01), i = Int(f), row = flowWalls[i] + (flowWalls[i + 1] - flowWalls[i]) * (f - Float(i))
        let H = side < 0 ? row.x : row.y, live = alive(d)
        var h = base(d) + (noise(x / 14, d / 14) - 0.5) * 0.3
        let kap = path.kappa(d)
        if kap != 0 { h -= 0.17 * clamp(kap * 80, -1, 1) * clamp(u, -w - 7, w + 7) }
        h += clamp(u, -w, w) * row.z
        // überhöhte Kurve: langer, weicher Anlauf bis zur runden Kante
        let s = pow(clamp((a - w + 21) / 28, 0, 1), 1.25); h += H * s * s * (3 - 2 * s)
        let tw = twin(d); if tw > 0 { h += 5.5 * tw * (1 - smooth(0, 20, a)) }      // flacher Rücken teilt den Hang
        if t > -20 {
            // weite Dünen, die schon auf der Piste beginnen; ohne Wand fällt der Berg frei ab
            h += (noise(x / 72 + 9, d / 88) - 0.45) * 15 * smooth(-20, 40, t) * live
            h -= 7 * smooth(-6, 70, t) * (1 - min(H / 8, 1)) * live
        }
        if t > 0 {
            h += 0.0045 * min(t, 40) * min(t, 40) * (1 - live) - H * 0.35 * smooth(8, 40, t)
            h -= smooth(88, 175, t) * 170
            if L < Path.far { let e = side * c + w; h = lerp(h, base(path.mid(d, side)), smooth(0, 1, (side * x - e) / max(L - e, 1)) * (1 - smooth(150, Path.far, L))) }
        }
        let b = Int(max(d, 0) / 16)
        if b < hillBins.count { for i in hillBins[b] {
            let q = hills[i], m = ((x - q.x) * (x - q.x) + (d - q.d) * (d - q.d)) / (q.r * q.r); if m < 1 { h += q.h * (1 - m) * (1 - m) }
        } }
        return h + mounds(x, d)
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
        return r.filter { !path.turning($0.d, 48, 4) }.sorted { $0.d < $1.d }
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
            if ok && (taken + out).contains(where: { q in q.d1 > d - 7 && q.d0 < b + 7 && q.pts.contains { -$0.z > d - 7 && -$0.z < b + 7 && abs($0.x - at(-$0.z).x) < 4 } }) { ok = false }
            if ok {
                let p = stride(from: d, through: b + 0.1, by: 3).map { e -> V3 in let q = at(e); return V3(q.x, y0 + (y1 - y0) * q.f, -e) }
                out.append(Rail(pts: p, d0: d, d1: b, r: rad, log: true)); n += 1; side = -side; d += g.range(40, 85)
            } else { d += 6; if g.next() < 0.5 { side = -side } }
        }
        return out
    }
    /// Farbe im Schnee: orange Balken vor den Absprüngen, blaue Schwünge in den Wänden unter den Pfeilen.
    /// coord = Meter bis zur Kante oder Höhe in der Wand, daraus macht der Shader Streifen
    func flowPaint(_ x: Float, _ d: Float) -> (c: V4, coord: Float) {
        for k in kickers where d > k.d - 20 && d <= k.d + 0.5 && k.h > 2.5 {
            let s = k.d - d, hw = k.halfW * 0.8 * max(0, 1 - s / 18) + 0.4, a = 1 - smooth(hw - 1.2, hw + 1.2, abs(x - kickerX(k, d)))
            if a > 0 || abs(x - kickerX(k, d)) < k.halfW { return (V4(V3(1, 0.36, 0.02) * a, a), s) }
        }
        let t = offTrack(x, d); guard t > -20, t < 8 else { return (V4(), t) }
        let side: Float = x > center(d) ? 1 : -1
        for r in rails where r.wall && d > r.d0 - 14 && d < r.d1 + 14 && (r.pts[0].x > center(r.d0)) == (side > 0) {
            let a = smooth(-18, -11, t) * (1 - smooth(4.6, 6.2, t)) * smooth(r.d0 - 14, r.d0 + 4, d) * (1 - smooth(r.d1 - 4, r.d1 + 14, d))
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
